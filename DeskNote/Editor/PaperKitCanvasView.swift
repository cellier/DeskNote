import AppKit
import Observation
import SwiftUI

// MARK: - Native Vector Drawing Data Model

enum DrawingToolKind: String, Codable, CaseIterable, Equatable, Sendable {
    case eraser
    case lasso
    case pencil
    case crayon
    case fountainPen

    var displayName: String {
        switch self {
        case .eraser: "Eraser"
        case .lasso: "Select"
        case .pencil: "Pencil"
        case .crayon: "Highlighter"
        case .fountainPen: "Fountain Pen"
        }
    }

    var isInkTool: Bool {
        switch self {
        case .pencil, .crayon, .fountainPen: true
        case .eraser, .lasso: false
        }
    }

    var baseStrokeWidth: Double {
        switch self {
        case .fountainPen: 3.0
        case .pencil: 2.2
        case .crayon: 11.5
        case .eraser, .lasso: 0
        }
    }
}

struct DrawingColorRGBA: Codable, Equatable, Sendable {
    var r: Double
    var g: Double
    var b: Double
    var a: Double

    init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    init(nsColor: NSColor) {
        let srgb = nsColor.usingColorSpace(.sRGB) ?? NSColor.black
        self.r = Double(srgb.redComponent)
        self.g = Double(srgb.greenComponent)
        self.b = Double(srgb.blueComponent)
        self.a = Double(srgb.alphaComponent)
    }

    var nsColor: NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var swiftUIColor: Color {
        Color(.sRGB, red: r, green: g, blue: b, opacity: a)
    }

    static let inkBlack = DrawingColorRGBA(r: 0.08, g: 0.08, b: 0.09, a: 1.0)
    static let inkBlue = DrawingColorRGBA(r: 0.04, g: 0.52, b: 1.0, a: 1.0)
    static let inkGreen = DrawingColorRGBA(r: 0.20, g: 0.78, b: 0.35, a: 1.0)
    static let inkYellow = DrawingColorRGBA(r: 1.0, g: 0.80, b: 0.02, a: 1.0)
    static let inkRed = DrawingColorRGBA(r: 1.0, g: 0.23, b: 0.19, a: 1.0)

    static let presets: [DrawingColorRGBA] = [
        .inkBlack, .inkBlue, .inkGreen, .inkYellow, .inkRed
    ]

    func isApproximatelyEqual(to other: DrawingColorRGBA) -> Bool {
        abs(r - other.r) < 0.03 && abs(g - other.g) < 0.03 && abs(b - other.b) < 0.03
    }
}

struct DrawingPoint: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var widthFactor: Double

    var cgPoint: CGPoint {
        CGPoint(x: x, y: y)
    }
}

struct DrawingStroke: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var tool: DrawingToolKind
    var color: DrawingColorRGBA
    var baseWidth: Double
    var points: [DrawingPoint]

    init(
        id: UUID = UUID(),
        tool: DrawingToolKind,
        color: DrawingColorRGBA,
        baseWidth: Double,
        points: [DrawingPoint]
    ) {
        self.id = id
        self.tool = tool
        self.color = color
        self.baseWidth = baseWidth
        self.points = points
    }

    var boundingRect: CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for p in points {
            if p.x < minX { minX = p.x }
            if p.x > maxX { maxX = p.x }
            if p.y < minY { minY = p.y }
            if p.y > maxY { maxY = p.y }
        }
        let pad = max(4.0, baseWidth * 0.75)
        return CGRect(x: minX - pad, y: minY - pad, width: (maxX - minX) + pad * 2, height: (maxY - minY) + pad * 2)
    }
}

struct DrawingDocument: Codable, Equatable, Sendable {
    var canvasWidth: Double
    var canvasHeight: Double
    var strokes: [DrawingStroke]
}

// MARK: - Drawing Storage & @2x Retina Preview Renderer

@Observable
@MainActor
final class DrawingPreviewRevision {
    static let shared = DrawingPreviewRevision()
    var version: Int = 0

    func bump() {
        version &+= 1
    }
}

enum DrawingStorageManager {
    private static let previewCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 48
        return cache
    }()

    static var drawingsDirectoryURL: URL {
        if let customPath = ProcessInfo.processInfo.environment["DESKNOTE_STORAGE_PATH"], !customPath.isEmpty {
            return URL(fileURLWithPath: customPath)
                .deletingLastPathComponent()
                .appendingPathComponent("Drawings", isDirectory: true)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return appSupport
            .appendingPathComponent("Paperie", isDirectory: true)
            .appendingPathComponent("Drawings", isDirectory: true)
    }

    static func url(for filename: String) -> URL {
        let safeName = (filename as NSString).lastPathComponent
        return drawingsDirectoryURL.appendingPathComponent(safeName, isDirectory: false)
    }

    static func loadDocument(named filename: String) -> DrawingDocument? {
        let fileURL = url(for: filename)
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return try? JSONDecoder().decode(DrawingDocument.self, from: data)
    }

    static func saveDocument(
        _ document: DrawingDocument,
        existingFilename: String?
    ) -> String? {
        if document.strokes.isEmpty {
            deleteDrawing(named: existingFilename)
            return nil
        }

        do {
            let data = try JSONEncoder().encode(document)
            let dir = drawingsDirectoryURL
            if !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            let filename: String
            if let existingFilename, existingFilename.hasSuffix(".drawing.json") {
                filename = existingFilename
            } else {
                if let existingFilename {
                    deleteDrawing(named: existingFilename)
                }
                filename = "\(UUID().uuidString.lowercased()).drawing.json"
            }
            let fileURL = url(for: filename)
            try data.write(to: fileURL, options: .atomic)
            previewCache.removeObject(forKey: fileURL.path as NSString)
            return filename
        } catch {
            return nil
        }
    }

    static func deleteDrawing(named filename: String?) {
        guard let filename else { return }
        let fileURL = url(for: filename)
        previewCache.removeObject(forKey: fileURL.path as NSString)
        try? FileManager.default.removeItem(at: fileURL)
        bumpPreviewRevision()
    }

    static func cachedPreview(named filename: String) -> NSImage? {
        previewCache.object(forKey: url(for: filename).path as NSString)
    }

    static func cachePreview(_ image: NSImage, for filename: String) {
        previewCache.setObject(image, forKey: url(for: filename).path as NSString)
        bumpPreviewRevision()
    }

    private static func bumpPreviewRevision() {
        if Thread.isMainThread {
            MainActor.assumeIsolated {
                DrawingPreviewRevision.shared.bump()
            }
        } else {
            Task { @MainActor in
                DrawingPreviewRevision.shared.bump()
            }
        }
    }

    static func loadAndRenderPreview(named filename: String, targetSize: CGSize) async -> NSImage? {
        let key = url(for: filename).path as NSString
        if let cached = previewCache.object(forKey: key) {
            return cached
        }
        guard let doc = loadDocument(named: filename), !doc.strokes.isEmpty else { return nil }
        guard let image = renderPreviewImage(from: doc, targetSize: targetSize) else { return nil }
        previewCache.setObject(image, forKey: key)
        return image
    }

    static func renderPreviewImage(from document: DrawingDocument, targetSize: CGSize) -> NSImage? {
        guard !document.strokes.isEmpty else { return nil }
        let baseW = max(1, document.canvasWidth > 1 ? document.canvasWidth : Double(targetSize.width))
        let baseH = max(1, document.canvasHeight > 1 ? document.canvasHeight : Double(targetSize.height))

        var maxStrokeX: Double = 0
        var maxStrokeY: Double = 0
        for stroke in document.strokes {
            let r = stroke.boundingRect
            if Double(r.maxX) > maxStrokeX { maxStrokeX = Double(r.maxX) }
            if Double(r.maxY) > maxStrokeY { maxStrokeY = Double(r.maxY) }
        }

        let renderW = ceil(max(baseW, maxStrokeX + 16))
        let renderH = ceil(max(baseH, maxStrokeY + 24))
        let scale: CGFloat = 2.0
        let pixelW = max(2, Int((renderW * scale).rounded()))
        let pixelH = max(2, Int((renderH * scale).rounded()))

        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: pixelW,
            height: pixelH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        ctx.clear(CGRect(x: 0, y: 0, width: pixelW, height: pixelH))
        ctx.scaleBy(x: scale, y: scale)
        // Flip to top-left coordinate space matching DeskNoteDrawingCanvasNSView
        ctx.translateBy(x: 0, y: renderH)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        for stroke in document.strokes {
            drawStroke(stroke, in: ctx, isSelected: false)
        }

        guard let cgImage = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: renderW, height: renderH))
    }

    /// Renders a single stroke into a top-left-origin CGContext with tool-authentic ink/graphite/highlighter physics.
    static func drawStroke(_ stroke: DrawingStroke, in ctx: CGContext, isSelected: Bool) {
        guard !stroke.points.isEmpty else { return }

        ctx.saveGState()
        defer { ctx.restoreGState() }

        let baseColor = stroke.color.nsColor

        if isSelected {
            ctx.saveGState()
            let haloPath = smoothPath(for: stroke.points)
            ctx.addPath(haloPath)
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.28).cgColor)
            ctx.setLineWidth(CGFloat(stroke.baseWidth) + 6.0)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.strokePath()
            ctx.restoreGState()
        }

        if stroke.points.count == 1 {
            let pt = stroke.points[0]
            let diameter = max(1.5, CGFloat(stroke.baseWidth * pt.widthFactor))
            let dotRect = CGRect(x: pt.x - diameter / 2, y: pt.y - diameter / 2, width: diameter, height: diameter)
            let alpha: CGFloat = stroke.tool == .crayon ? 0.42 : (stroke.tool == .pencil ? 0.78 : 1.0)
            ctx.setFillColor(baseColor.withAlphaComponent(alpha).cgColor)
            ctx.fillEllipse(in: dotRect)
            return
        }

        switch stroke.tool {
        case .fountainPen:
            ctx.setStrokeColor(baseColor.cgColor)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            let pts = stroke.points
            var prevMid = pts[0].cgPoint
            for i in 1..<pts.count {
                let current = pts[i].cgPoint
                let prev = pts[i - 1].cgPoint
                let mid = i == pts.count - 1
                    ? current
                    : CGPoint(x: (prev.x + current.x) * 0.5, y: (prev.y + current.y) * 0.5)
                let avgFactor = (pts[i - 1].widthFactor + pts[i].widthFactor) * 0.5
                let width = max(1.1, CGFloat(stroke.baseWidth * avgFactor))

                ctx.beginPath()
                ctx.move(to: prevMid)
                ctx.addQuadCurve(to: mid, control: prev)
                ctx.setLineWidth(width)
                ctx.strokePath()
                prevMid = mid
            }

        case .pencil:
            let path = smoothPath(for: stroke.points)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            ctx.addPath(path)
            ctx.setStrokeColor(baseColor.withAlphaComponent(0.72).cgColor)
            ctx.setLineWidth(CGFloat(stroke.baseWidth))
            ctx.strokePath()

            ctx.saveGState()
            ctx.translateBy(x: 0.45, y: 0.35)
            ctx.addPath(path)
            ctx.setStrokeColor(baseColor.withAlphaComponent(0.32).cgColor)
            ctx.setLineWidth(max(1.0, CGFloat(stroke.baseWidth) * 0.65))
            ctx.setLineDash(phase: 0.5, lengths: [1.8, 1.1])
            ctx.strokePath()
            ctx.restoreGState()

        case .crayon:
            let path = smoothPath(for: stroke.points)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)

            ctx.addPath(path)
            ctx.setStrokeColor(baseColor.withAlphaComponent(0.38).cgColor)
            ctx.setLineWidth(CGFloat(stroke.baseWidth))
            ctx.strokePath()

            ctx.addPath(path)
            ctx.setStrokeColor(baseColor.withAlphaComponent(0.16).cgColor)
            ctx.setLineWidth(CGFloat(stroke.baseWidth) * 0.72)
            ctx.strokePath()

        case .eraser, .lasso:
            break
        }
    }

    static func smoothPath(for points: [DrawingPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first.cgPoint)
        if points.count == 2 {
            path.addLine(to: points[1].cgPoint)
            return path
        }
        for i in 1..<points.count {
            let prev = points[i - 1].cgPoint
            let curr = points[i].cgPoint
            let mid = CGPoint(x: (prev.x + curr.x) * 0.5, y: (prev.y + curr.y) * 0.5)
            path.addQuadCurve(to: mid, control: prev)
        }
        if let last = points.last {
            path.addLine(to: last.cgPoint)
        }
        return path
    }
}

// MARK: - Drawing Session Observable State

@Observable
@MainActor
final class SketchToolState {
    var selectedTool: DrawingToolKind = .fountainPen
    var selectedColor: DrawingColorRGBA = .inkBlack
    var canUndo: Bool = false
    var canRedo: Bool = false
    var hasSelection: Bool = false
    var undoTrigger: Int = 0
    var redoTrigger: Int = 0
    var deleteSelectionTrigger: Int = 0
}

// MARK: - Live Drawing Canvas + Apple PencilKit-Style Skeuomorphic Toolbar

struct PaperKitDrawingCanvasView: View {
    let noteID: UUID
    let drawingFilename: String?
    let clearToken: Int
    var scrollOffset: CGFloat = 0
    let onDrawingFilenameChanged: (String?) -> Void

    @State private var toolState = SketchToolState()

    var body: some View {
        ZStack(alignment: .bottom) {
            DeskNoteDrawingCanvasRepresentable(
                noteID: noteID,
                drawingFilename: drawingFilename,
                clearToken: clearToken,
                scrollOffset: scrollOffset,
                toolState: toolState,
                onDrawingFilenameChanged: onDrawingFilenameChanged
            )

            SketchToolbarView(toolState: toolState)
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
        }
    }
}

// MARK: - NSViewRepresentable Bridge

private struct DeskNoteDrawingCanvasRepresentable: NSViewRepresentable {
    let noteID: UUID
    let drawingFilename: String?
    let clearToken: Int
    let scrollOffset: CGFloat
    let toolState: SketchToolState
    let onDrawingFilenameChanged: (String?) -> Void

    func makeNSView(context: Context) -> DeskNoteDrawingCanvasNSView {
        let view = DeskNoteDrawingCanvasNSView(
            initialFilename: drawingFilename,
            onFilenameChanged: onDrawingFilenameChanged
        )
        view.onStateChanged = { [weak toolState] canUndo, canRedo, hasSelection in
            toolState?.canUndo = canUndo
            toolState?.canRedo = canRedo
            toolState?.hasSelection = hasSelection
        }
        view.scrollOffset = scrollOffset
        view.selectedTool = toolState.selectedTool
        view.selectedColor = toolState.selectedColor
        return view
    }

    func updateNSView(_ view: DeskNoteDrawingCanvasNSView, context: Context) {
        view.onFilenameChanged = onDrawingFilenameChanged
        view.scrollOffset = scrollOffset
        view.selectedTool = toolState.selectedTool
        view.selectedColor = toolState.selectedColor
        view.handleClearToken(clearToken)
        view.handleUndoTrigger(toolState.undoTrigger)
        view.handleRedoTrigger(toolState.redoTrigger)
        view.handleDeleteSelectionTrigger(toolState.deleteSelectionTrigger)
    }

    static func dismantleNSView(_ nsView: DeskNoteDrawingCanvasNSView, coordinator: ()) {
        nsView.flushPendingSaveIfNeeded()
    }
}

// MARK: - Native 120Hz Interactive Drawing NSView

final class DeskNoteDrawingCanvasNSView: NSView {
    var selectedTool: DrawingToolKind = .fountainPen {
        didSet {
            if selectedTool != .lasso && !selectedStrokeIDs.isEmpty {
                selectedStrokeIDs.removeAll()
                notifyState()
                needsDisplay = true
            }
            window?.invalidateCursorRects(for: self)
        }
    }

    var scrollOffset: CGFloat = 0 {
        didSet {
            if abs(oldValue - scrollOffset) > 0.25 {
                needsDisplay = true
            }
        }
    }

    var selectedColor: DrawingColorRGBA = .inkBlack
    var onFilenameChanged: (String?) -> Void
    var onStateChanged: ((_ canUndo: Bool, _ canRedo: Bool, _ hasSelection: Bool) -> Void)?

    private var currentFilename: String?
    private var strokes: [DrawingStroke] = []
    private var activeStroke: DrawingStroke?
    private var selectedStrokeIDs: Set<UUID> = []
    private var lassoPoints: [CGPoint] = []
    private var eraserCursorPoint: CGPoint?

    private var undoStack: [[DrawingStroke]] = []
    private var redoStack: [[DrawingStroke]] = []
    private let maxUndoSteps = 60

    private var lastPointTimestamp: TimeInterval = 0
    private var lastWidthFactor: Double = 1.0
    private var didEraseDuringDrag = false
    private var preEraseSnapshot: [DrawingStroke]?

    private var lastClearToken = 0
    private var lastUndoTrigger = 0
    private var lastRedoTrigger = 0
    private var lastDeleteTrigger = 0
    private var hasUnsavedChanges = false

    private var isMovingSelection = false
    private var moveSelectionLastDocPoint: CGPoint = .zero
    private var preMoveSnapshot: [DrawingStroke]?
    private var didMoveSelection = false
    private var trackingArea: NSTrackingArea?
    private var keyDownMonitor: Any?

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(initialFilename: String?, onFilenameChanged: @escaping (String?) -> Void) {
        self.currentFilename = initialFilename
        self.onFilenameChanged = onFilenameChanged
        super.init(frame: NSRect(x: 0, y: 0, width: 280, height: 220))
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor

        if let filename = initialFilename,
           let doc = DrawingStorageManager.loadDocument(named: filename) {
            self.strokes = doc.strokes
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let monitor = keyDownMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    func flushPendingSaveIfNeeded() {
        if let finished = activeStroke {
            strokes.append(finished)
            activeStroke = nil
            hasUnsavedChanges = true
        }
        if hasUnsavedChanges {
            saveImmediately()
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil {
            removeKeyDownMonitor()
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window {
            installKeyDownMonitor()
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window else { return }
                window.makeFirstResponder(self)
                self.notifyState()
            }
        } else {
            removeKeyDownMonitor()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let docPt = CGPoint(x: pt.x, y: pt.y + scrollOffset)
        if selectedTool == .lasso && isPointInsideSelection(docPt) {
            NSCursor.openHand.set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    private func installKeyDownMonitor() {
        removeKeyDownMonitor()
        keyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, window.isKeyWindow else {
                return event
            }
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

            if event.keyCode == 51 || event.keyCode == 117 {
                self.deleteSelectedOrLastStroke()
                return nil
            }

            if event.keyCode == 53 && !self.selectedStrokeIDs.isEmpty {
                self.selectedStrokeIDs.removeAll()
                self.notifyState()
                self.needsDisplay = true
                return nil
            }

            if flags == .command && chars == "z" {
                self.performUndo()
                return nil
            }
            if flags == [.command, .shift] && chars == "z" {
                self.performRedo()
                return nil
            }

            return event
        }
    }

    private func removeKeyDownMonitor() {
        if let monitor = keyDownMonitor {
            NSEvent.removeMonitor(monitor)
            keyDownMonitor = nil
        }
    }

    // MARK: - Trigger Handlers from SwiftUI Toolbar

    func handleClearToken(_ token: Int) {
        guard token != lastClearToken else { return }
        lastClearToken = token
        guard !strokes.isEmpty || currentFilename != nil else { return }
        pushUndoSnapshot(strokes)
        strokes.removeAll()
        selectedStrokeIDs.removeAll()
        activeStroke = nil
        lassoPoints.removeAll()
        saveImmediately()
        notifyState()
        needsDisplay = true
    }

    func handleUndoTrigger(_ trigger: Int) {
        guard trigger != lastUndoTrigger else { return }
        lastUndoTrigger = trigger
        performUndo()
    }

    func handleRedoTrigger(_ trigger: Int) {
        guard trigger != lastRedoTrigger else { return }
        lastRedoTrigger = trigger
        performRedo()
    }

    func handleDeleteSelectionTrigger(_ trigger: Int) {
        guard trigger != lastDeleteTrigger else { return }
        lastDeleteTrigger = trigger
        deleteSelectedOrLastStroke()
    }

    // MARK: - Undo / Redo & Edit Menu Actions

    @objc func undo(_ sender: Any?) {
        performUndo()
    }

    @objc func redo(_ sender: Any?) {
        performRedo()
    }

    func performUndo() {
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(strokes)
        strokes = previous
        selectedStrokeIDs = selectedStrokeIDs.filter { id in strokes.contains(where: { $0.id == id }) }
        saveImmediately()
        notifyState()
        needsDisplay = true
    }

    func performRedo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(strokes)
        strokes = next
        selectedStrokeIDs = selectedStrokeIDs.filter { id in strokes.contains(where: { $0.id == id }) }
        saveImmediately()
        notifyState()
        needsDisplay = true
    }

    func deleteSelectedOrLastStroke() {
        guard !strokes.isEmpty else { return }
        pushUndoSnapshot(strokes)
        if !selectedStrokeIDs.isEmpty {
            strokes.removeAll { selectedStrokeIDs.contains($0.id) }
            selectedStrokeIDs.removeAll()
        } else {
            strokes.removeLast()
        }
        saveImmediately()
        notifyState()
        needsDisplay = true
    }

    private func pushUndoSnapshot(_ snapshot: [DrawingStroke]) {
        undoStack.append(snapshot)
        if undoStack.count > maxUndoSteps {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    private func notifyState() {
        onStateChanged?(!undoStack.isEmpty, !redoStack.isEmpty, !selectedStrokeIDs.isEmpty)
    }

    // MARK: - Keyboard Handling (Delete / Backspace / ⌘Z / ⇧⌘Z / Escape)

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if flags == .command && chars == "z" {
            performUndo()
            return true
        }
        if flags == [.command, .shift] && chars == "z" {
            performRedo()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 51 || event.keyCode == 117 {
            deleteSelectedOrLastStroke()
            return
        }

        if event.keyCode == 53 {
            if !selectedStrokeIDs.isEmpty {
                selectedStrokeIDs.removeAll()
                notifyState()
                needsDisplay = true
            }
            return
        }

        if flags == .command && chars == "z" {
            performUndo()
            return
        }
        if flags == [.command, .shift] && chars == "z" {
            performRedo()
            return
        }

        super.keyDown(with: event)
    }

    // MARK: - Mouse / Trackpad Drawing, Erasing & Lasso Selection

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let pt = convert(event.locationInWindow, from: nil)
        let docPt = CGPoint(x: pt.x, y: pt.y + scrollOffset)

        switch selectedTool {
        case .fountainPen, .pencil, .crayon:
            selectedStrokeIDs.removeAll()
            lastPointTimestamp = event.timestamp
            lastWidthFactor = 1.0
            let startPoint = DrawingPoint(x: docPt.x, y: docPt.y, widthFactor: 1.0)
            activeStroke = DrawingStroke(
                tool: selectedTool,
                color: selectedColor,
                baseWidth: selectedTool.baseStrokeWidth,
                points: [startPoint]
            )
            needsDisplay = true

        case .eraser:
            preEraseSnapshot = strokes
            didEraseDuringDrag = false
            eraserCursorPoint = pt
            eraseStrokes(near: docPt)
            needsDisplay = true

        case .lasso:
            if isPointInsideSelection(docPt) {
                isMovingSelection = true
                preMoveSnapshot = strokes
                moveSelectionLastDocPoint = docPt
                didMoveSelection = false
                NSCursor.closedHand.set()
            } else {
                isMovingSelection = false
                lassoPoints = [docPt]
                needsDisplay = true
            }
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let docPt = CGPoint(x: pt.x, y: pt.y + scrollOffset)

        switch selectedTool {
        case .fountainPen, .pencil, .crayon:
            guard var stroke = activeStroke else { return }
            if let last = stroke.points.last {
                let dist = hypot(docPt.x - last.x, docPt.y - last.y)
                guard dist >= 1.2 else { return }

                let dt = max(0.004, event.timestamp - lastPointTimestamp)
                let velocity = dist / dt
                let rawFactor: Double = selectedTool == .fountainPen
                    ? max(0.52, min(1.38, 1.28 - (velocity / 1150.0) * 0.72))
                    : 1.0
                let smoothedFactor = lastWidthFactor * 0.65 + rawFactor * 0.35
                lastWidthFactor = smoothedFactor
                lastPointTimestamp = event.timestamp

                stroke.points.append(DrawingPoint(x: docPt.x, y: docPt.y, widthFactor: smoothedFactor))
                activeStroke = stroke
                needsDisplay = true
            }

        case .eraser:
            eraserCursorPoint = pt
            eraseStrokes(near: docPt)
            needsDisplay = true

        case .lasso:
            if isMovingSelection {
                let dx = docPt.x - moveSelectionLastDocPoint.x
                let dy = docPt.y - moveSelectionLastDocPoint.y
                if abs(dx) > 0.1 || abs(dy) > 0.1 {
                    translateSelectedStrokes(dx: dx, dy: dy)
                    moveSelectionLastDocPoint = docPt
                    didMoveSelection = true
                    needsDisplay = true
                }
            } else if let last = lassoPoints.last, hypot(docPt.x - last.x, docPt.y - last.y) >= 2.0 {
                lassoPoints.append(docPt)
                needsDisplay = true
            }
        }
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        let docPt = CGPoint(x: pt.x, y: pt.y + scrollOffset)

        switch selectedTool {
        case .fountainPen, .pencil, .crayon:
            if let finished = activeStroke {
                pushUndoSnapshot(strokes)
                strokes.append(finished)
                activeStroke = nil
                saveImmediately()
                notifyState()
                needsDisplay = true
            }

        case .eraser:
            eraserCursorPoint = nil
            if didEraseDuringDrag, let snapshot = preEraseSnapshot {
                pushUndoSnapshot(snapshot)
                saveImmediately()
                notifyState()
            }
            preEraseSnapshot = nil
            didEraseDuringDrag = false
            needsDisplay = true

        case .lasso:
            if isMovingSelection {
                isMovingSelection = false
                if didMoveSelection, let snapshot = preMoveSnapshot {
                    pushUndoSnapshot(snapshot)
                    saveImmediately()
                    notifyState()
                }
                preMoveSnapshot = nil
                didMoveSelection = false
                if isPointInsideSelection(docPt) {
                    NSCursor.openHand.set()
                } else {
                    NSCursor.crosshair.set()
                }
                needsDisplay = true
            } else {
                finishLassoSelection(endPoint: docPt, additive: event.modifierFlags.contains(.shift))
                lassoPoints.removeAll()
                window?.makeFirstResponder(self)
                notifyState()
                needsDisplay = true
            }
        }
    }

    // MARK: - Rendering

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        ctx.saveGState()
        ctx.translateBy(x: 0, y: -scrollOffset)

        for stroke in strokes {
            DrawingStorageManager.drawStroke(
                stroke,
                in: ctx,
                isSelected: selectedStrokeIDs.contains(stroke.id)
            )
        }

        if let activeStroke {
            DrawingStorageManager.drawStroke(activeStroke, in: ctx, isSelected: false)
        }

        if !selectedStrokeIDs.isEmpty {
            if let unionRect = selectionBoundingRect() {
                let box = unionRect.insetBy(dx: -4, dy: -4)
                ctx.saveGState()
                let path = CGPath(roundedRect: box, cornerWidth: 6, cornerHeight: 6, transform: nil)
                ctx.addPath(path)
                ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.75).cgColor)
                ctx.setLineWidth(1.25)
                ctx.setLineDash(phase: 0, lengths: [4, 3])
                ctx.strokePath()
                ctx.restoreGState()
            }
        }

        if lassoPoints.count > 1 {
            ctx.saveGState()
            let path = CGMutablePath()
            path.move(to: lassoPoints[0])
            for pt in lassoPoints.dropFirst() {
                path.addLine(to: pt)
            }
            ctx.addPath(path)
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor)
            ctx.setLineWidth(1.4)
            ctx.setLineDash(phase: 0, lengths: [5, 3])
            ctx.strokePath()
            ctx.restoreGState()
        }

        ctx.restoreGState()

        if let eraserPt = eraserCursorPoint {
            let r: CGFloat = 11.0
            let circle = CGRect(x: eraserPt.x - r, y: eraserPt.y - r, width: r * 2, height: r * 2)
            ctx.saveGState()
            ctx.setFillColor(NSColor.white.withAlphaComponent(0.35).cgColor)
            ctx.fillEllipse(in: circle)
            ctx.setStrokeColor(NSColor.secondaryLabelColor.withAlphaComponent(0.65).cgColor)
            ctx.setLineWidth(1.1)
            ctx.strokeEllipse(in: circle)
            ctx.restoreGState()
        }
    }

    // MARK: - Selection Helpers & Hit-Testing (Eraser & Lasso)

    private func selectionBoundingRect() -> CGRect? {
        guard !selectedStrokeIDs.isEmpty else { return nil }
        return strokes
            .filter { selectedStrokeIDs.contains($0.id) }
            .map(\.boundingRect)
            .reduce(nil as CGRect?) { acc, rect in
                acc.map { $0.union(rect) } ?? rect
            }
    }

    private func isPointInsideSelection(_ docPoint: CGPoint) -> Bool {
        guard let box = selectionBoundingRect() else { return false }
        if box.insetBy(dx: -8, dy: -8).contains(docPoint) {
            return true
        }
        return strokes.contains { stroke in
            selectedStrokeIDs.contains(stroke.id) && strokeHitsPoint(stroke, point: docPoint, radius: 10.0)
        }
    }

    func translateSelectedStrokes(dx: CGFloat, dy: CGFloat) {
        guard !selectedStrokeIDs.isEmpty else { return }
        for idx in strokes.indices where selectedStrokeIDs.contains(strokes[idx].id) {
            for pIdx in strokes[idx].points.indices {
                strokes[idx].points[pIdx].x += Double(dx)
                strokes[idx].points[pIdx].y += Double(dy)
            }
        }
    }

    func setStrokesForTesting(_ newStrokes: [DrawingStroke], selectedIDs: Set<UUID> = []) {
        strokes = newStrokes
        selectedStrokeIDs = selectedIDs
        needsDisplay = true
    }

    var currentStrokesForTesting: [DrawingStroke] {
        strokes
    }

    private func eraseStrokes(near point: CGPoint) {
        let eraserRadius: CGFloat = 12.0
        let beforeCount = strokes.count
        strokes.removeAll { stroke in
            strokeHitsPoint(stroke, point: point, radius: eraserRadius)
        }
        if strokes.count != beforeCount {
            didEraseDuringDrag = true
            selectedStrokeIDs = selectedStrokeIDs.filter { id in strokes.contains(where: { $0.id == id }) }
        }
    }

    private func finishLassoSelection(endPoint: CGPoint, additive: Bool) {
        let totalDragLength: CGFloat = {
            guard lassoPoints.count > 1 else { return 0 }
            var total: CGFloat = 0
            for i in 1..<lassoPoints.count {
                total += hypot(lassoPoints[i].x - lassoPoints[i - 1].x, lassoPoints[i].y - lassoPoints[i - 1].y)
            }
            return total
        }()

        if totalDragLength < 8.0 {
            if let hit = strokes.reversed().first(where: { strokeHitsPoint($0, point: endPoint, radius: 10.0) }) {
                if additive {
                    if selectedStrokeIDs.contains(hit.id) {
                        selectedStrokeIDs.remove(hit.id)
                    } else {
                        selectedStrokeIDs.insert(hit.id)
                    }
                } else {
                    selectedStrokeIDs = [hit.id]
                }
            } else if !additive {
                selectedStrokeIDs.removeAll()
            }
            return
        }

        var hits = Set<UUID>()
        for stroke in strokes {
            let inside = stroke.points.contains { pt in
                pointInPolygon(pt.cgPoint, polygon: lassoPoints)
            }
            if inside {
                hits.insert(stroke.id)
            }
        }
        if additive {
            selectedStrokeIDs.formUnion(hits)
        } else {
            selectedStrokeIDs = hits
        }
    }

    private func strokeHitsPoint(_ stroke: DrawingStroke, point: CGPoint, radius: CGFloat) -> Bool {
        let hitRadius = radius + CGFloat(stroke.baseWidth) * 0.5
        guard stroke.boundingRect.insetBy(dx: -hitRadius, dy: -hitRadius).contains(point) else {
            return false
        }
        if stroke.points.count == 1 {
            let p = stroke.points[0].cgPoint
            return hypot(point.x - p.x, point.y - p.y) <= hitRadius
        }
        for i in 1..<stroke.points.count {
            let a = stroke.points[i - 1].cgPoint
            let b = stroke.points[i].cgPoint
            if distanceFromPoint(point, toSegment: a, b) <= hitRadius {
                return true
            }
        }
        return false
    }

    private func distanceFromPoint(_ p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lenSq = dx * dx + dy * dy
        if lenSq < 0.0001 {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lenSq))
        let projX = a.x + t * dx
        let projY = a.y + t * dy
        return hypot(p.x - projX, p.y - projY)
    }

    private func pointInPolygon(_ p: CGPoint, polygon: [CGPoint]) -> Bool {
        guard polygon.count >= 3 else { return false }
        var inside = false
        var j = polygon.count - 1
        for i in 0..<polygon.count {
            let pi = polygon[i]
            let pj = polygon[j]
            if ((pi.y > p.y) != (pj.y > p.y)) &&
                (p.x < (pj.x - pi.x) * (p.y - pi.y) / ((pj.y - pi.y) + 0.00001) + pi.x) {
                inside.toggle()
            }
            j = i
        }
        return inside
    }

    // MARK: - Persistence (Synchronous Save + Immediate @2x Preview Cache)

    private func saveImmediately() {
        hasUnsavedChanges = false
        let canvasW = Double(max(bounds.width, 200))
        let canvasH = Double(max(bounds.height, 160))
        let doc = DrawingDocument(canvasWidth: canvasW, canvasHeight: canvasH, strokes: strokes)
        let savedName = DrawingStorageManager.saveDocument(doc, existingFilename: currentFilename)

        if let savedName,
           let preview = DrawingStorageManager.renderPreviewImage(
               from: doc,
               targetSize: CGSize(width: canvasW, height: canvasH)
           ) {
            DrawingStorageManager.cachePreview(preview, for: savedName)
        }

        currentFilename = savedName
        onFilenameChanged(savedName)
    }
}

// MARK: - Apple PencilKit-Style Skeuomorphic Floating Toolbar

private struct SketchToolbarView: View {
    @Bindable var toolState: SketchToolState
    @Environment(\.colorScheme) private var colorScheme

    private var activeTintColor: Color {
        toolState.selectedColor.swiftUIColor
    }

    var body: some View {
        let dark = (colorScheme == .dark)

        HStack(spacing: 8) {
            HStack(spacing: 4) {
                toolbarCircleButton(
                    symbol: "arrow.uturn.backward",
                    enabled: toolState.canUndo,
                    help: "Undo (⌘Z)"
                ) {
                    toolState.undoTrigger += 1
                }

                toolbarCircleButton(
                    symbol: "arrow.uturn.forward",
                    enabled: toolState.canRedo,
                    help: "Redo (⇧⌘Z)"
                ) {
                    toolState.redoTrigger += 1
                }
            }

            HStack(alignment: .bottom, spacing: 6) {
                ForEach(DrawingToolKind.allCases, id: \.self) { tool in
                    let isSelected = (toolState.selectedTool == tool)
                    Button {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                            toolState.selectedTool = tool
                        }
                    } label: {
                        SkeuomorphicToolArtwork(
                            tool: tool,
                            inkColor: activeTintColor,
                            isSelected: isSelected
                        )
                        .frame(width: 24, height: 50, alignment: .bottom)
                        .offset(y: isSelected ? -7 : 3)
                        .shadow(
                            color: Color.black.opacity(isSelected ? (dark ? 0.45 : 0.20) : (dark ? 0.20 : 0.08)),
                            radius: isSelected ? 4.5 : 1.5,
                            x: 0,
                            y: isSelected ? 3.0 : 1.0
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(tool.displayName)
                }
            }
            .frame(height: 52, alignment: .bottom)
            .clipped()

            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    colorSwatchButton(DrawingColorRGBA.inkBlack)
                    colorSwatchButton(DrawingColorRGBA.inkBlue)
                    colorSwatchButton(DrawingColorRGBA.inkGreen)
                }
                HStack(spacing: 4) {
                    colorSwatchButton(DrawingColorRGBA.inkYellow)
                    colorSwatchButton(DrawingColorRGBA.inkRed)
                    rainbowColorWheelButton
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 52)
        .background(
            Capsule()
                .fill(
                    dark
                        ? Color(red: 0.16, green: 0.16, blue: 0.18).opacity(0.92)
                        : Color.white.opacity(0.94)
                )
        )
        .overlay(
            Capsule()
                .strokeBorder(
                    dark ? Color.white.opacity(0.14) : Color.black.opacity(0.08),
                    lineWidth: 0.6
                )
        )
        .clipShape(Capsule())
        .shadow(
            color: Color.black.opacity(dark ? 0.48 : 0.16),
            radius: 10,
            x: 0,
            y: 4
        )
    }

    private func toolbarCircleButton(
        symbol: String,
        enabled: Bool,
        help: String,
        action: @escaping () -> Void
    ) -> some View {
        let dark = (colorScheme == .dark)
        return Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(
                    enabled
                        ? (dark ? Color.white.opacity(0.88) : Color.black.opacity(0.78))
                        : Color.secondary.opacity(0.35)
                )
                .frame(width: 24, height: 24)
                .background(
                    Circle()
                        .fill(dark ? Color.white.opacity(0.08) : Color.black.opacity(0.055))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
    }

    private func colorSwatchButton(_ swatch: DrawingColorRGBA) -> some View {
        let isSelected = toolState.selectedColor.isApproximatelyEqual(to: swatch)
        return Button {
            withAnimation(.spring(response: 0.22, dampingFraction: 0.78)) {
                toolState.selectedColor = swatch
                if !toolState.selectedTool.isInkTool {
                    toolState.selectedTool = .fountainPen
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(swatch.swiftUIColor)
                    .frame(width: 15, height: 15)

                if isSelected {
                    Circle()
                        .strokeBorder(Color.white.opacity(0.95), lineWidth: 1.8)
                        .frame(width: 11.5, height: 11.5)
                }
            }
            .frame(width: 16, height: 16)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private var rainbowColorWheelButton: some View {
        let isCustomSelected = !DrawingColorRGBA.presets.contains { $0.isApproximatelyEqual(to: toolState.selectedColor) }
        return ColorPicker(
            "",
            selection: Binding(
                get: { toolState.selectedColor.swiftUIColor },
                set: { newColor in
                    toolState.selectedColor = DrawingColorRGBA(nsColor: NSColor(newColor))
                    if !toolState.selectedTool.isInkTool {
                        toolState.selectedTool = .fountainPen
                    }
                }
            ),
            supportsOpacity: false
        )
        .labelsHidden()
        .opacity(0.02)
        .frame(width: 16, height: 16)
        .background(
            ZStack {
                Circle()
                    .fill(
                        AngularGradient(
                            colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                            center: .center
                        )
                    )
                    .frame(width: 15, height: 15)

                if isCustomSelected {
                    Circle()
                        .strokeBorder(Color.white, lineWidth: 1.8)
                        .frame(width: 11.5, height: 11.5)
                }
            }
        )
        .clipShape(Circle())
        .help("Custom color")
    }
}

// MARK: - Illustrated Skeuomorphic Vertical Tools (Matching Apple PencilKit Aesthetic)

private struct SkeuomorphicToolArtwork: View {
    let tool: DrawingToolKind
    let inkColor: Color
    let isSelected: Bool

    private var barrelGradient: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: Color(red: 0.88, green: 0.88, blue: 0.90), location: 0.0),
                .init(color: Color.white, location: 0.34),
                .init(color: Color(red: 0.95, green: 0.95, blue: 0.96), location: 0.68),
                .init(color: Color(red: 0.82, green: 0.82, blue: 0.85), location: 1.0)
            ],
            startPoint: .leading,
            endPoint: .trailing
        )
    }

    var body: some View {
        switch tool {
        case .eraser:
            eraserArtwork
        case .lasso:
            lassoArtwork
        case .pencil:
            pencilArtwork
        case .crayon:
            crayonArtwork
        case .fountainPen:
            fountainPenArtwork
        }
    }

    private var eraserArtwork: some View {
        VStack(spacing: 0) {
            UnevenRoundedRectangle(
                topLeadingRadius: 4.5,
                bottomLeadingRadius: 0,
                bottomTrailingRadius: 0,
                topTrailingRadius: 4.5
            )
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: Color(red: 0.92, green: 0.56, blue: 0.56), location: 0.0),
                        .init(color: Color(red: 0.98, green: 0.70, blue: 0.70), location: 0.35),
                        .init(color: Color(red: 0.89, green: 0.52, blue: 0.52), location: 1.0)
                    ],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(width: 14, height: 11)

            Rectangle()
                .fill(Color.black.opacity(0.10))
                .frame(width: 14, height: 0.8)

            ZStack(alignment: .top) {
                Rectangle()
                    .fill(barrelGradient)
                    .frame(width: 14, height: 31)

                Image(systemName: "xmark")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(Color(red: 0.86, green: 0.34, blue: 0.34))
                    .padding(.top, 5)
            }
        }
        .overlay(
            UnevenRoundedRectangle(topLeadingRadius: 4.5, bottomLeadingRadius: 0, bottomTrailingRadius: 0, topTrailingRadius: 4.5)
                .strokeBorder(Color.black.opacity(0.10), lineWidth: 0.5)
        )
    }

    private var lassoArtwork: some View {
        VStack(spacing: 0) {
            ZStack {
                ToolConeShape()
                    .fill(barrelGradient)

                Canvas { context, size in
                    let stripe = Color.gray.opacity(0.42)
                    var path = Path()
                    var y: CGFloat = -size.width
                    while y < size.height + size.width {
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y - size.width * 0.72))
                        y += 4.2
                    }
                    context.stroke(path, with: .color(stripe), lineWidth: 1.5)
                }
                .clipShape(ToolConeShape())

                ToolConeShape()
                    .stroke(Color.black.opacity(0.12), lineWidth: 0.5)
            }
            .frame(width: 14, height: 17)

            Rectangle()
                .fill(barrelGradient)
                .frame(width: 14, height: 25)
                .overlay(
                    Rectangle()
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.4)
                )
        }
    }

    private var pencilArtwork: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                ToolConeShape()
                    .fill(barrelGradient)

                ToolConeShape()
                    .fill(inkColor)
                    .frame(width: 5.5, height: 6.5)

                ToolConeShape()
                    .stroke(Color.black.opacity(0.12), lineWidth: 0.45)
            }
            .frame(width: 14, height: 17)

            Rectangle()
                .fill(inkColor)
                .frame(width: 14, height: 2.2)

            Rectangle()
                .fill(barrelGradient)
                .frame(width: 14, height: 23)
                .overlay(
                    Rectangle()
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.4)
                )
        }
    }

    private var crayonArtwork: some View {
        VStack(spacing: 0) {
            HighlighterNibShape()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: inkColor.opacity(0.85), location: 0.0),
                            .init(color: inkColor, location: 0.45),
                            .init(color: inkColor.opacity(0.75), location: 1.0)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 11, height: 11)

            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(inkColor.opacity(0.92))
                .frame(width: 14, height: 4)

            VStack(spacing: 0) {
                Rectangle()
                    .fill(barrelGradient)
                    .frame(width: 14, height: 7)
                Rectangle()
                    .fill(inkColor)
                    .frame(width: 14, height: 4.5)
                Rectangle()
                    .fill(barrelGradient)
                    .frame(width: 14, height: 15.5)
            }
            .overlay(
                Rectangle()
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.4)
            )
        }
    }

    private var fountainPenArtwork: some View {
        VStack(spacing: 0) {
            ZStack {
                FountainNibShape()
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color(red: 0.56, green: 0.58, blue: 0.62), location: 0.0),
                                .init(color: Color(red: 0.88, green: 0.89, blue: 0.92), location: 0.36),
                                .init(color: Color(red: 0.72, green: 0.74, blue: 0.78), location: 0.66),
                                .init(color: Color(red: 0.48, green: 0.50, blue: 0.54), location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )

                VStack(spacing: 0) {
                    Rectangle()
                        .fill(Color.black.opacity(0.55))
                        .frame(width: 0.7, height: 9.5)
                    Circle()
                        .fill(Color.white.opacity(0.92))
                        .overlay(Circle().stroke(Color.black.opacity(0.45), lineWidth: 0.4))
                        .frame(width: 2.3, height: 2.3)
                }
                .offset(y: -2.0)

                FountainNibShape()
                    .stroke(Color.black.opacity(0.18), lineWidth: 0.45)
            }
            .frame(width: 12.5, height: 18)

            Capsule()
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.68), Color(white: 0.95), Color(white: 0.62)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(width: 14.5, height: 3.0)

            VStack(spacing: 0) {
                Rectangle()
                    .fill(barrelGradient)
                    .frame(width: 14, height: 5.5)
                Rectangle()
                    .fill(inkColor)
                    .frame(width: 14, height: 2.8)
                Rectangle()
                    .fill(barrelGradient)
                    .frame(width: 14, height: 15.5)
            }
            .overlay(
                Rectangle()
                    .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.4)
            )
        }
    }
}

private struct ToolConeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct HighlighterNibShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX - 1.8, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.midX + 1.8, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

private struct FountainNibShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.50, y: 0))
        p.addCurve(
            to: CGPoint(x: w * 0.96, y: h * 0.56),
            control1: CGPoint(x: w * 0.72, y: h * 0.24),
            control2: CGPoint(x: w * 0.98, y: h * 0.42)
        )
        p.addLine(to: CGPoint(x: w * 0.78, y: h))
        p.addLine(to: CGPoint(x: w * 0.22, y: h))
        p.addLine(to: CGPoint(x: w * 0.04, y: h * 0.56))
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: 0),
            control1: CGPoint(x: w * 0.02, y: h * 0.42),
            control2: CGPoint(x: w * 0.28, y: h * 0.24)
        )
        p.closeSubpath()
        return p
    }
}

// MARK: - Non-Interactive Static Drawing Overlay (Shown While Typing)

struct PaperKitStaticOverlayView: View {
    let drawingFilename: String
    let canvasSize: CGSize
    var scrollOffset: CGFloat = 0

    @State private var renderedImage: NSImage?
    private let revisionStore = DrawingPreviewRevision.shared

    var body: some View {
        let revision = revisionStore.version
        let displayImage = DrawingStorageManager.cachedPreview(named: drawingFilename) ?? renderedImage

        Group {
            if let displayImage {
                Image(nsImage: displayImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(
                        width: displayImage.size.width,
                        height: displayImage.size.height,
                        alignment: .topLeading
                    )
                    .offset(y: -scrollOffset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .clipped()
            }
        }
        .allowsHitTesting(false)
        .task(id: "\(drawingFilename)-\(revision)") {
            if let cached = DrawingStorageManager.cachedPreview(named: drawingFilename) {
                renderedImage = cached
                return
            }
            let image = await DrawingStorageManager.loadAndRenderPreview(
                named: drawingFilename,
                targetSize: canvasSize
            )
            renderedImage = image
        }
    }
}
