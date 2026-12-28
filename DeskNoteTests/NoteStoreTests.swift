import AppKit
import XCTest
@testable import DeskNote

@MainActor
final class NoteStoreTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("DeskNoteTests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    func testCreateUpdatePersistAndReload() {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL, saveDebounceInterval: 0.01)

        let note = store.createNote(
            content: "# Focus\n- [ ] Finish build",
            frame: NoteFrame(x: 100, y: 200, width: 300, height: 260),
            tint: .sage,
            paperPattern: .dotted
        )
        store.updateContent(id: note.id, content: "# Focus\n- [x] Finish build")
        store.flushSave()

        let reloaded = NoteStore(storageURL: fileURL)
        XCTAssertEqual(reloaded.notes.count, 1)
        let loaded = reloaded.note(for: note.id)
        XCTAssertEqual(loaded?.content, "# Focus\n- [x] Finish build")
        XCTAssertEqual(loaded?.tint, .sage)
        XCTAssertEqual(loaded?.paperPattern, .dotted)
        XCTAssertEqual(loaded?.frame, NoteFrame(x: 100, y: 200, width: 300, height: 260))
        XCTAssertEqual(loaded?.isPinned, true)
    }

    func testPinUnpinAndDelete() {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)

        let first = store.createNote(content: "First")
        let second = store.createNote(content: "Second")
        XCTAssertEqual(store.pinnedNotes.count, 2)

        store.setPinned(id: first.id, isPinned: false)
        XCTAssertEqual(store.pinnedNotes.count, 1)
        XCTAssertEqual(store.pinnedNotes.first?.id, second.id)

        store.unpinAll()
        XCTAssertTrue(store.pinnedNotes.isEmpty)

        store.deleteNote(id: first.id)
        XCTAssertEqual(store.notes.count, 1)
        XCTAssertNil(store.note(for: first.id))
    }

    func testAlwaysOnTopAndDockedEdgePersistence() {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)

        let originalFrame = NoteFrame(x: 180, y: 240, width: 300, height: 260)
        let note = store.createNote(content: "Docked note", frame: originalFrame)
        XCTAssertTrue(note.isAlwaysOnTop)
        XCTAssertNil(note.dockedEdge)
        XCTAssertNil(note.undockedFrame)

        store.setAlwaysOnTop(id: note.id, isAlwaysOnTop: false)
        store.setDockedEdge(id: note.id, edge: .right, undockedFrame: originalFrame)

        let reloaded = NoteStore(storageURL: fileURL)
        let loaded = reloaded.note(for: note.id)
        XCTAssertEqual(loaded?.isAlwaysOnTop, false)
        XCTAssertEqual(loaded?.dockedEdge, .right)
        XCTAssertEqual(loaded?.undockedFrame, originalFrame)

        reloaded.setDockedEdge(id: note.id, edge: nil, undockedFrame: nil)
        reloaded.setAlwaysOnTop(id: note.id, isAlwaysOnTop: true)

        let reloadedAgain = NoteStore(storageURL: fileURL)
        let undocked = reloadedAgain.note(for: note.id)
        XCTAssertEqual(undocked?.isAlwaysOnTop, true)
        XCTAssertNil(undocked?.dockedEdge)
        XCTAssertNil(undocked?.undockedFrame)
    }

    func testBackwardCompatibleJSONDecoding() throws {
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let legacyID = UUID()
        let legacyJSON = """
        [
          {
            "content": "Legacy note",
            "createdAt": "2026-01-15T10:00:00Z",
            "frame": {
              "height": 240,
              "width": 280,
              "x": 120,
              "y": 300
            },
            "id": "\(legacyID.uuidString)",
            "isPinned": true,
            "paperPattern": "lined",
            "tint": "warm",
            "updatedAt": "2026-01-15T10:05:00Z"
          }
        ]
        """
        try Data(legacyJSON.utf8).write(to: fileURL)

        let store = NoteStore(storageURL: fileURL)
        XCTAssertEqual(store.notes.count, 1)
        let loaded = try XCTUnwrap(store.note(for: legacyID))
        XCTAssertEqual(loaded.content, "Legacy note")
        XCTAssertEqual(loaded.tint, .warm)
        XCTAssertEqual(loaded.paperPattern, .lined)
        XCTAssertEqual(loaded.isPinned, true)
        XCTAssertEqual(loaded.isAlwaysOnTop, true)
        XCTAssertNil(loaded.dockedEdge)
        XCTAssertNil(loaded.undockedFrame)
    }

    func testIntentionalVisiblePaperEdgeDockDetection() {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 875)
        let panelWidth: CGFloat = 280 + PaperCanvasMetrics.sideInset * 2
        let panelHeight: CGFloat = 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset

        // Placing a note neatly 10pt from any edge must NOT accidentally dock it.
        let tenPtLeftFrame = NSRect(x: 10 - PaperCanvasMetrics.sideInset, y: 300, width: panelWidth, height: panelHeight)
        XCTAssertNil(manager.detectDockEdge(for: tenPtLeftFrame, mouseLocation: NSPoint(x: 80, y: 400), in: screen))

        // Left edge: visible paper minX == 2 snaps; minX == 3 does not.
        let leftSnapFrame = NSRect(x: 2 - PaperCanvasMetrics.sideInset, y: 300, width: panelWidth, height: panelHeight)
        XCTAssertEqual(manager.detectDockEdge(for: leftSnapFrame, mouseLocation: NSPoint(x: 80, y: 400), in: screen), .left)

        let leftNoSnapFrame = NSRect(x: 3 - PaperCanvasMetrics.sideInset, y: 300, width: panelWidth, height: panelHeight)
        XCTAssertNil(manager.detectDockEdge(for: leftNoSnapFrame, mouseLocation: NSPoint(x: 80, y: 400), in: screen))

        // Right edge: visible paper maxX == 1438 (2pt from 1440) snaps; 1437 does not.
        let rightSnapFrame = NSRect(
            x: screen.maxX - 2 + PaperCanvasMetrics.sideInset - panelWidth,
            y: 300,
            width: panelWidth,
            height: panelHeight
        )
        XCTAssertEqual(manager.detectDockEdge(for: rightSnapFrame, mouseLocation: NSPoint(x: 1350, y: 400), in: screen), .right)

        let rightNoSnapFrame = NSRect(
            x: screen.maxX - 3 + PaperCanvasMetrics.sideInset - panelWidth,
            y: 300,
            width: panelWidth,
            height: panelHeight
        )
        XCTAssertNil(manager.detectDockEdge(for: rightNoSnapFrame, mouseLocation: NSPoint(x: 1350, y: 400), in: screen))

        // Top edge: visible paper maxY == 873 (2pt from 875) snaps; 872 does not.
        let topSnapFrame = NSRect(
            x: 500,
            y: screen.maxY - 2 + PaperCanvasMetrics.topInset - panelHeight,
            width: panelWidth,
            height: panelHeight
        )
        XCTAssertEqual(manager.detectDockEdge(for: topSnapFrame, mouseLocation: NSPoint(x: 600, y: 800), in: screen), .top)

        let topNoSnapFrame = NSRect(
            x: 500,
            y: screen.maxY - 3 + PaperCanvasMetrics.topInset - panelHeight,
            width: panelWidth,
            height: panelHeight
        )
        XCTAssertNil(manager.detectDockEdge(for: topNoSnapFrame, mouseLocation: NSPoint(x: 600, y: 800), in: screen))

        // Cursor pushed within <= 3pt of a screen edge also triggers intentional dock.
        let midScreenFrame = NSRect(x: 100, y: 300, width: panelWidth, height: panelHeight)
        XCTAssertEqual(manager.detectDockEdge(for: midScreenFrame, mouseLocation: NSPoint(x: 3, y: 400), in: screen), .left)
        XCTAssertNil(manager.detectDockEdge(for: midScreenFrame, mouseLocation: NSPoint(x: 4, y: 400), in: screen))
    }

    func testTrackEventsHeaderDragIntentionalDockAndTabClickUndock() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 875)

        let panelWidth: CGFloat = 280 + PaperCanvasMetrics.sideInset * 2
        let panelHeight: CGFloat = 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        let startOrigin = NSPoint(x: visible.midX - panelWidth / 2, y: visible.midY - panelHeight / 2)
        let note = store.createNote(
            content: "Draggable paper",
            frame: NoteFrame(NSRect(origin: startOrigin, size: NSSize(width: panelWidth, height: panelHeight)))
        )

        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        let headerLocal = NSPoint(
            x: PaperCanvasMetrics.sideInset + 40,
            y: panel.visiblePaperRectInWindow.maxY - 10
        )

        // 1. Header drag moves note by (+60, -40) and persists cleanly.
        let drag1Start = NSPoint(x: panel.frame.minX + 60, y: panel.frame.maxY - PaperCanvasMetrics.topInset - 10)
        try performTrackedGesture(
            on: panel,
            localPoint: headerLocal,
            startMouse: drag1Start,
            steps: [
                (.leftMouseDragged, NSPoint(x: drag1Start.x + 60, y: drag1Start.y - 40)),
                (.leftMouseUp, NSPoint(x: drag1Start.x + 60, y: drag1Start.y - 40))
            ]
        )

        XCTAssertEqual(panel.frame.origin.x, startOrigin.x + 60, accuracy: 1)
        XCTAssertEqual(panel.frame.origin.y, startOrigin.y - 40, accuracy: 1)
        XCTAssertEqual(store.note(for: note.id)?.frame?.x ?? -1, Double(panel.frame.origin.x), accuracy: 1)
        XCTAssertNil(store.note(for: note.id)?.dockedEdge)

        // 2. Placing paper 10pt from left screen edge does NOT accidentally dock.
        let tenPtLeftX = visible.minX + 10 - PaperCanvasMetrics.sideInset
        let deltaTo10pt = tenPtLeftX - panel.frame.origin.x
        let drag2Start = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        try performTrackedGesture(
            on: panel,
            localPoint: headerLocal,
            startMouse: drag2Start,
            steps: [
                (.leftMouseDragged, NSPoint(x: drag2Start.x + deltaTo10pt, y: drag2Start.y)),
                (.leftMouseUp, NSPoint(x: drag2Start.x + deltaTo10pt, y: drag2Start.y))
            ]
        )
        XCTAssertNil(panel.dockedEdge)
        XCTAssertNil(store.note(for: note.id)?.dockedEdge)

        // 3. Deliberately pushing paper flush (<= 2pt) against left screen edge docks cleanly.
        let flushLeftX = visible.minX + 1 - PaperCanvasMetrics.sideInset
        let deltaToFlush = flushLeftX - panel.frame.origin.x
        let drag3Start = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        try performTrackedGesture(
            on: panel,
            localPoint: headerLocal,
            startMouse: drag3Start,
            steps: [
                (.leftMouseDragged, NSPoint(x: drag3Start.x + deltaToFlush, y: drag3Start.y)),
                (.leftMouseUp, NSPoint(x: drag3Start.x + deltaToFlush, y: drag3Start.y))
            ]
        )
        XCTAssertEqual(panel.dockedEdge, .left)
        XCTAssertEqual(store.note(for: note.id)?.dockedEdge, .left)
        XCTAssertNotNil(store.note(for: note.id)?.undockedFrame)

        // 4. Clicking the docked tab (<= 5pt movement) smoothly undocks back onto the desktop.
        let tabPoint = NSPoint(x: 10, y: 40)
        let tabScreenPoint = NSPoint(x: visible.minX + 10, y: panel.frame.midY)
        try performTrackedGesture(
            on: panel,
            localPoint: tabPoint,
            startMouse: tabScreenPoint,
            steps: [
                (.leftMouseUp, tabScreenPoint)
            ]
        )
        XCTAssertNil(panel.dockedEdge)
        XCTAssertNil(store.note(for: note.id)?.dockedEdge)
    }

    func testTrackEventsPushPinClickVsDrag() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 875)

        let panelWidth: CGFloat = 280 + PaperCanvasMetrics.sideInset * 2
        let panelHeight: CGFloat = 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        let startOrigin = NSPoint(x: visible.midX - panelWidth / 2, y: visible.midY - panelHeight / 2)
        let note = store.createNote(
            content: "Pin test",
            frame: NoteFrame(NSRect(origin: startOrigin, size: NSSize(width: panelWidth, height: panelHeight)))
        )

        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        let pinLocal = NSPoint(
            x: panel.visiblePaperRectInWindow.midX,
            y: panel.visiblePaperRectInWindow.maxY + 4
        )
        let pinScreen = NSPoint(x: panel.frame.midX, y: panel.frame.maxY - PaperCanvasMetrics.topInset + 4)

        // 1. Click push-pin (<= 4pt): toggles isAlwaysOnTop deterministically.
        XCTAssertEqual(store.note(for: note.id)?.isAlwaysOnTop, true)
        try performTrackedGesture(
            on: panel,
            localPoint: pinLocal,
            startMouse: pinScreen,
            steps: [
                (.leftMouseDragged, NSPoint(x: pinScreen.x + 2, y: pinScreen.y - 1)),
                (.leftMouseUp, NSPoint(x: pinScreen.x + 2, y: pinScreen.y - 1))
            ]
        )
        XCTAssertEqual(store.note(for: note.id)?.isAlwaysOnTop, false)
        XCTAssertEqual(panel.level, .normal)

        // 2. Drag push-pin (> 4pt): moves note without toggling isAlwaysOnTop.
        let preDragOrigin = panel.frame.origin
        try performTrackedGesture(
            on: panel,
            localPoint: pinLocal,
            startMouse: pinScreen,
            steps: [
                (.leftMouseDragged, NSPoint(x: pinScreen.x - 40, y: pinScreen.y + 20)),
                (.leftMouseUp, NSPoint(x: pinScreen.x - 40, y: pinScreen.y + 20))
            ]
        )
        XCTAssertEqual(panel.frame.origin.x, preDragOrigin.x - 40, accuracy: 1)
        XCTAssertEqual(panel.frame.origin.y, preDragOrigin.y + 20, accuracy: 1)
        XCTAssertEqual(store.note(for: note.id)?.isAlwaysOnTop, false)
    }

    func testTrackEventsPaperEdgeResizePersistsWithoutDocking() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 875)

        let panelWidth: CGFloat = 280 + PaperCanvasMetrics.sideInset * 2
        let panelHeight: CGFloat = 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        let startOrigin = NSPoint(x: visible.midX - panelWidth / 2, y: visible.midY - panelHeight / 2)
        let note = store.createNote(
            content: "Resizable paper",
            frame: NoteFrame(NSRect(origin: startOrigin, size: NSSize(width: panelWidth, height: panelHeight)))
        )

        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        let rightEdgeLocal = NSPoint(
            x: panel.visiblePaperRectInWindow.maxX + 1,
            y: panel.visiblePaperRectInWindow.midY
        )
        let startMouse = NSPoint(x: panel.frame.maxX - PaperCanvasMetrics.sideInset, y: panel.frame.midY)

        try performTrackedGesture(
            on: panel,
            localPoint: rightEdgeLocal,
            startMouse: startMouse,
            steps: [
                (.leftMouseDragged, NSPoint(x: startMouse.x + 48, y: startMouse.y)),
                (.leftMouseUp, NSPoint(x: startMouse.x + 48, y: startMouse.y))
            ]
        )

        XCTAssertEqual(panel.frame.width, panelWidth + 48, accuracy: 1)
        XCTAssertEqual(store.note(for: note.id)?.frame?.width ?? -1, Double(panelWidth + 48), accuracy: 1)
        XCTAssertNil(store.note(for: note.id)?.dockedEdge)
    }

    func testWindowServerHitTestingCoversEntirePaperResizeBandsAndPushPinImmediately() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 875)

        let panelWidth: CGFloat = 280 + PaperCanvasMetrics.sideInset * 2
        let panelHeight: CGFloat = 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        let panelOrigin = NSPoint(x: visible.minX + 90, y: visible.minY + 130)
        let panelRect = NSRect(origin: panelOrigin, size: NSSize(width: panelWidth, height: panelHeight))

        // Opaque backdrop window directly underneath simulates another app's UI beneath the floating note.
        let backdrop = NSWindow(
            contentRect: panelRect.insetBy(dx: -80, dy: -80),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        backdrop.level = .normal
        backdrop.isOpaque = true
        backdrop.backgroundColor = .windowBackgroundColor
        backdrop.orderFrontRegardless()
        defer { backdrop.orderOut(nil) }

        let note = store.createNote(
            content: "# Title\n- [ ] Check hit testing",
            frame: NoteFrame(panelRect),
            tint: .warm,
            paperPattern: .lined
        )
        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        // Sentinel window ordered directly above `panel` isolates hit-testing to `panel` vs `backdrop`
        // regardless of any unrelated system/user floating windows.
        let sentinel = makeSentinelWindow(above: panel)
        defer { sentinel.orderOut(nil) }

        func assertFullUndockedHitCoverage(context label: String) {
            backdrop.level = panel.level
            backdrop.order(.below, relativeTo: panel.windowNumber)
            sentinel.level = panel.level
            sentinel.order(.above, relativeTo: panel.windowNumber)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
            sentinel.order(.above, relativeTo: panel.windowNumber)

            let paper = panel.visiblePaperRectInWindow
            let panelNum = panel.windowNumber
            let sentinelNum = sentinel.windowNumber

            // 1. Every interior paper point (including 7pt left/right margins, bottom edge, header, scrollbar, corners)
            var paperMisses: [NSPoint] = []
            for dy in stride(from: paper.minY + 0.5, through: paper.maxY - 0.5, by: 8.0) {
                for dx in stride(from: paper.minX + 0.5, through: paper.maxX - 0.5, by: 8.0) {
                    let screenPt = NSPoint(x: panel.frame.minX + dx, y: panel.frame.minY + dy)
                    if NSWindow.windowNumber(at: screenPt, belowWindowWithWindowNumber: sentinelNum) != panelNum {
                        paperMisses.append(NSPoint(x: dx, y: dy))
                    }
                }
            }
            XCTAssertTrue(
                paperMisses.isEmpty,
                "\(label): expected 0 paper click-through misses, got \(paperMisses.count): \(paperMisses.prefix(6))"
            )

            // 2. All 4 outer resize bands, all 4 paper corners, and left/right 7pt margin strips
            let criticalPoints: [(String, NSPoint)] = [
                ("leftOuterResize", NSPoint(x: paper.minX - 3, y: paper.midY)),
                ("rightOuterResize", NSPoint(x: paper.maxX + 3, y: paper.midY)),
                ("bottomOuterResize", NSPoint(x: paper.midX, y: paper.minY - 3)),
                ("topOuterResize", NSPoint(x: paper.minX + 40, y: paper.maxY + 3)),
                ("bottomLeftCorner", NSPoint(x: paper.minX + 0.5, y: paper.minY + 0.5)),
                ("bottomRightCorner", NSPoint(x: paper.maxX - 0.5, y: paper.minY + 0.5)),
                ("topLeftCorner", NSPoint(x: paper.minX + 0.5, y: paper.maxY - 0.5)),
                ("topRightCorner", NSPoint(x: paper.maxX - 0.5, y: paper.maxY - 0.5)),
                ("leftMargin2pt", NSPoint(x: paper.minX + 2, y: paper.midY)),
                ("rightScrollbar2pt", NSPoint(x: paper.maxX - 2, y: paper.midY)),
                ("topHeaderLeft", NSPoint(x: paper.minX + 30, y: paper.maxY - 12)),
                ("pushPinLow", NSPoint(x: paper.midX, y: paper.maxY + 4)),
                ("pushPinHigh", NSPoint(x: paper.midX, y: panel.frame.height - 2))
            ]
            for (name, local) in criticalPoints {
                let screenPt = NSPoint(x: panel.frame.minX + local.x, y: panel.frame.minY + local.y)
                let hit = NSWindow.windowNumber(at: screenPt, belowWindowWithWindowNumber: sentinelNum)
                XCTAssertEqual(hit, panelNum, "\(label): \(name) at \(local) penetrated to window \(hit)")
            }

            // 3. Outer transparent desktop margins outside resize band & pin must still pass through to backdrop
            let passthroughPoints: [(String, NSPoint)] = [
                ("farLeftMargin", NSPoint(x: 2, y: paper.midY)),
                ("farRightMargin", NSPoint(x: panel.frame.width - 2, y: paper.midY)),
                ("farBottomMargin", NSPoint(x: paper.midX, y: 3)),
                ("farTopLeftMargin", NSPoint(x: 20, y: panel.frame.height - 3)),
                ("farTopRightMargin", NSPoint(x: panel.frame.width - 20, y: panel.frame.height - 3))
            ]
            for (name, local) in passthroughPoints {
                let screenPt = NSPoint(x: panel.frame.minX + local.x, y: panel.frame.minY + local.y)
                let hit = NSWindow.windowNumber(at: screenPt, belowWindowWithWindowNumber: sentinelNum)
                XCTAssertEqual(hit, backdrop.windowNumber, "\(label): \(name) should pass through to backdrop, hit \(hit)")
            }
        }

        // Verify immediately after initial presentation (previously 0% hit for ~0.8s!)
        assertFullUndockedHitCoverage(context: "initial-lined-warm")

        // Verify AppKit in-window hitTest still reaches MarkdownTextView through the WindowServer shield
        let editorLocal = NSPoint(x: panel.visiblePaperRectInWindow.midX, y: panel.visiblePaperRectInWindow.midY)
        let hitView = panel.contentView?.hitTest(editorLocal)
        XCTAssertTrue(
            hitView is MarkdownTextView,
            "Expected contentView.hitTest to reach MarkdownTextView, got \(String(describing: hitView))"
        )

        // Verify across pattern & tint switches and after live resize (previously invalidated hit-testing!)
        store.updatePaperPattern(id: note.id, pattern: .grid)
        manager.updateTint(id: note.id, tint: .blush)
        panel.performProgrammaticFrameChange {
            panel.setFrame(
                NSRect(origin: panelOrigin, size: NSSize(width: panelWidth + 70, height: panelHeight + 50)),
                display: true
            )
        }
        assertFullUndockedHitCoverage(context: "after-pattern-tint-and-resize")

        // Verify unpinned (normal window level) note above backdrop never clicks through either
        manager.toggleAlwaysOnTop(id: note.id)
        XCTAssertEqual(panel.level, .normal)
        panel.order(.above, relativeTo: backdrop.windowNumber)
        assertFullUndockedHitCoverage(context: "unpinned-normal-level")
    }

    func testWindowServerHitTestingDockedTabAndUndockTransition() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 875)

        let panelWidth: CGFloat = 280 + PaperCanvasMetrics.sideInset * 2
        let panelHeight: CGFloat = 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        let startRect = NSRect(
            x: visible.minX + 100,
            y: visible.minY + 180,
            width: panelWidth,
            height: panelHeight
        )
        let note = store.createNote(content: "Docked hit test", frame: NoteFrame(startRect), tint: .sage)
        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        manager.dockNote(id: note.id, to: .left)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))

        let sentinel = makeSentinelWindow(above: panel)
        defer { sentinel.orderOut(nil) }
        sentinel.order(.above, relativeTo: panel.windowNumber)

        // Entire 22pt docked pull-tab (including near its rounded edges) must hit panel, never penetrate
        let tabW = panel.frame.width
        let tabH = panel.frame.height
        XCTAssertLessThanOrEqual(tabW, 30)
        for dy in stride(from: 2.0, through: tabH - 2.0, by: 6.0) {
            for dx in stride(from: 1.5, through: tabW - 1.5, by: 3.0) {
                let screenPt = NSPoint(x: panel.frame.minX + dx, y: panel.frame.minY + dy)
                let hit = NSWindow.windowNumber(at: screenPt, belowWindowWithWindowNumber: sentinel.windowNumber)
                XCTAssertEqual(hit, panel.windowNumber, "Docked tab missed at (\(dx), \(dy))")
            }
        }

        // Undock back onto desktop and verify hit shield restores full undocked paper + resize coverage
        manager.undockNote(id: note.id, focus: false)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.35))
        sentinel.order(.above, relativeTo: panel.windowNumber)

        let paper = panel.visiblePaperRectInWindow
        for local in [
            NSPoint(x: paper.minX - 3, y: paper.midY),
            NSPoint(x: paper.midX, y: paper.midY),
            NSPoint(x: paper.maxX + 3, y: paper.midY),
            NSPoint(x: paper.midX, y: paper.maxY + 6)
        ] {
            let screenPt = NSPoint(x: panel.frame.minX + local.x, y: panel.frame.minY + local.y)
            let hit = NSWindow.windowNumber(at: screenPt, belowWindowWithWindowNumber: sentinel.windowNumber)
            XCTAssertEqual(hit, panel.windowNumber, "Undocked panel missed at \(local)")
        }
    }

    func testWindowServerHitTestingMultiMonitorOddHeightAndOuterResizeBandEdges() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)

        let s0 = NSScreen.screens[0].visibleFrame
        let initialRect = NSRect(x: s0.minX + 100, y: s0.minY + 140, width: 330, height: 239)
        let note = store.createNote(
            content: "# Multi-screen\n- [ ] Edge test",
            frame: NoteFrame(initialRect),
            tint: .neutral,
            paperPattern: .lined
        )
        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        let backdrop = NSWindow(
            contentRect: initialRect.insetBy(dx: -120, dy: -120),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        backdrop.level = .normal
        backdrop.isOpaque = true
        backdrop.backgroundColor = .white
        backdrop.orderFrontRegardless()
        defer { backdrop.orderOut(nil) }

        let sentinel = makeSentinelWindow(above: panel)
        defer { sentinel.orderOut(nil) }

        // Test primary display and any secondary display (including negative X/Y coordinate spaces)
        for (screenIndex, screen) in NSScreen.screens.enumerated() {
            let vf = screen.visibleFrame
            let target = NSRect(x: vf.minX + 100, y: vf.minY + 140, width: 330, height: 239)
            backdrop.setFrame(target.insetBy(dx: -120, dy: -120), display: true)
            panel.performProgrammaticFrameChange {
                panel.setFrame(target, display: true)
            }
            backdrop.level = panel.level
            backdrop.order(.below, relativeTo: panel.windowNumber)
            sentinel.level = panel.level
            sentinel.order(.above, relativeTo: panel.windowNumber)
            // Verify constrainFrameRect never clamps a secondary-screen frame off-screen
            XCTAssertEqual(panel.frame.origin.x, target.origin.x, accuracy: 1, "Screen \(screenIndex) X clamped")
            XCTAssertEqual(panel.frame.origin.y, target.origin.y, accuracy: 1, "Screen \(screenIndex) Y clamped")

            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
            sentinel.order(.above, relativeTo: panel.windowNumber)

            let paper = panel.visiblePaperRectInWindow
            let outerEdgeProbes: [(String, NSPoint)] = [
                ("leftOuter_5.5", NSPoint(x: paper.minX - 5.5, y: paper.midY)),
                ("rightOuter_5.5", NSPoint(x: paper.maxX + 5.5, y: paper.midY)),
                ("bottomOuter_5.5", NSPoint(x: paper.midX, y: paper.minY - 5.5)),
                ("topOuter_5.5", NSPoint(x: paper.minX + 40, y: paper.maxY + 5.5)),
                ("pinLeft_19.5", NSPoint(x: paper.midX - 19.5, y: paper.maxY + 10)),
                ("pinRight_19.5", NSPoint(x: paper.midX + 19.5, y: paper.maxY + 10)),
                ("pinHigh_-2", NSPoint(x: paper.midX, y: panel.frame.height - 2)),
            ]
            for (label, local) in outerEdgeProbes {
                let spt = NSPoint(x: panel.frame.minX + local.x, y: panel.frame.minY + local.y)
                let hit = NSWindow.windowNumber(at: spt, belowWindowWithWindowNumber: sentinel.windowNumber)
                XCTAssertEqual(
                    hit,
                    panel.windowNumber,
                    "Screen \(screenIndex) \(label) at \(local) (screen \(spt)) penetrated to \(hit)"
                )
            }

            // Outer transparent sky/shadow margins outside the 7pt shield must still pass through
            let passthroughProbes: [(String, NSPoint)] = [
                ("farLeft", NSPoint(x: 2, y: paper.midY)),
                ("farRight", NSPoint(x: panel.frame.width - 2, y: paper.midY)),
                ("farBottom", NSPoint(x: paper.midX, y: 2)),
                ("farTopLeft", NSPoint(x: 20, y: panel.frame.height - 3)),
                ("farTopRight", NSPoint(x: panel.frame.width - 20, y: panel.frame.height - 3)),
            ]
            for (label, local) in passthroughProbes {
                let spt = NSPoint(x: panel.frame.minX + local.x, y: panel.frame.minY + local.y)
                let hit = NSWindow.windowNumber(at: spt, belowWindowWithWindowNumber: sentinel.windowNumber)
                XCTAssertEqual(
                    hit,
                    backdrop.windowNumber,
                    "Screen \(screenIndex) \(label) should pass through to backdrop, hit \(hit)"
                )
            }
        }

        // Verify Light <-> Dark appearance switching preserves shield backing layer & hit coverage
        let s0Target = NSRect(x: s0.minX + 100, y: s0.minY + 140, width: 330, height: 239)
        backdrop.setFrame(s0Target.insetBy(dx: -120, dy: -120), display: true)
        panel.performProgrammaticFrameChange { panel.setFrame(s0Target, display: true) }
        for appearanceName in [NSAppearance.Name.darkAqua, .aqua] {
            panel.appearance = NSAppearance(named: appearanceName)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
            sentinel.order(.above, relativeTo: panel.windowNumber)
            let mid = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
            XCTAssertEqual(
                NSWindow.windowNumber(at: mid, belowWindowWithWindowNumber: sentinel.windowNumber),
                panel.windowNumber,
                "Appearance \(appearanceName.rawValue) broke hit coverage"
            )
        }
    }

    func testNoDeadZoneBesidePushPinAndScrollbarDragDoesNotMoveWindow() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = NSScreen.screens[0].visibleFrame

        let panelRect = NSRect(x: visible.minX + 120, y: visible.minY + 160, width: 330, height: 239)
        let longText = (1...40).map { "Line \($0): Scrollable content line for scrollbar test" }.joined(separator: "\n")
        let note = store.createNote(content: longText, frame: NoteFrame(panelRect), tint: .warm, paperPattern: .lined)
        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))

        // 1. Previously a 4pt dead zone at |x - midX| in (20, 24] above paper top: must now resize cleanly
        let paper = panel.visiblePaperRectInWindow
        let besidePinLocal = NSPoint(x: paper.midX + 22, y: paper.maxY + 3)
        let besidePinScreen = NSPoint(x: panel.frame.minX + besidePinLocal.x, y: panel.frame.minY + besidePinLocal.y)
        let initialHeight = panel.frame.height
        try performTrackedGesture(
            on: panel,
            localPoint: besidePinLocal,
            startMouse: besidePinScreen,
            steps: [
                (.leftMouseDragged, NSPoint(x: besidePinScreen.x, y: besidePinScreen.y + 30)),
                (.leftMouseUp, NSPoint(x: besidePinScreen.x, y: besidePinScreen.y + 30))
            ]
        )
        XCTAssertEqual(panel.frame.height, initialHeight + 30, accuracy: 1, "Top outer band beside push-pin must resize instead of dead-clicking")

        // 2. Dragging the visible vertical overlay scrollbar must NOT drag the sticky note window
        func findScrollView(in view: NSView) -> NSScrollView? {
            if let sv = view as? NSScrollView { return sv }
            for sub in view.subviews {
                if let found = findScrollView(in: sub) { return found }
            }
            return nil
        }
        let contentView = try XCTUnwrap(panel.contentView)
        let scrollView = try XCTUnwrap(findScrollView(in: contentView))
        scrollView.flashScrollers()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))

        let scroller = try XCTUnwrap(scrollView.verticalScroller)
        let scrollerRect = scroller.convert(scroller.bounds, to: nil)
        let thumbPoint = NSPoint(x: scrollerRect.midX, y: scrollerRect.maxY - 25)
        XCTAssertTrue(contentView.hitTest(thumbPoint) is NSScroller)

        let preOrigin = panel.frame.origin
        let thumbScreen = NSPoint(x: panel.frame.minX + thumbPoint.x, y: panel.frame.minY + thumbPoint.y)
        let downEvent = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: thumbPoint,
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        let upEvent = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseUp,
            location: NSPoint(x: thumbPoint.x, y: thumbPoint.y - 40),
            modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime + 0.01,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 2,
            clickCount: 1,
            pressure: 0
        ))
        // Confirm hitAction routes to passthrough (NSScroller handles tracking rather than window drag)
        var trackingEntered = false
        panel.mouseTrackingDriver = { _ in trackingEntered = true }
        panel.screenMouseLocationProvider = { thumbScreen }
        NSApp.postEvent(upEvent, atStart: false)
        panel.sendEvent(downEvent)
        XCTAssertFalse(trackingEntered, "Clicking visible overlay NSScroller must not hijack drag into window movement")
        XCTAssertEqual(panel.frame.origin.x, preOrigin.x, accuracy: 0.5)
        XCTAssertEqual(panel.frame.origin.y, preOrigin.y, accuracy: 0.5)

        // 3. Live scrolling keeps WindowServer hit coverage solid
        let sentinel = makeSentinelWindow(above: panel)
        defer { sentinel.orderOut(nil) }
        for step in 0..<8 {
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: CGFloat(step * 30)))
            scrollView.reflectScrolledClipView(scrollView.contentView)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.015))
            sentinel.order(.above, relativeTo: panel.windowNumber)
            let mid = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
            XCTAssertEqual(
                NSWindow.windowNumber(at: mid, belowWindowWithWindowNumber: sentinel.windowNumber),
                panel.windowNumber,
                "Live scroll step \(step) penetrated WindowServer hit test"
            )
        }
    }

    func testDockedTabHitTestingAllEdgesAndUndockShieldStability() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = NSScreen.screens[0].visibleFrame

        let panelRect = NSRect(x: visible.minX + 120, y: visible.minY + 180, width: 308, height: 278)
        let note = store.createNote(content: "All-edge dock test", frame: NoteFrame(panelRect), tint: .sky)
        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        let sentinel = makeSentinelWindow(above: panel)
        defer { sentinel.orderOut(nil) }

        for edge in [DockedEdge.left, .right, .top] {
            manager.dockNote(id: note.id, to: edge)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.3))
            sentinel.order(.above, relativeTo: panel.windowNumber)

            let mid = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
            XCTAssertEqual(
                NSWindow.windowNumber(at: mid, belowWindowWithWindowNumber: sentinel.windowNumber),
                panel.windowNumber,
                "Docked (\(edge)) tab center missed"
            )

            // Begin undock: shield must remain locked to full bounds until expansion completes
            manager.undockNote(id: note.id, focus: false)
            XCTAssertNil(panel.pushPinHitShieldRectInWindow, "Pin shield should stay hidden while undock expands")
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.32))
            sentinel.order(.above, relativeTo: panel.windowNumber)

            XCTAssertNotNil(panel.pushPinHitShieldRectInWindow, "Pin shield must restore after undock finishes")
            let postUndockMid = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
            XCTAssertEqual(
                NSWindow.windowNumber(at: postUndockMid, belowWindowWithWindowNumber: sentinel.windowNumber),
                panel.windowNumber,
                "Post-undock (\(edge)) center missed"
            )
        }
    }

    func testExternalSyncReloadAndWindowManagerReconciliation() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)

        var syncCount = 0
        let existing = store.createNote(content: "Original", tint: .neutral)
        manager.openOrFocusNote(id: existing.id, autoFocus: false)
        defer { manager.hideAll() }

        // Self-writes must not falsely trigger reloadFromDiskIfChanged().
        XCTAssertFalse(store.reloadFromDiskIfChanged())

        let originalCallback = store.onExternalSync
        store.onExternalSync = {
            syncCount += 1
            originalCallback?()
        }

        // Simulate DeskNoteMCP updating existing note (unpinning Always-on-Top + changing tint)
        // and creating a brand-new pinned note with frame == nil.
        let mcpNoteID = UUID()
        let updatedExisting = Note(
            id: existing.id,
            content: "Updated by MCP",
            isPinned: true,
            frame: existing.frame,
            tint: .sage,
            paperPattern: .lined,
            isAlwaysOnTop: false,
            createdAt: existing.createdAt,
            updatedAt: Date()
        )
        let mcpNewNote = Note(
            id: mcpNoteID,
            content: "# From MCP\n- [ ] Live synced",
            isPinned: true,
            frame: nil,
            tint: .warm,
            paperPattern: .plain,
            isAlwaysOnTop: true
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode([mcpNewNote, updatedExisting])
        try data.write(to: fileURL, options: .atomic)

        XCTAssertTrue(store.reloadFromDiskIfChanged())
        XCTAssertEqual(syncCount, 1)
        XCTAssertEqual(manager.panel(for: existing.id)?.level, .normal)
        XCTAssertNotNil(manager.panel(for: mcpNoteID), "Newly created MCP note must open live on desktop")

        // Simulate DeskNoteMCP deleting `existing` externally -> panel must close cleanly.
        let remainingData = try encoder.encode([mcpNewNote])
        try remainingData.write(to: fileURL, options: .atomic)

        XCTAssertTrue(store.reloadFromDiskIfChanged())
        XCTAssertNil(manager.panel(for: existing.id), "Externally deleted note panel must close")
        XCTAssertNotNil(manager.panel(for: mcpNoteID))
    }

    func testDeleteNoteCleansUpOrphanedAttachmentsAndPreservesSharedOnes() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let attachmentsDir = tempDir.appendingPathComponent("Attachments", isDirectory: true)
        try FileManager.default.createDirectory(at: attachmentsDir, withIntermediateDirectories: true)

        let orphanURL = attachmentsDir.appendingPathComponent("orphan-123.png")
        let sharedURL = attachmentsDir.appendingPathComponent("shared-456.png")
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: orphanURL)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: sharedURL)

        let store = NoteStore(storageURL: fileURL)
        let note1 = store.createNote(content: "![a](attachment://orphan-123.png)\n![b](attachment://shared-456.png)")
        let note2 = store.createNote(content: "Still using ![b](attachment://shared-456.png)")

        store.deleteNote(id: note1.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanURL.path), "Orphaned attachment should be removed")
        XCTAssertTrue(FileManager.default.fileExists(atPath: sharedURL.path), "Shared attachment must stay until unreferenced")

        store.deleteNote(id: note2.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: sharedURL.path), "Last reference removed -> attachment deleted")
    }

    func testDragInteractionStatePageCurlPassthroughAndSleekDockedBookmarkDimensions() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 875)

        let panelWidth: CGFloat = 280 + PaperCanvasMetrics.sideInset * 2
        let panelHeight: CGFloat = 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        let startOrigin = NSPoint(x: visible.midX - panelWidth / 2, y: visible.midY - panelHeight / 2)
        let note = store.createNote(
            content: "DeskNote 2.0",
            frame: NoteFrame(NSRect(origin: startOrigin, size: NSSize(width: panelWidth, height: panelHeight)))
        )

        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        // 1. Expanded 34pt top header drag sets interactionState.isDragging & clamped dragTiltDegrees, then settles on drop.
        let headerLocal = NSPoint(
            x: PaperCanvasMetrics.sideInset + 40,
            y: panel.visiblePaperRectInWindow.maxY - 30
        )
        var observedDraggingDuringMove = false
        var observedTiltDuringMove: Double = 0
        var currentMouse = NSPoint(x: panel.frame.minX + 60, y: panel.frame.maxY - PaperCanvasMetrics.topInset - 30)
        panel.screenMouseLocationProvider = { currentMouse }
        panel.mouseTrackingDriver = { handler in
            let steps: [(NSEvent.EventType, NSPoint)] = [
                (.leftMouseDragged, NSPoint(x: currentMouse.x + 24, y: currentMouse.y)),
                (.leftMouseDragged, NSPoint(x: currentMouse.x + 56, y: currentMouse.y)),
                (.leftMouseUp, NSPoint(x: currentMouse.x + 56, y: currentMouse.y))
            ]
            for (index, step) in steps.enumerated() {
                currentMouse = step.1
                guard let ev = NSEvent.mouseEvent(
                    with: step.0,
                    location: headerLocal,
                    modifierFlags: [],
                    timestamp: TimeInterval(index + 2),
                    windowNumber: panel.windowNumber,
                    context: nil,
                    eventNumber: index + 2,
                    clickCount: 1,
                    pressure: step.0 == .leftMouseUp ? 0 : 1
                ) else { continue }
                let shouldStop = handler(ev)
                if step.0 == .leftMouseDragged {
                    observedDraggingDuringMove = panel.interactionState.isDragging
                    observedTiltDuringMove = panel.interactionState.dragTiltDegrees
                }
                if shouldStop || step.0 == .leftMouseUp { break }
            }
        }
        panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: headerLocal,
            modifierFlags: [],
            timestamp: 1,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        )))
        XCTAssertTrue(observedDraggingDuringMove)
        XCTAssertGreaterThan(observedTiltDuringMove, 0)
        XCTAssertLessThanOrEqual(abs(observedTiltDuringMove), 1.8)
        XCTAssertFalse(panel.interactionState.isDragging)
        XCTAssertEqual(panel.interactionState.dragTiltDegrees, 0, accuracy: 0.001)

        // 2. Bottom-right 34x34pt page-curl corner routes to passthrough (does NOT hijack into window drag),
        //    while outer 6pt bottom-right corner rim still resizes cleanly.
        let paper = panel.visiblePaperRectInWindow
        let pageCurlLocal = NSPoint(x: paper.maxX - 16, y: paper.minY + 16)
        var curlEnteredDragTracking = false
        panel.mouseTrackingDriver = { _ in curlEnteredDragTracking = true }
        panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: pageCurlLocal,
            modifierFlags: [],
            timestamp: 10,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 10,
            clickCount: 1,
            pressure: 1
        )))
        XCTAssertFalse(curlEnteredDragTracking, "Bottom-right page-curl corner must pass through to SwiftUI")

        // 3. Sleek docked bookmark tab dimensions: 16x96pt for left/right, 96x16pt for top.
        manager.dockNote(id: note.id, to: .right)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.30))
        XCTAssertEqual(panel.frame.width, 16, accuracy: 1)
        XCTAssertEqual(panel.frame.height, 96, accuracy: 1)

        manager.undockNote(id: note.id, focus: false)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.30))
        manager.dockNote(id: note.id, to: .top)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.30))
        XCTAssertEqual(panel.frame.width, 96, accuracy: 1)
        XCTAssertEqual(panel.frame.height, 16, accuracy: 1)
    }

    func testPushPinHoverCursorAndImmediateHeaderHoldPickupState() throws {
        let fileURL = tempDir.appendingPathComponent("notes.json")
        let store = NoteStore(storageURL: fileURL)
        let manager = StickyNoteWindowManager(store: store)
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 875)

        let panelWidth: CGFloat = 280 + PaperCanvasMetrics.sideInset * 2
        let panelHeight: CGFloat = 240 + PaperCanvasMetrics.topInset + PaperCanvasMetrics.bottomInset
        let startRect = NSRect(
            x: visible.midX - panelWidth / 2,
            y: visible.midY - panelHeight / 2,
            width: panelWidth,
            height: panelHeight
        )
        let note = store.createNote(content: "Cursor & hold test", frame: NoteFrame(startRect))
        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }

        let paper = panel.visiblePaperRectInWindow

        // 1. Unified hover cursor: pointingHand across the protruding push-pin, resize cursor on edges, nil in editor/header.
        let pinCrownPt = NSPoint(x: paper.midX, y: paper.maxY + 12)
        let pinFlangePt = NSPoint(x: paper.midX, y: paper.maxY - 6)
        XCTAssertTrue(panel.isPointInPushPin(pinCrownPt))
        XCTAssertTrue(panel.isPointInPushPin(pinFlangePt))
        XCTAssertEqual(panel.hoverCursor(at: pinCrownPt), NSCursor.pointingHand)
        XCTAssertEqual(panel.hoverCursor(at: pinFlangePt), NSCursor.pointingHand)

        let rightEdgePt = NSPoint(x: paper.maxX + 2, y: paper.midY)
        XCTAssertNotNil(panel.hoverCursor(at: rightEdgePt))
        XCTAssertNotEqual(panel.hoverCursor(at: rightEdgePt), NSCursor.pointingHand)

        let editorInteriorPt = NSPoint(x: paper.midX, y: paper.midY)
        XCTAssertNil(panel.hoverCursor(at: editorInteriorPt))

        // 2. Pressing & holding the immediate top header strip immediately sets interactionState.isDragging = true
        //    even before any mouseDragged event, then cleanly resets to false on mouseUp.
        let headerPt = NSPoint(x: paper.minX + 40, y: paper.maxY - 14)
        let headerScreen = NSPoint(x: panel.frame.minX + headerPt.x, y: panel.frame.minY + headerPt.y)
        var wasDraggingWhileHoldingBeforeMove = false
        panel.screenMouseLocationProvider = { headerScreen }
        panel.mouseTrackingDriver = { handler in
            wasDraggingWhileHoldingBeforeMove = panel.interactionState.isDragging
            if let upEvent = NSEvent.mouseEvent(
                with: .leftMouseUp,
                location: headerPt,
                modifierFlags: [],
                timestamp: 2,
                windowNumber: panel.windowNumber,
                context: nil,
                eventNumber: 2,
                clickCount: 1,
                pressure: 0
            ) {
                _ = handler(upEvent)
            }
        }
        panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: headerPt,
            modifierFlags: [],
            timestamp: 1,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        )))
        XCTAssertTrue(wasDraggingWhileHoldingBeforeMove, "Holding the top header must immediately lift the note & pin")
        XCTAssertFalse(panel.interactionState.isDragging, "Releasing mouse must settle interactionState.isDragging back to false")
    }

    // MARK: - Helpers

    private func makeSentinelWindow(above panel: StickyNotePanel) -> NSWindow {
        let sentinel = NSWindow(
            contentRect: NSRect(x: panel.frame.minX - 20, y: panel.frame.minY - 20, width: 1, height: 1),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        sentinel.level = panel.level
        sentinel.isOpaque = false
        sentinel.backgroundColor = .clear
        sentinel.ignoresMouseEvents = true
        sentinel.order(.above, relativeTo: panel.windowNumber)
        return sentinel
    }

    private func performTrackedGesture(
        on panel: StickyNotePanel,
        localPoint: NSPoint,
        startMouse: NSPoint,
        steps: [(NSEvent.EventType, NSPoint)]
    ) throws {
        var currentMouse = startMouse
        panel.screenMouseLocationProvider = { currentMouse }
        panel.mouseTrackingDriver = { handler in
            for (index, step) in steps.enumerated() {
                currentMouse = step.1
                guard let event = NSEvent.mouseEvent(
                    with: step.0,
                    location: localPoint,
                    modifierFlags: [],
                    timestamp: TimeInterval(index + 2),
                    windowNumber: panel.windowNumber,
                    context: nil,
                    eventNumber: index + 2,
                    clickCount: 1,
                    pressure: step.0 == .leftMouseUp ? 0 : 1
                ) else {
                    continue
                }
                if handler(event) || step.0 == .leftMouseUp {
                    break
                }
            }
        }

        let downEvent = try XCTUnwrap(NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: localPoint,
            modifierFlags: [],
            timestamp: 1,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        ))
        panel.sendEvent(downEvent)
    }
}
