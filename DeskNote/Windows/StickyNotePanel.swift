import AppKit
import QuartzCore
import SwiftUI

/// Invisible WindowServer hit-testing shield placed above the SwiftUI hosting view.
/// Ensures macOS SkyLight always routes clicks/scrolls/hovers over the paper, resize edges,
/// push-pin, and docked pull-tab to DeskNote (never clicking through to underlying apps),
/// while returning `nil` from AppKit `hitTest(_:)` so all in-window events reach SwiftUI & NSTextView.
private final class WindowServerHitShieldView: NSView {
    /// Alpha 0.0018 stays ~84% above CoreAnimation/SkyLight's ~1/1024 (0.000977) hit-testing cutoff
    /// (even under Display P3 color space conversion) while still quantizing to alpha 0 in 8-bit compositing
    /// (< 0.5/255), eliminating any faint visible bounding-box halo around the protruding fastener or shadows.
    private static let shieldColor = CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 0.0018)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
    }

    override var wantsUpdateLayer: Bool { true }

    override func makeBackingLayer() -> CALayer {
        let layer = CALayer()
        layer.backgroundColor = Self.shieldColor
        return layer
    }

    override func updateLayer() {
        layer?.backgroundColor = Self.shieldColor
    }

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
}

private final class StickyNoteContentContainerView: NSView {
    var onLayout: (() -> Void)?

    override var isOpaque: Bool { false }

    override func layout() {
        super.layout()
        onLayout?()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        onLayout?()
    }
}

final class StickyNotePanel: NSPanel {
    static let resizeOuterBand: CGFloat = 10
    static let resizeInnerBand: CGFloat = 8
    static let resizeCornerSpan: CGFloat = 22
    static let pushPinHitHalfWidth: CGFloat = 20
    static let pushPinCutoutHalfWidth: CGFloat = pushPinHitHalfWidth
    static let pushPinPaperOverlap: CGFloat = 18
    /// Extra 1pt WindowServer shield margin compensating for SkyLight's 1pt edge rounding
    /// on non-opaque layers (top edge on positive-Y displays; right/bottom edges on negative-X/Y displays).
    static let hitShieldRoundingPad: CGFloat = 1

    static var undockedMinSize: NSSize {
        NSSize(
            width: 200 + PaperCanvasMetrics.sideInset * 2,
            height: 140 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        )
    }

    static var undockedMaxSize: NSSize {
        NSSize(
            width: 900 + PaperCanvasMetrics.sideInset * 2,
            height: 900 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        )
    }

    static let dockedMinSize = NSSize(width: 16, height: 16)

    let noteID: UUID
    let interactionState: PanelInteractionState
    private let contentContainerView = StickyNoteContentContainerView(frame: .zero)
    private let hostingView: NSHostingView<AnyView>
    private let paperHitShieldView = WindowServerHitShieldView(frame: .zero)
    private let pinHitShieldView = WindowServerHitShieldView(frame: .zero)
    private var trackingArea: NSTrackingArea?

    private(set) var dockedEdge: DockedEdge?
    private(set) var isAlwaysOnTop: Bool
    private(set) var isTrackingGesture = false
    private(set) var isResizingPaper = false
    private var programmaticFrameChangeDepth = 0

    /// Injectable screen mouse location provider (defaults to live `NSEvent.mouseLocation`).
    var screenMouseLocationProvider: () -> NSPoint = { NSEvent.mouseLocation }

    /// Optional deterministic tracking driver for XCTest; when `nil`, uses native `NSWindow.trackEvents`.
    var mouseTrackingDriver: ((@escaping (NSEvent) -> Bool) -> Void)?

    var isProgrammaticFrameChange: Bool {
        programmaticFrameChangeDepth > 0
    }

    func beginProgrammaticFrameChange() {
        programmaticFrameChangeDepth += 1
    }

    func endProgrammaticFrameChange() {
        programmaticFrameChangeDepth = max(0, programmaticFrameChangeDepth - 1)
    }

    func performProgrammaticFrameChange(_ block: () -> Void) {
        beginProgrammaticFrameChange()
        defer { endProgrammaticFrameChange() }
        block()
    }

    // MARK: - Window Manager Callbacks

    var onUserDragStarted: ((StickyNotePanel) -> Void)?
    var onUserDragProgress: ((StickyNotePanel, NSPoint) -> Void)?
    var onUserDragEnded: ((StickyNotePanel, NSPoint) -> Void)?
    var onResizeStarted: ((StickyNotePanel) -> Void)?
    var onResizeEnded: ((StickyNotePanel) -> Void)?
    var onPinTapped: ((StickyNotePanel) -> Void)?
    var onDockHoverChanged: ((StickyNotePanel, Bool) -> Void)?
    var onDockTabClicked: ((StickyNotePanel) -> Void)?
    var onDockTabPulling: ((StickyNotePanel, DockedEdge, CGFloat) -> Void)?
    var onDockTabPullCanceled: ((StickyNotePanel) -> Void)?
    var onDragAwayUndock: ((StickyNotePanel, DockedEdge, NSPoint) -> NSPoint)?

    private enum ResizeEdge {
        case left
        case right
        case top
        case bottom
        case topLeft
        case topRight
        case bottomLeft
        case bottomRight
    }

    private enum UndockedHitAction {
        case resize(ResizeEdge)
        case pushPin
        case immediateDrag
        case clickOrDrag(threshold: CGFloat, focusOnClick: Bool)
        case passthrough(shouldActivate: Bool)
    }

    private var isShowingCustomCursor = false
    private var isAnimatingUndock = false
    private var lastDragMouseX: CGFloat = 0
    private var smoothedDragTilt: Double = 0
    private var dragUndockGrabOffset: NSPoint = .zero
    nonisolated(unsafe) private var dragExpandTimer: Timer?
    private var dragExpandStartTime: CFTimeInterval = 0
    private var dragExpandStartSize: NSSize = .zero
    private var dragExpandTargetSize: NSSize = .zero
    private var dragExpandTargetGrabFraction: NSPoint = .zero

    /// The visible physical paper sheet rect in window-local AppKit coordinates (origin bottom-left).
    var visiblePaperRectInWindow: NSRect {
        NSRect(
            x: PaperCanvasMetrics.sideInset,
            y: PaperCanvasMetrics.bottomInset,
            width: max(0, frame.width - PaperCanvasMetrics.sideInset * 2),
            height: max(0, frame.height - PaperCanvasMetrics.topInset - PaperCanvasMetrics.bottomInset)
        )
    }

    /// Window-local interactive paper + resize-edge hit shield rect (or full bounds when docked/expanding).
    var paperHitShieldRectInWindow: NSRect {
        hitShieldRects(for: NSRect(origin: .zero, size: frame.size)).paper
    }

    /// Window-local interactive protruding push-pin hit shield rect (nil when docked/expanding).
    var pushPinHitShieldRectInWindow: NSRect? {
        hitShieldRects(for: NSRect(origin: .zero, size: frame.size)).pin
    }

    private func hitShieldRects(for bounds: NSRect) -> (paper: NSRect, pin: NSRect?) {
        if dockedEdge != nil
            || isAnimatingUndock
            || bounds.width < Self.undockedMinSize.width
            || bounds.height < Self.undockedMinSize.height {
            return (bounds, nil)
        }
        let paper = NSRect(
            x: PaperCanvasMetrics.sideInset,
            y: PaperCanvasMetrics.bottomInset,
            width: max(0, bounds.width - PaperCanvasMetrics.sideInset * 2),
            height: max(0, bounds.height - PaperCanvasMetrics.topInset - PaperCanvasMetrics.bottomInset)
        )
        let paperOuterExtent = Self.resizeOuterBand + Self.hitShieldRoundingPad
        let paperShield = paper
            .insetBy(dx: -paperOuterExtent, dy: -paperOuterExtent)
            .intersection(bounds)
        let pinHalfWidth = Self.pushPinHitHalfWidth + Self.hitShieldRoundingPad
        let minY = max(0, paper.maxY - 2)
        let pinShield = NSRect(
            x: paper.midX - pinHalfWidth,
            y: minY,
            width: pinHalfWidth * 2,
            height: max(0, bounds.height - minY)
        ).intersection(bounds)
        return (paperShield, pinShield.isEmpty ? nil : pinShield)
    }

    init(
        noteID: UUID,
        frame: NSRect,
        tint: NoteTint,
        isAlwaysOnTop: Bool = true,
        dockedEdge: DockedEdge? = nil,
        interactionState: PanelInteractionState? = nil,
        rootView: AnyView
    ) {
        self.noteID = noteID
        self.interactionState = interactionState ?? PanelInteractionState()
        self.isAlwaysOnTop = isAlwaysOnTop
        self.dockedEdge = dockedEdge
        self.hostingView = NSHostingView(rootView: rootView)

        // Pure chromeless borderless panel: guarantees zero macOS system hairline border
        // around the transparent paper-shadow and protruding push-pin margins.
        super.init(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        configureWindow()
        configureContentView()
        applyDockedAppearance(dockedEdge)
        installTrackingArea()
        _ = tint
    }

    deinit {
        dragExpandTimer?.invalidate()
    }

    private func configureWindow() {
        applyAlwaysOnTopLevel()
        // Stay on the current desktop Space only (no .canJoinAllSpaces).
        collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovableByWindowBackground = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        acceptsMouseMovedEvents = true
    }

    private func configureContentView() {
        let bounds = NSRect(origin: .zero, size: frame.size)
        contentContainerView.frame = bounds
        contentContainerView.autoresizingMask = [.width, .height]
        contentContainerView.wantsLayer = true
        contentContainerView.layer?.backgroundColor = NSColor.clear.cgColor
        contentContainerView.onLayout = { [weak self] in
            self?.updateHitShieldFrames()
        }

        hostingView.frame = bounds
        hostingView.sizingOptions = []
        hostingView.autoresizingMask = [.width, .height]
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        contentContainerView.addSubview(hostingView)
        contentContainerView.addSubview(paperHitShieldView)
        contentContainerView.addSubview(pinHitShieldView)
        contentView = contentContainerView
        updateHitShieldFrames()
    }

    private func updateHitShieldFrames() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let bounds = contentContainerView.bounds
        if hostingView.frame != bounds {
            hostingView.frame = bounds
        }

        let rects = hitShieldRects(for: bounds)
        if paperHitShieldView.frame != rects.paper {
            paperHitShieldView.frame = rects.paper
        }
        if let pinRect = rects.pin {
            pinHitShieldView.isHidden = false
            if pinHitShieldView.frame != pinRect {
                pinHitShieldView.frame = pinRect
            }
        } else {
            pinHitShieldView.isHidden = true
            pinHitShieldView.frame = .zero
        }
    }

    private func installTrackingArea() {
        if let existing = trackingArea {
            contentContainerView.removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        contentContainerView.addTrackingArea(area)
        trackingArea = area
    }

    func updateTint(_ tint: NoteTint) {
        _ = tint
        hostingView.needsDisplay = true
        if dockedEdge != nil {
            invalidateShadow()
        }
    }

    func setAlwaysOnTop(_ alwaysOnTop: Bool) {
        guard isAlwaysOnTop != alwaysOnTop else { return }
        isAlwaysOnTop = alwaysOnTop
        applyAlwaysOnTopLevel()
    }

    private func applyAlwaysOnTopLevel() {
        isFloatingPanel = isAlwaysOnTop
        level = isAlwaysOnTop ? .floating : .normal
    }

    func setDocked(_ edge: DockedEdge?) {
        dragExpandTimer?.invalidate()
        dragExpandTimer = nil
        resetCustomCursorIfNeeded()
        isAnimatingUndock = false
        dockedEdge = edge
        applyDockedAppearance(edge)
    }

    /// Prepares the panel to smoothly animate outward from the docked tab
    /// without snapping to `undockedMinSize` before the expand animation begins.
    func prepareForUndockAnimation() {
        dragExpandTimer?.invalidate()
        dragExpandTimer = nil
        resetCustomCursorIfNeeded()
        isAnimatingUndock = true
        dockedEdge = nil
        performProgrammaticFrameChange {
            minSize = Self.dockedMinSize
            maxSize = Self.undockedMaxSize
            hasShadow = false
        }
        updateHitShieldFrames()
    }

    /// Restores full undocked paper bounds once expansion finishes.
    func finishUndockAppearance() {
        guard dockedEdge == nil else { return }
        isAnimatingUndock = false
        applyDockedAppearance(nil)
        displayIfNeeded()
        CATransaction.flush()
    }

    private func applyDockedAppearance(_ edge: DockedEdge?) {
        performProgrammaticFrameChange {
            if edge != nil {
                minSize = Self.dockedMinSize
                maxSize = Self.undockedMaxSize
                // Flush edge pull-tab has zero outer shadow margin, so a subtle native shadow lifts it cleanly.
                hasShadow = true
            } else {
                minSize = Self.undockedMinSize
                maxSize = Self.undockedMaxSize
                // Undocked physical paper renders its own custom multi-layer shadows inside transparent margins.
                hasShadow = false
            }

            isMovableByWindowBackground = false
            backgroundColor = .clear
            isOpaque = false
            applyAlwaysOnTopLevel()
            collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        }
        updateHitShieldFrames()
        if edge != nil {
            invalidateShadow()
        }
    }

    // MARK: - Smooth Drag-Away Expansion

    /// Smoothly morphs the panel from the docked tab size to the full undocked size
    /// while keeping the grab point locked to the user's live mouse cursor.
    func beginSmoothDragExpansion(
        from startSize: NSSize,
        to targetSize: NSSize,
        grabFraction: NSPoint
    ) {
        dragExpandTimer?.invalidate()
        dragExpandStartTime = CACurrentMediaTime()
        dragExpandStartSize = startSize
        dragExpandTargetSize = targetSize
        dragExpandTargetGrabFraction = grabFraction
        dragUndockGrabOffset = NSPoint(
            x: targetSize.width * grabFraction.x,
            y: targetSize.height * grabFraction.y
        )

        let duration: CFTimeInterval = 0.16
        let timer = Timer(timeInterval: 1.0 / 120.0, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else {
                    timer.invalidate()
                    return
                }
                let elapsed = CACurrentMediaTime() - self.dragExpandStartTime
                let rawT = min(max(elapsed / duration, 0), 1)
                let t = 1 - pow(1 - rawT, 3)

                let currentWidth = self.dragExpandStartSize.width
                    + (self.dragExpandTargetSize.width - self.dragExpandStartSize.width) * t
                let currentHeight = self.dragExpandStartSize.height
                    + (self.dragExpandTargetSize.height - self.dragExpandStartSize.height) * t

                let mouse = self.screenMouseLocationProvider()
                let currentGrabOffset = NSPoint(
                    x: currentWidth * self.dragExpandTargetGrabFraction.x,
                    y: currentHeight * self.dragExpandTargetGrabFraction.y
                )
                let newRect = NSRect(
                    x: mouse.x - currentGrabOffset.x,
                    y: mouse.y - currentGrabOffset.y,
                    width: currentWidth,
                    height: currentHeight
                )

                self.performProgrammaticFrameChange {
                    self.setFrame(newRect, display: true)
                }

                if rawT >= 1 {
                    timer.invalidate()
                    self.dragExpandTimer = nil
                    self.finishUndockAppearance()
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragExpandTimer = timer
    }

    func finishDragExpansionIfNeeded() {
        guard dragExpandTimer != nil else {
            finishUndockAppearance()
            return
        }
        dragExpandTimer?.invalidate()
        dragExpandTimer = nil

        let mouse = screenMouseLocationProvider()
        let finalRect = NSRect(
            x: mouse.x - dragUndockGrabOffset.x,
            y: mouse.y - dragUndockGrabOffset.y,
            width: dragExpandTargetSize.width,
            height: dragExpandTargetSize.height
        )
        performProgrammaticFrameChange {
            setFrame(finalRect, display: true)
        }
        finishUndockAppearance()
    }

    // MARK: - Frame Constraining

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        if dockedEdge != nil || isTrackingGesture {
            return frameRect
        }
        let targetScreen = screen
            ?? bestScreen(for: frameRect)
            ?? self.screen
            ?? NSScreen.main
        if let visible = targetScreen?.visibleFrame {
            var constrained = frameRect
            let maxAllowedTop = visible.maxY + PaperCanvasMetrics.topInset
            if constrained.maxY > maxAllowedTop {
                constrained.origin.y = maxAllowedTop - constrained.height
            }
            return constrained
        }
        return frameRect
    }

    private func bestScreen(for rect: NSRect) -> NSScreen? {
        var best: NSScreen?
        var bestArea: CGFloat = 0
        for candidate in NSScreen.screens {
            let intersection = candidate.frame.intersection(rect)
            if !intersection.isNull {
                let area = intersection.width * intersection.height
                if area > bestArea {
                    bestArea = area
                    best = candidate
                }
            }
        }
        return best
    }

    private func constrainedDragOrigin(for candidateOrigin: NSPoint) -> NSPoint {
        let currentMouse = screenMouseLocationProvider()
        let mouseScreen = NSScreen.screens.first(where: { $0.frame.contains(currentMouse) })
            ?? self.screen
            ?? NSScreen.main
        guard let visible = mouseScreen?.visibleFrame else { return candidateOrigin }

        var constrained = candidateOrigin
        // Allow dragging the visible paper up to 56pt past visible.maxY during active drag
        // so intentional top-edge push-to-dock (>= 36pt past visible.maxY) works smoothly.
        let maxAllowedOriginY = visible.maxY + PaperCanvasMetrics.topInset + 56 - frame.height
        if constrained.y > maxAllowedOriginY {
            constrained.y = maxAllowedOriginY
        }
        return constrained
    }

    // MARK: - Hover & Cursor Tracking

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if dockedEdge != nil && !isTrackingGesture {
            onDockHoverChanged?(self, true)
        } else if dockedEdge == nil && !isTrackingGesture {
            updateHoverCursor(for: event.locationInWindow)
        }
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if dockedEdge == nil && !isTrackingGesture {
            updateHoverCursor(for: event.locationInWindow)
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if dockedEdge != nil && !isTrackingGesture {
            onDockHoverChanged?(self, false)
        }
        if !isTrackingGesture && !isResizingPaper {
            resetCustomCursorIfNeeded()
        }
    }

    // MARK: - Native Modal Event Tracking Dispatch

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .leftMouseDown else {
            super.sendEvent(event)
            return
        }

        if let edge = dockedEdge {
            trackDockedTabInteraction(edge: edge)
            return
        }

        switch hitAction(at: event.locationInWindow) {
        case .resize(let edge):
            trackPaperResize(edge: edge)

        case .pushPin:
            trackPushPinClickOrDrag()

        case .immediateDrag:
            trackImmediatePaperDrag()

        case .clickOrDrag(let threshold, let focusOnClick):
            trackClickOrDrag(
                initialEvent: event,
                threshold: threshold,
                focusOnClick: focusOnClick
            )

        case .passthrough(let shouldActivate):
            if shouldActivate {
                activateAndFocusForEditing()
            }
            super.sendEvent(event)
        }
    }

    private func runMouseTrackingLoop(_ handler: @escaping (NSEvent) -> Bool) {
        isTrackingGesture = true
        defer { isTrackingGesture = false }

        if let driver = mouseTrackingDriver {
            driver(handler)
            return
        }

        trackEvents(
            matching: [.leftMouseDragged, .leftMouseUp],
            timeout: .infinity,
            mode: .eventTracking
        ) { event, stop in
            guard let event else {
                stop.pointee = true
                return
            }
            if handler(event) || event.type == .leftMouseUp {
                stop.pointee = true
            }
        }
    }

    private func forwardToSuperSendEvent(_ event: NSEvent) {
        super.sendEvent(event)
    }

    private func activateAndFocusForEditing() {
        if !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
        }
        makeKeyAndOrderFront(nil)
    }

    // MARK: - Tracking Loops (Drag, Push-Pin, Resize, Docked Tab)

    private func trackImmediatePaperDrag() {
        orderFrontRegardless()
        let startMouse = screenMouseLocationProvider()
        let startOrigin = frame.origin
        var didMove = false

        // Pressing & holding the top paper header immediately lifts the card & pulls the pin up.
        beginDragVisualLift(at: startMouse)

        defer {
            endDragVisualLift(playSettleHaptic: false)
        }

        runMouseTrackingLoop { [weak self] event in
            guard let self else { return true }
            let currentMouse = self.screenMouseLocationProvider()

            switch event.type {
            case .leftMouseDragged:
                if !didMove {
                    didMove = true
                    self.onUserDragStarted?(self)
                }
                self.movePanelDuringDrag(
                    startMouse: startMouse,
                    startOrigin: startOrigin,
                    currentMouse: currentMouse
                )
                return false

            case .leftMouseUp:
                self.endDragVisualLift(playSettleHaptic: didMove)
                if didMove {
                    self.onUserDragEnded?(self, currentMouse)
                } else {
                    self.activateAndFocusForEditing()
                }
                return true

            default:
                return false
            }
        }
    }

    private func trackPushPinClickOrDrag() {
        let startMouse = screenMouseLocationProvider()
        let startOrigin = frame.origin
        var isDragging = false

        defer {
            endDragVisualLift(playSettleHaptic: false)
        }

        runMouseTrackingLoop { [weak self] event in
            guard let self else { return true }
            let currentMouse = self.screenMouseLocationProvider()

            switch event.type {
            case .leftMouseDragged:
                if !isDragging {
                    let distance = hypot(currentMouse.x - startMouse.x, currentMouse.y - startMouse.y)
                    guard distance > 4 else { return false }
                    isDragging = true
                    self.orderFrontRegardless()
                    self.beginDragVisualLift(at: startMouse)
                    self.onUserDragStarted?(self)
                }
                self.movePanelDuringDrag(
                    startMouse: startMouse,
                    startOrigin: startOrigin,
                    currentMouse: currentMouse
                )
                return false

            case .leftMouseUp:
                if isDragging {
                    self.endDragVisualLift(playSettleHaptic: true)
                    self.onUserDragEnded?(self, currentMouse)
                } else {
                    self.onPinTapped?(self)
                }
                return true

            default:
                return false
            }
        }
    }

    private func trackClickOrDrag(
        initialEvent: NSEvent,
        threshold: CGFloat,
        focusOnClick: Bool
    ) {
        let startMouse = screenMouseLocationProvider()
        let startOrigin = frame.origin
        var isDragging = false

        defer {
            endDragVisualLift(playSettleHaptic: false)
        }

        runMouseTrackingLoop { [weak self] event in
            guard let self else { return true }
            let currentMouse = self.screenMouseLocationProvider()

            switch event.type {
            case .leftMouseDragged:
                if !isDragging {
                    let distance = hypot(currentMouse.x - startMouse.x, currentMouse.y - startMouse.y)
                    guard distance > threshold else { return false }
                    isDragging = true
                    self.orderFrontRegardless()
                    self.beginDragVisualLift(at: startMouse)
                    self.onUserDragStarted?(self)
                }
                self.movePanelDuringDrag(
                    startMouse: startMouse,
                    startOrigin: startOrigin,
                    currentMouse: currentMouse
                )
                return false

            case .leftMouseUp:
                if isDragging {
                    self.endDragVisualLift(playSettleHaptic: true)
                    self.onUserDragEnded?(self, currentMouse)
                } else {
                    if focusOnClick {
                        self.activateAndFocusForEditing()
                    }
                    self.forwardToSuperSendEvent(initialEvent)
                    self.forwardToSuperSendEvent(event)
                }
                return true

            default:
                return false
            }
        }
    }

    private func beginDragVisualLift(at mouse: NSPoint) {
        lastDragMouseX = mouse.x
        smoothedDragTilt = 0
        interactionState.isDragging = true
        interactionState.dragTiltDegrees = 0
        NSCursor.closedHand.set()
        isShowingCustomCursor = true
        NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
    }

    private func updateDragVisualTilt(at mouse: NSPoint) {
        let dx = mouse.x - lastDragMouseX
        lastDragMouseX = mouse.x
        // Deadzone tiny sub-2pt micro-jitter so small hand tremor never oscillates the note's rotation.
        let effectiveDX = abs(dx) < 1.5 ? 0.0 : Double(dx)
        let rawTarget = max(-1.4, min(1.4, effectiveDX * 0.085))
        smoothedDragTilt = smoothedDragTilt * 0.84 + rawTarget * 0.16
        let clamped = max(-1.4, min(1.4, smoothedDragTilt))
        if abs(interactionState.dragTiltDegrees - clamped) >= 0.06 {
            interactionState.dragTiltDegrees = clamped
        }
    }

    private func endDragVisualLift(playSettleHaptic: Bool) {
        let wasDragging = interactionState.isDragging
        if interactionState.isDragging {
            interactionState.isDragging = false
        }
        if interactionState.dragTiltDegrees != 0 {
            interactionState.dragTiltDegrees = 0
        }
        smoothedDragTilt = 0
        if wasDragging {
            updateHoverCursor(for: mouseLocationOutsideOfEventStream)
        }
        if wasDragging && playSettleHaptic {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    private func movePanelDuringDrag(
        startMouse: NSPoint,
        startOrigin: NSPoint,
        currentMouse: NSPoint
    ) {
        let candidateOrigin = NSPoint(
            x: startOrigin.x + (currentMouse.x - startMouse.x),
            y: startOrigin.y + (currentMouse.y - startMouse.y)
        )
        let constrainedOrigin = constrainedDragOrigin(for: candidateOrigin)
        let alignedOrigin = NSPoint(
            x: constrainedOrigin.x.rounded(),
            y: constrainedOrigin.y.rounded()
        )
        performProgrammaticFrameChange {
            setFrameOrigin(alignedOrigin)
        }
        NSCursor.closedHand.set()
        isShowingCustomCursor = true
        updateDragVisualTilt(at: currentMouse)
        onUserDragProgress?(self, currentMouse)
    }

    private func trackPaperResize(edge: ResizeEdge) {
        let startMouse = screenMouseLocationProvider()
        let startFrame = frame
        isResizingPaper = true
        cursor(for: edge).set()
        isShowingCustomCursor = true
        onResizeStarted?(self)

        defer {
            isResizingPaper = false
        }

        runMouseTrackingLoop { [weak self] event in
            guard let self else { return true }
            let currentMouse = self.screenMouseLocationProvider()

            switch event.type {
            case .leftMouseDragged:
                let deltaX = currentMouse.x - startMouse.x
                let deltaY = currentMouse.y - startMouse.y
                let minW = Self.undockedMinSize.width
                let maxW = Self.undockedMaxSize.width
                let minH = Self.undockedMinSize.height
                let maxH = Self.undockedMaxSize.height

                var newX = startFrame.origin.x
                var newY = startFrame.origin.y
                var newWidth = startFrame.width
                var newHeight = startFrame.height

                switch edge {
                case .right, .topRight, .bottomRight:
                    newWidth = min(max(startFrame.width + deltaX, minW), maxW)
                case .left, .topLeft, .bottomLeft:
                    newWidth = min(max(startFrame.width - deltaX, minW), maxW)
                    newX = startFrame.maxX - newWidth
                case .top, .bottom:
                    break
                }

                switch edge {
                case .top, .topLeft, .topRight:
                    newHeight = min(max(startFrame.height + deltaY, minH), maxH)
                case .bottom, .bottomLeft, .bottomRight:
                    newHeight = min(max(startFrame.height - deltaY, minH), maxH)
                    newY = startFrame.maxY - newHeight
                case .left, .right:
                    break
                }

                let targetRect = NSRect(x: newX, y: newY, width: newWidth, height: newHeight)
                self.performProgrammaticFrameChange {
                    self.setFrame(targetRect, display: true)
                }
                self.cursor(for: edge).set()
                return false

            case .leftMouseUp:
                self.isResizingPaper = false
                self.onResizeEnded?(self)
                self.updateHoverCursor(for: event.locationInWindow)
                return true

            default:
                return false
            }
        }
    }

    private func trackDockedTabInteraction(edge: DockedEdge) {
        let startMouse = screenMouseLocationProvider()
        var didPull = false
        var didUndock = false
        var grabOffset = NSPoint.zero

        defer {
            endDragVisualLift(playSettleHaptic: false)
        }

        runMouseTrackingLoop { [weak self] event in
            guard let self else { return true }
            let currentMouse = self.screenMouseLocationProvider()

            switch event.type {
            case .leftMouseDragged:
                if !didUndock {
                    let awayDistance = self.signedDistanceAway(
                        from: edge,
                        start: startMouse,
                        current: currentMouse
                    )
                    let totalDistance = hypot(
                        currentMouse.x - startMouse.x,
                        currentMouse.y - startMouse.y
                    )

                    if awayDistance > 18 {
                        didUndock = true
                        grabOffset = self.onDragAwayUndock?(self, edge, currentMouse) ?? .zero
                        self.dragUndockGrabOffset = grabOffset
                        self.beginDragVisualLift(at: currentMouse)
                        self.onUserDragStarted?(self)
                    } else if totalDistance > 4 {
                        didPull = true
                        self.onDockTabPulling?(self, edge, max(0, min(awayDistance, 18)))
                    }
                } else if self.dragExpandTimer == nil {
                    let candidateOrigin = NSPoint(
                        x: currentMouse.x - grabOffset.x,
                        y: currentMouse.y - grabOffset.y
                    )
                    let constrainedOrigin = self.constrainedDragOrigin(for: candidateOrigin)
                    let alignedOrigin = NSPoint(
                        x: constrainedOrigin.x.rounded(),
                        y: constrainedOrigin.y.rounded()
                    )
                    self.performProgrammaticFrameChange {
                        self.setFrameOrigin(alignedOrigin)
                    }
                    NSCursor.closedHand.set()
                    self.isShowingCustomCursor = true
                    self.updateDragVisualTilt(at: currentMouse)
                    self.onUserDragProgress?(self, currentMouse)
                }
                return false

            case .leftMouseUp:
                if didUndock {
                    self.finishDragExpansionIfNeeded()
                    self.endDragVisualLift(playSettleHaptic: true)
                    self.onUserDragEnded?(self, currentMouse)
                } else {
                    let totalDistance = hypot(
                        currentMouse.x - startMouse.x,
                        currentMouse.y - startMouse.y
                    )
                    if !didPull || totalDistance <= 5 {
                        self.onDockTabClicked?(self)
                    } else {
                        self.onDockTabPullCanceled?(self)
                    }
                }
                return true

            default:
                return false
            }
        }
    }

    // MARK: - Hit Zone Classification

    func isPointInPushPin(_ windowPoint: NSPoint) -> Bool {
        guard dockedEdge == nil else { return false }
        let paper = visiblePaperRectInWindow
        return abs(windowPoint.x - paper.midX) <= Self.pushPinHitHalfWidth + Self.hitShieldRoundingPad
            && windowPoint.y >= paper.maxY - Self.pushPinPaperOverlap
            && windowPoint.y <= frame.height
    }

    func hoverCursor(at windowPoint: NSPoint) -> NSCursor? {
        guard dockedEdge == nil else { return nil }
        if let edge = resizeEdge(at: windowPoint) {
            return cursor(for: edge)
        }
        if isPointInPushPin(windowPoint) {
            return .pointingHand
        }
        return nil
    }

    private func hitAction(at windowPoint: NSPoint) -> UndockedHitAction {
        if let edge = resizeEdge(at: windowPoint, outerBand: Self.resizeOuterBand + Self.hitShieldRoundingPad) {
            return .resize(edge)
        }

        // Protruding 3D push-pin at top-center (straddling above and onto paper top edge).
        if isPointInPushPin(windowPoint) {
            return .pushPin
        }

        let paper = visiblePaperRectInWindow

        // Clicks in the transparent margin outside the physical paper sheet pass through without activating.
        guard paper.contains(windowPoint) else {
            return .passthrough(shouldActivate: false)
        }

        // Top-right hover buttons (three pixel-identical 24×24 Liquid Glass circles for Draw, `...`, & `×`):
        // pass through immediately so drawing, menu, & close work cleanly.
        let controlsBarBottom = paper.maxY - 34
        if windowPoint.y >= controlsBarBottom && windowPoint.x >= paper.maxX - 96 {
            return .passthrough(shouldActivate: true)
        }

        // Adjacent strip where inline "Delete note" or "Clear / Done" confirmation can appear: click fires button, drag moves note.
        if windowPoint.y >= controlsBarBottom && windowPoint.x >= paper.maxX - 168 {
            return .clickOrDrag(threshold: 4, focusOnClick: false)
        }

        // Generous 34pt top paper header drag strip: immediate 1:1 drag on the first pixel.
        if windowPoint.y >= paper.maxY - 34 {
            return .immediateDrag
        }

        // In PaperKit drawing mode, route all interior paper clicks/drags directly to the drawing canvas & toolbar.
        if interactionState.isDrawingMode {
            return .passthrough(shouldActivate: true)
        }

        // Never hijack drags on a visible overlay NSScroller thumb/track inside the right paper margin.
        if contentContainerView.hitTest(windowPoint) is NSScroller {
            return .passthrough(shouldActivate: true)
        }

        // Reserve the bottom-right 42×42pt page-curl corner inside the paper for SwiftUI hover/click tear-off
        // (outer 10pt / inner 8pt resize rim was already handled above).
        if windowPoint.x >= paper.maxX - 42 && windowPoint.y <= paper.minY + 42 {
            return .passthrough(shouldActivate: true)
        }

        // Generous 14pt left, right, and bottom blank paper margins outside the text editing area.
        let inLeftMargin = windowPoint.x < paper.minX + 14
        let inRightMargin = windowPoint.x > paper.maxX - 14
        let inBottomMargin = windowPoint.y < paper.minY + 14
        if inLeftMargin || inRightMargin || inBottomMargin {
            return .clickOrDrag(threshold: 5, focusOnClick: true)
        }

        // Interior MarkdownTextView: activate immediately so typing, selection, checkboxes, & links work on 1st click.
        return .passthrough(shouldActivate: true)
    }

    private func resizeEdge(
        at windowPoint: NSPoint,
        outerBand: CGFloat = StickyNotePanel.resizeOuterBand
    ) -> ResizeEdge? {
        let paper = visiblePaperRectInWindow
        let innerBand = Self.resizeInnerBand
        let cornerSpan = Self.resizeCornerSpan
        let pinCutoutHalfWidth = Self.pushPinCutoutHalfWidth

        let expandedBounds = paper.insetBy(dx: -outerBand, dy: -outerBand)
        guard expandedBounds.contains(windowPoint) else { return nil }

        let nearLeft = windowPoint.x >= paper.minX - outerBand && windowPoint.x <= paper.minX + innerBand
        let nearRight = windowPoint.x >= paper.maxX - innerBand && windowPoint.x <= paper.maxX + outerBand
        let nearBottom = windowPoint.y >= paper.minY - outerBand && windowPoint.y <= paper.minY + innerBand
        let nearTop = windowPoint.y >= paper.maxY - innerBand && windowPoint.y <= paper.maxY + outerBand

        let inLeftCornerBand = windowPoint.x >= paper.minX - outerBand && windowPoint.x <= paper.minX + cornerSpan
        let inRightCornerBand = windowPoint.x >= paper.maxX - cornerSpan && windowPoint.x <= paper.maxX + outerBand
        let inBottomCornerBand = windowPoint.y >= paper.minY - outerBand && windowPoint.y <= paper.minY + cornerSpan
        let inTopCornerBand = windowPoint.y >= paper.maxY - cornerSpan && windowPoint.y <= paper.maxY + outerBand

        if (nearLeft && inTopCornerBand) || (nearTop && inLeftCornerBand) {
            return .topLeft
        }
        if (nearRight && inTopCornerBand) || (nearTop && inRightCornerBand) {
            return .topRight
        }
        if (nearLeft && inBottomCornerBand) || (nearBottom && inLeftCornerBand) {
            return .bottomLeft
        }
        if (nearRight && inBottomCornerBand) || (nearBottom && inRightCornerBand) {
            return .bottomRight
        }
        if nearLeft {
            return .left
        }
        if nearRight {
            return .right
        }
        if nearBottom {
            return .bottom
        }
        if nearTop {
            if abs(windowPoint.x - paper.midX) <= pinCutoutHalfWidth {
                return nil
            }
            return .top
        }
        return nil
    }

    private func updateHoverCursor(for windowPoint: NSPoint) {
        if let custom = hoverCursor(at: windowPoint) {
            custom.set()
            isShowingCustomCursor = true
        } else {
            resetCustomCursorIfNeeded()
        }
    }

    private func resetCustomCursorIfNeeded() {
        guard isShowingCustomCursor else { return }
        isShowingCustomCursor = false
        NSCursor.arrow.set()
    }

    private func cursor(for edge: ResizeEdge) -> NSCursor {
        switch edge {
        case .left:
            return NSCursor.frameResize(position: .left, directions: .all)
        case .right:
            return NSCursor.frameResize(position: .right, directions: .all)
        case .top:
            return NSCursor.frameResize(position: .top, directions: .all)
        case .bottom:
            return NSCursor.frameResize(position: .bottom, directions: .all)
        case .topLeft:
            return NSCursor.frameResize(position: .topLeft, directions: .all)
        case .topRight:
            return NSCursor.frameResize(position: .topRight, directions: .all)
        case .bottomLeft:
            return NSCursor.frameResize(position: .bottomLeft, directions: .all)
        case .bottomRight:
            return NSCursor.frameResize(position: .bottomRight, directions: .all)
        }
    }

    private func signedDistanceAway(
        from edge: DockedEdge,
        start: NSPoint,
        current: NSPoint
    ) -> CGFloat {
        switch edge {
        case .left:
            return current.x - start.x
        case .right:
            return start.x - current.x
        case .top:
            return start.y - current.y
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
