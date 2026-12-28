import AppKit
import QuartzCore
import SwiftUI

@MainActor
final class StickyNoteWindowManager: NSObject, NSWindowDelegate {
    private let store: NoteStore
    private var panels: [UUID: StickyNotePanel] = [:]
    private var hoveredDockedPanelIDs: Set<UUID> = []
    private var animationGenerations: [UUID: Int] = [:]
    private var animationTimers: [UUID: Timer] = [:]
    private var armedDockEdge: DockedEdge?

    private var defaultSize: NSSize {
        NSSize(
            width: 280 + PaperCanvasMetrics.sideInset * 2,
            height: 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        )
    }

    private let cascadeOffset: CGFloat = 28

    // Intentional screen-edge docking geometry & animation constants
    private let horizontalDockPushPastThreshold: CGFloat = 56
    private let topDockPushPastThreshold: CGFloat = 36
    private let dockHapticResetMargin: CGFloat = 12
    private let dockTabThickness: CGFloat = 16
    private let dockTabLength: CGFloat = 96
    private let dockHoverPeek: CGFloat = 6
    private let dockAnimationDuration: TimeInterval = 0.22
    private let peekAnimationDuration: TimeInterval = 0.14

    init(store: NoteStore) {
        self.store = store
        super.init()
        store.onExternalSync = { [weak self] in
            self?.reconcileWindowsWithStore()
        }
    }

    /// Reconciles live desktop panels after an external process (e.g. `DeskNoteMCP`) modifies `notes.json`.
    func reconcileWindowsWithStore() {
        let notesByID = Dictionary(uniqueKeysWithValues: store.notes.map { ($0.id, $0) })

        // 1. Close panels for notes deleted or unpinned externally.
        let openIDs = Array(panels.keys)
        for id in openIDs {
            guard let note = notesByID[id], note.isPinned else {
                hoveredDockedPanelIDs.remove(id)
                animationTimers.removeValue(forKey: id)?.invalidate()
                animationGenerations.removeValue(forKey: id)
                if let panel = panels.removeValue(forKey: id) {
                    panel.orderOut(nil)
                    panel.close()
                }
                continue
            }

            // 2. Sync always-on-top level, tint, and docked state on existing open panels.
            if let panel = panels[id] {
                let wasAlwaysOnTop = panel.isAlwaysOnTop
                panel.setAlwaysOnTop(note.isAlwaysOnTop)
                if note.isAlwaysOnTop && !wasAlwaysOnTop {
                    panel.orderFrontRegardless()
                }
                panel.updateTint(note.tint)

                if panel.dockedEdge != note.dockedEdge {
                    if let edge = note.dockedEdge {
                        dockNote(id: id, to: edge)
                    } else {
                        undockNote(id: id, focus: false)
                    }
                }
            }
        }

        // 3. Open newly created or newly pinned notes (cascaded cleanly if `frame == nil`).
        for note in store.pinnedNotes where panels[note.id] == nil {
            openOrFocusNote(id: note.id, autoFocus: false)
        }
    }

    func restorePinnedWindows() {
        for note in store.pinnedNotes {
            openOrFocusNote(id: note.id, autoFocus: false)
        }
    }

    @discardableResult
    func createAndOpenNewNote() -> Note {
        let frame = nextCascadedFrame()
        let note = store.createNote(frame: NoteFrame(frame))
        openOrFocusNote(id: note.id, autoFocus: true)
        return note
    }

    func openOrFocusNote(id: UUID, autoFocus: Bool = true) {
        guard let note = store.note(for: id) else { return }

        if !note.isPinned {
            store.setPinned(id: id, isPinned: true)
        }

        if let existing = panels[id] {
            if autoFocus && existing.dockedEdge != nil {
                undockNote(id: id, focus: true)
                return
            }
            existing.orderFrontRegardless()
            if autoFocus {
                NSApp.activate(ignoringOtherApps: true)
                existing.makeKeyAndOrderFront(nil)
            }
            return
        }

        let shouldRestoreDocked = (note.dockedEdge != nil) && !autoFocus
        let initialDockedEdge: DockedEdge?
        let initialFrame: NSRect

        if shouldRestoreDocked, let edge = note.dockedEdge {
            let savedUndocked = resolvedUndockedFrame(for: note)
            if note.undockedFrame == nil {
                store.setDockedEdge(id: id, edge: edge, undockedFrame: NoteFrame(savedUndocked))
            }
            initialDockedEdge = edge
            initialFrame = dockedTabFrame(for: edge, around: savedUndocked, peekOffset: 0)
        } else {
            if note.dockedEdge != nil {
                let restoredFrame = resolvedUndockedFrame(for: note)
                store.setDockedEdge(id: id, edge: nil, undockedFrame: nil)
                store.updateFrame(id: id, frame: NoteFrame(restoredFrame))
                initialFrame = restoredFrame
            } else {
                let resolved = resolvedFrame(for: note)
                if note.frame == nil {
                    store.updateFrame(id: id, frame: NoteFrame(resolved))
                }
                initialFrame = resolved
            }
            initialDockedEdge = nil
        }

        let interactionState = PanelInteractionState()
        let contentView = AnyView(
            StickyNoteView(
                noteID: id,
                store: store,
                interactionState: interactionState,
                shouldFocusOnAppear: autoFocus,
                onHide: { [weak self] in
                    self?.hideNote(id: id)
                },
                onDelete: { [weak self] in
                    self?.deleteNote(id: id)
                },
                onCreateNew: { [weak self] in
                    _ = self?.createAndOpenNewNote()
                },
                onChangeTint: { [weak self] tint in
                    self?.updateTint(id: id, tint: tint)
                },
                onToggleAlwaysOnTop: { [weak self] in
                    self?.toggleAlwaysOnTop(id: id)
                },
                onUndock: { [weak self] in
                    self?.undockNote(id: id, focus: true)
                },
                onCopyAsImage: { [weak self] in
                    guard let self, let currentNote = self.store.note(for: id) else { return false }
                    let size = self.panels[id]?.frame.size ?? self.defaultSize
                    let appearance = self.panels[id]?.effectiveAppearance ?? NSApp.effectiveAppearance
                    return await NoteImageExporter.copyNoteAsImage(
                        note: currentNote,
                        panelSize: size,
                        appearance: appearance
                    )
                }
            )
        )

        let panel = StickyNotePanel(
            noteID: id,
            frame: initialFrame,
            tint: note.tint,
            isAlwaysOnTop: note.isAlwaysOnTop,
            dockedEdge: initialDockedEdge,
            interactionState: interactionState,
            rootView: contentView
        )
        panel.delegate = self
        wirePanelCallbacks(panel)
        panels[id] = panel

        if autoFocus {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    func hideNote(id: UUID) {
        hoveredDockedPanelIDs.remove(id)
        animationGenerations.removeValue(forKey: id)
        if let panel = panels.removeValue(forKey: id) {
            if panel.dockedEdge == nil {
                store.updateFrame(id: id, frame: NoteFrame(panel.frame))
            }
            panel.orderOut(nil)
            panel.close()
        }
        store.setPinned(id: id, isPinned: false)
    }

    func deleteNote(id: UUID) {
        hoveredDockedPanelIDs.remove(id)
        animationGenerations.removeValue(forKey: id)
        if let panel = panels.removeValue(forKey: id) {
            panel.orderOut(nil)
            panel.close()
        }
        store.deleteNote(id: id)
    }

    func hideAll() {
        armedDockEdge = nil
        hoveredDockedPanelIDs.removeAll()
        animationGenerations.removeAll()
        for (id, panel) in panels {
            if panel.dockedEdge == nil {
                store.updateFrame(id: id, frame: NoteFrame(panel.frame))
            }
            panel.orderOut(nil)
            panel.close()
        }
        panels.removeAll()
        store.unpinAll()
    }

    func panel(for id: UUID) -> StickyNotePanel? {
        panels[id]
    }

    func updateTint(id: UUID, tint: NoteTint) {
        store.updateTint(id: id, tint: tint)
        panels[id]?.updateTint(tint)
    }

    func toggleAlwaysOnTop(id: UUID) {
        guard let note = store.note(for: id) else { return }
        let nextValue = !note.isAlwaysOnTop
        store.setAlwaysOnTop(id: id, isAlwaysOnTop: nextValue)
        if let panel = panels[id] {
            panel.setAlwaysOnTop(nextValue)
            if nextValue {
                panel.orderFrontRegardless()
            }
        }
    }

    // MARK: - Intentional Screen-Edge Docking

    func dockNote(id: UUID, to edge: DockedEdge) {
        guard let panel = panels[id], let note = store.note(for: id) else { return }

        let paperFrame = visiblePaperFrame(for: panel.frame)
        let sourceScreen = bestScreen(for: paperFrame)
        let savedUndocked = clampUndockedFrame(
            panel.frame,
            awayFrom: edge,
            on: sourceScreen
        )
        let targetDockedFrame = dockedTabFrame(
            for: edge,
            around: savedUndocked,
            on: sourceScreen,
            peekOffset: 0
        )

        hoveredDockedPanelIDs.remove(id)
        store.setDockedEdge(id: id, edge: edge, undockedFrame: NoteFrame(savedUndocked))
        store.updateFrame(id: id, frame: NoteFrame(targetDockedFrame))

        panel.setDocked(edge)
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        animatePanelFrame(panel, to: targetDockedFrame, duration: dockAnimationDuration) { [weak self] in
            panel.invalidateShadow()
            if !panel.frame.contains(panel.screenMouseLocationProvider()) {
                self?.hoveredDockedPanelIDs.remove(id)
            }
        }
        panel.setAlwaysOnTop(note.isAlwaysOnTop)
    }

    func undockNote(id: UUID, focus: Bool = true) {
        guard let panel = panels[id], let note = store.note(for: id) else { return }
        guard note.dockedEdge != nil || panel.dockedEdge != nil else {
            if focus {
                NSApp.activate(ignoringOtherApps: true)
                panel.makeKeyAndOrderFront(nil)
            }
            return
        }

        let sourceEdge = note.dockedEdge ?? panel.dockedEdge
        let baseFrame = resolvedUndockedFrame(for: note, fallbackScreen: bestScreen(for: panel.frame))
        let targetFrame = sourceEdge.map {
            clampUndockedFrame(baseFrame, awayFrom: $0, on: bestScreen(for: panel.frame))
        } ?? baseFrame

        hoveredDockedPanelIDs.remove(id)
        store.setDockedEdge(id: id, edge: nil, undockedFrame: nil)
        store.updateFrame(id: id, frame: NoteFrame(targetFrame))

        panel.prepareForUndockAnimation()
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        animatePanelFrame(panel, to: targetFrame, duration: dockAnimationDuration) {
            panel.finishUndockAppearance()
            if focus {
                NSApp.activate(ignoringOtherApps: true)
                panel.makeKeyAndOrderFront(nil)
            }
        }
    }

    private func handleDragAwayUndock(
        panel: StickyNotePanel,
        from edge: DockedEdge,
        mouseLocation: NSPoint
    ) -> NSPoint {
        let id = panel.noteID
        let note = store.note(for: id)
        let startSize = panel.frame.size
        let targetSize = note?.undockedFrame?.cgRect.size ?? defaultSize
        let clampedSize = NSSize(
            width: min(max(targetSize.width, StickyNotePanel.undockedMinSize.width), StickyNotePanel.undockedMaxSize.width),
            height: min(max(targetSize.height, StickyNotePanel.undockedMinSize.height), StickyNotePanel.undockedMaxSize.height)
        )

        let grabFraction: NSPoint
        switch edge {
        case .left:
            grabFraction = NSPoint(x: 0.16, y: 0.5)
        case .right:
            grabFraction = NSPoint(x: 0.84, y: 0.5)
        case .top:
            grabFraction = NSPoint(x: 0.5, y: 0.84)
        }

        hoveredDockedPanelIDs.remove(id)
        store.setDockedEdge(id: id, edge: nil, undockedFrame: nil)
        panel.prepareForUndockAnimation()

        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        panel.beginSmoothDragExpansion(
            from: startSize,
            to: clampedSize,
            grabFraction: grabFraction
        )
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)

        return NSPoint(
            x: clampedSize.width * grabFraction.x,
            y: clampedSize.height * grabFraction.y
        )
    }

    private func handleDockHoverChanged(panel: StickyNotePanel, isHovering: Bool) {
        guard let edge = panel.dockedEdge, let note = store.note(for: panel.noteID) else { return }

        if isHovering {
            hoveredDockedPanelIDs.insert(panel.noteID)
        } else {
            hoveredDockedPanelIDs.remove(panel.noteID)
        }

        let referenceFrame = note.undockedFrame?.cgRect ?? panel.frame
        let screen = bestScreen(for: panel.frame)
        let target = dockedTabFrame(
            for: edge,
            around: referenceFrame,
            on: screen,
            peekOffset: isHovering ? dockHoverPeek : 0
        )
        animatePanelFrame(panel, to: target, duration: peekAnimationDuration) {
            panel.invalidateShadow()
        }
    }

    private func handleDockTabPulling(panel: StickyNotePanel, edge: DockedEdge, pullDistance: CGFloat) {
        guard let note = store.note(for: panel.noteID) else { return }
        let referenceFrame = note.undockedFrame?.cgRect ?? panel.frame
        let screen = bestScreen(for: panel.frame)
        let extraPeek = dockHoverPeek + pullDistance * 0.65
        let target = dockedTabFrame(
            for: edge,
            around: referenceFrame,
            on: screen,
            peekOffset: extraPeek
        )
        panel.performProgrammaticFrameChange {
            panel.setFrame(target, display: true)
        }
    }

    private func handleDockTabPullCanceled(panel: StickyNotePanel) {
        guard let edge = panel.dockedEdge, let note = store.note(for: panel.noteID) else { return }
        let referenceFrame = note.undockedFrame?.cgRect ?? panel.frame
        let screen = bestScreen(for: panel.frame)
        let isStillHovered = panel.frame.contains(panel.screenMouseLocationProvider())
        if isStillHovered {
            hoveredDockedPanelIDs.insert(panel.noteID)
        } else {
            hoveredDockedPanelIDs.remove(panel.noteID)
        }
        let target = dockedTabFrame(
            for: edge,
            around: referenceFrame,
            on: screen,
            peekOffset: isStillHovered ? dockHoverPeek : 0
        )
        animatePanelFrame(panel, to: target, duration: peekAnimationDuration) {
            panel.invalidateShadow()
        }
    }

    // MARK: - Panel Callbacks & Intentional Edge Detection

    private func wirePanelCallbacks(_ panel: StickyNotePanel) {
        panel.onUserDragStarted = { [weak self] _ in
            self?.armedDockEdge = nil
        }
        panel.onUserDragProgress = { [weak self] draggedPanel, mouseLocation in
            self?.handleUserDragProgress(for: draggedPanel, mouseLocation: mouseLocation)
        }
        panel.onUserDragEnded = { [weak self] draggedPanel, mouseLocation in
            self?.handleUserDragEnded(for: draggedPanel, mouseLocation: mouseLocation)
        }
        panel.onResizeStarted = { [weak self] _ in
            self?.armedDockEdge = nil
        }
        panel.onResizeEnded = { [weak self] resizedPanel in
            guard let self, resizedPanel.dockedEdge == nil else { return }
            self.store.updateFrame(id: resizedPanel.noteID, frame: NoteFrame(resizedPanel.frame))
        }
        panel.onPinTapped = { [weak self] tappedPanel in
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            self?.toggleAlwaysOnTop(id: tappedPanel.noteID)
        }
        panel.onDockHoverChanged = { [weak self] hoveredPanel, isHovering in
            self?.handleDockHoverChanged(panel: hoveredPanel, isHovering: isHovering)
        }
        panel.onDockTabClicked = { [weak self] clickedPanel in
            self?.undockNote(id: clickedPanel.noteID, focus: true)
        }
        panel.onDockTabPulling = { [weak self] pullingPanel, edge, pullDistance in
            self?.handleDockTabPulling(panel: pullingPanel, edge: edge, pullDistance: pullDistance)
        }
        panel.onDockTabPullCanceled = { [weak self] canceledPanel in
            self?.handleDockTabPullCanceled(panel: canceledPanel)
        }
        panel.onDragAwayUndock = { [weak self] undockingPanel, edge, mouseLocation in
            self?.handleDragAwayUndock(
                panel: undockingPanel,
                from: edge,
                mouseLocation: mouseLocation
            ) ?? .zero
        }
    }

    private func handleUserDragProgress(for panel: StickyNotePanel, mouseLocation: NSPoint) {
        guard panel.dockedEdge == nil, !panel.isResizingPaper else { return }

        if let edge = detectDockEdge(for: panel.frame, mouseLocation: mouseLocation) {
            if armedDockEdge != edge {
                armedDockEdge = edge
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
        } else if let armed = armedDockEdge {
            // Reset haptic arming only once pulled cleanly > 12pt back from the armed edge.
            let clearance = edgeClearance(for: panel.frame, mouseLocation: mouseLocation, edge: armed)
            if clearance > dockHapticResetMargin {
                armedDockEdge = nil
            }
        }
    }

    private func handleUserDragEnded(for panel: StickyNotePanel, mouseLocation: NSPoint) {
        armedDockEdge = nil
        guard panel.dockedEdge == nil, !panel.isResizingPaper else { return }

        if let edge = detectDockEdge(for: panel.frame, mouseLocation: mouseLocation) {
            dockNote(id: panel.noteID, to: edge)
        } else {
            store.updateFrame(id: panel.noteID, frame: NoteFrame(panel.frame))
        }
    }

    /// Intentional push-past-edge docking rule: docks ONLY when the visible paper is pushed meaningfully
    /// past the screen edge (`>= 56pt` past left/right or `>= 36pt` past top). Merely touching the edge
    /// with the paper or cursor never triggers accidental docking.
    func detectDockEdge(
        for panelFrame: NSRect,
        mouseLocation: NSPoint? = nil,
        in visibleScreenFrame: NSRect? = nil
    ) -> DockedEdge? {
        let paper = visiblePaperFrame(for: panelFrame)
        let visible = visibleScreenFrame
            ?? mouseLocation.flatMap { point in
                NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame
            }
            ?? bestScreen(for: paper)?.visibleFrame
            ?? (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        guard let visible else { return nil }

        let edgeCandidates: [(DockedEdge, CGFloat, CGFloat)] = [
            (.left, visible.minX - paper.minX, horizontalDockPushPastThreshold),
            (.right, paper.maxX - visible.maxX, horizontalDockPushPastThreshold),
            (.top, paper.maxY - visible.maxY, topDockPushPastThreshold)
        ]

        let qualifying: [(DockedEdge, CGFloat)] = edgeCandidates.compactMap { edge, overshoot, threshold in
            guard overshoot >= threshold else { return nil }
            return (edge, overshoot - threshold)
        }

        return qualifying.max(by: { $0.1 < $1.1 })?.0
    }

    private func edgeClearance(
        for panelFrame: NSRect,
        mouseLocation: NSPoint,
        edge: DockedEdge
    ) -> CGFloat {
        let paper = visiblePaperFrame(for: panelFrame)
        let visible = NSScreen.screens.first(where: { $0.frame.contains(mouseLocation) })?.visibleFrame
            ?? bestScreen(for: paper)?.visibleFrame
            ?? (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
        guard let visible else { return .greatestFiniteMagnitude }

        switch edge {
        case .left:
            return paper.minX - (visible.minX - horizontalDockPushPastThreshold)
        case .right:
            return (visible.maxX + horizontalDockPushPastThreshold) - paper.maxX
        case .top:
            return (visible.maxY + topDockPushPastThreshold) - paper.maxY
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? StickyNotePanel else { return }
        guard !panel.isProgrammaticFrameChange,
              !panel.isTrackingGesture,
              panel.dockedEdge == nil else {
            return
        }
        store.updateFrame(id: panel.noteID, frame: NoteFrame(panel.frame))
    }

    func windowDidResize(_ notification: Notification) {
        guard let panel = notification.object as? StickyNotePanel else { return }
        guard !panel.isProgrammaticFrameChange,
              !panel.isTrackingGesture,
              panel.dockedEdge == nil else {
            return
        }
        store.updateFrame(id: panel.noteID, frame: NoteFrame(panel.frame))
    }

    // MARK: - Animation

    private func animatePanelFrame(
        _ panel: StickyNotePanel,
        to targetFrame: NSRect,
        duration: TimeInterval,
        completion: (() -> Void)? = nil
    ) {
        let noteID = panel.noteID
        animationTimers[noteID]?.invalidate()
        animationTimers[noteID] = nil

        let generation = (animationGenerations[noteID] ?? 0) + 1
        animationGenerations[noteID] = generation

        let startFrame = panel.frame
        guard duration > 0.001, startFrame != targetFrame else {
            panel.performProgrammaticFrameChange {
                panel.setFrame(targetFrame, display: true)
            }
            completion?()
            return
        }

        let startTime = CACurrentMediaTime()
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self, weak panel] timer in
            MainActor.assumeIsolated {
                guard let self, let panel, self.animationGenerations[noteID] == generation else {
                    timer.invalidate()
                    return
                }
                let elapsed = CACurrentMediaTime() - startTime
                let rawT = min(max(elapsed / duration, 0), 1)
                let t = 1.0 - pow(1.0 - rawT, 3)

                let currentRect = NSRect(
                    x: startFrame.origin.x + (targetFrame.origin.x - startFrame.origin.x) * t,
                    y: startFrame.origin.y + (targetFrame.origin.y - startFrame.origin.y) * t,
                    width: startFrame.size.width + (targetFrame.size.width - startFrame.size.width) * t,
                    height: startFrame.size.height + (targetFrame.size.height - startFrame.size.height) * t
                )

                panel.performProgrammaticFrameChange {
                    panel.setFrame(rawT >= 1 ? targetFrame : currentRect, display: true)
                }

                if rawT >= 1 {
                    timer.invalidate()
                    self.animationTimers[noteID] = nil
                    completion?()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimers[noteID] = timer
    }

    // MARK: - Positioning & Geometry

    func visiblePaperFrame(for panelFrame: NSRect) -> NSRect {
        NSRect(
            x: panelFrame.minX + PaperCanvasMetrics.sideInset,
            y: panelFrame.minY + PaperCanvasMetrics.bottomInset,
            width: max(0, panelFrame.width - PaperCanvasMetrics.sideInset * 2),
            height: max(0, panelFrame.height - PaperCanvasMetrics.topInset - PaperCanvasMetrics.bottomInset)
        )
    }

    private func dockedTabFrame(
        for edge: DockedEdge,
        around referenceFrame: NSRect,
        on screen: NSScreen? = nil,
        peekOffset: CGFloat
    ) -> NSRect {
        let anchorRect: NSRect
        if referenceFrame.width >= StickyNotePanel.undockedMinSize.width,
           referenceFrame.height >= StickyNotePanel.undockedMinSize.height {
            anchorRect = visiblePaperFrame(for: referenceFrame)
        } else {
            anchorRect = referenceFrame
        }

        let visible = (screen ?? bestScreen(for: anchorRect))?.visibleFrame
            ?? (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let thickness = dockTabThickness + peekOffset
        switch edge {
        case .left:
            let height = min(dockTabLength, max(48, visible.height - 24))
            let y = min(max(anchorRect.midY - height / 2, visible.minY + 12), visible.maxY - height - 12)
            return NSRect(x: visible.minX, y: y, width: thickness, height: height)

        case .right:
            let height = min(dockTabLength, max(48, visible.height - 24))
            let y = min(max(anchorRect.midY - height / 2, visible.minY + 12), visible.maxY - height - 12)
            return NSRect(x: visible.maxX - thickness, y: y, width: thickness, height: height)

        case .top:
            let width = min(dockTabLength, max(48, visible.width - 24))
            let x = min(max(anchorRect.midX - width / 2, visible.minX + 12), visible.maxX - width - 12)
            return NSRect(x: x, y: visible.maxY - thickness, width: width, height: thickness)
        }
    }

    private func clampUndockedFrame(
        _ rect: NSRect,
        awayFrom edge: DockedEdge,
        on screen: NSScreen?
    ) -> NSRect {
        let visible = (screen ?? bestScreen(for: visiblePaperFrame(for: rect)))?.visibleFrame
            ?? (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let width = min(max(rect.width, StickyNotePanel.undockedMinSize.width), visible.width)
        let height = min(max(rect.height, StickyNotePanel.undockedMinSize.height), visible.height)

        // Keep the visible physical paper at least 24pt clear of the docked edge so undocking
        // never risks immediately re-docking, while keeping the protruding pin cleanly below menu bar.
        let minX = visible.minX + max(4, (edge == .left ? 24 : 12) - PaperCanvasMetrics.sideInset)
        let maxX = visible.maxX - width - max(4, (edge == .right ? 24 : 12) - PaperCanvasMetrics.sideInset)
        let minY = visible.minY + 4
        let topClearance = max(6, (edge == .top ? 24 : 12) - PaperCanvasMetrics.topInset)
        let maxY = visible.maxY - height - topClearance

        let clampedX = minX <= maxX ? min(max(rect.origin.x, minX), maxX) : visible.minX
        let clampedY = minY <= maxY ? min(max(rect.origin.y, minY), maxY) : visible.minY

        return NSRect(x: clampedX, y: clampedY, width: width, height: height)
    }

    private func resolvedUndockedFrame(
        for note: Note,
        fallbackScreen: NSScreen? = nil
    ) -> NSRect {
        if let savedUndocked = note.undockedFrame {
            return clampToVisibleScreen(savedUndocked.cgRect, preferredScreen: fallbackScreen)
        }
        if let saved = note.frame,
           saved.width >= StickyNotePanel.undockedMinSize.width,
           saved.height >= StickyNotePanel.undockedMinSize.height {
            return clampToVisibleScreen(saved.cgRect, preferredScreen: fallbackScreen)
        }
        return nextCascadedFrame()
    }

    private func resolvedFrame(for note: Note) -> NSRect {
        if let saved = note.frame {
            return clampToVisibleScreen(saved.cgRect)
        }
        return nextCascadedFrame()
    }

    private func nextCascadedFrame() -> NSRect {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 100, y: 100, width: 1200, height: 800)

        let size = defaultSize
        var origin = NSPoint(
            x: visible.maxX - size.width - 20,
            y: visible.maxY - size.height - 16
        )

        let activeFrames = panels.values.filter { $0.dockedEdge == nil }.map(\.frame)
        var attempts = 0
        while attempts < 12 && activeFrames.contains(where: {
            abs($0.origin.x - origin.x) < 16 && abs($0.origin.y - origin.y) < 16
        }) {
            origin.x -= cascadeOffset
            origin.y -= cascadeOffset
            attempts += 1
        }

        return clampToVisibleScreen(NSRect(origin: origin, size: size))
    }

    private func bestScreen(for rect: NSRect) -> NSScreen? {
        let screens = NSScreen.screens
        guard !screens.isEmpty else { return NSScreen.main }

        var best: NSScreen?
        var bestArea: CGFloat = 0
        for screen in screens {
            let intersection = screen.visibleFrame.intersection(rect)
            if !intersection.isNull {
                let area = intersection.width * intersection.height
                if area > bestArea {
                    bestArea = area
                    best = screen
                }
            }
        }
        if let best {
            return best
        }

        let center = NSPoint(x: rect.midX, y: rect.midY)
        return screens.min(by: { lhs, rhs in
            let lCenter = NSPoint(x: lhs.visibleFrame.midX, y: lhs.visibleFrame.midY)
            let rCenter = NSPoint(x: rhs.visibleFrame.midX, y: rhs.visibleFrame.midY)
            return hypot(center.x - lCenter.x, center.y - lCenter.y)
                < hypot(center.x - rCenter.x, center.y - rCenter.y)
        }) ?? NSScreen.main
    }

    private func clampToVisibleScreen(
        _ rect: NSRect,
        preferredScreen: NSScreen? = nil
    ) -> NSRect {
        let targetVisible = (preferredScreen ?? bestScreen(for: rect))?.visibleFrame
            ?? (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)

        let width = min(max(rect.width, StickyNotePanel.undockedMinSize.width), targetVisible.width)
        let height = min(max(rect.height, StickyNotePanel.undockedMinSize.height), targetVisible.height)
        let minX = targetVisible.minX + 6
        let maxX = targetVisible.maxX - width - 6
        let minY = targetVisible.minY + 4
        let maxY = targetVisible.maxY - height - 6
        let x = minX <= maxX ? min(max(rect.origin.x, minX), maxX) : targetVisible.minX
        let y = minY <= maxY ? min(max(rect.origin.y, minY), maxY) : targetVisible.minY
        return NSRect(x: x, y: y, width: width, height: height)
    }
}
