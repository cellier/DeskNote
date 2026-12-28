import AppKit
import PaperKit
import PencilKit
import SwiftUI

// MARK: - Drawing Storage & Preview Renderer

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
            .appendingPathComponent("DeskNote", isDirectory: true)
            .appendingPathComponent("Drawings", isDirectory: true)
    }

    static func url(for filename: String) -> URL {
        let safeName = (filename as NSString).lastPathComponent
        return drawingsDirectoryURL.appendingPathComponent(safeName, isDirectory: false)
    }

    static func loadMarkup(named filename: String) -> PaperMarkup? {
        let fileURL = url(for: filename)
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL) else {
            return nil
        }
        return try? PaperMarkup(dataRepresentation: data)
    }

    static func saveMarkup(
        _ markup: PaperMarkup,
        existingFilename: String?
    ) async -> String? {
        do {
            let data = try await markup.dataRepresentation()
            let dir = drawingsDirectoryURL
            if !FileManager.default.fileExists(atPath: dir.path) {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            }
            let filename = existingFilename ?? "\(UUID().uuidString.lowercased()).papermarkup"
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
    }

    static func cachedPreview(named filename: String) -> NSImage? {
        previewCache.object(forKey: url(for: filename).path as NSString)
    }

    static func loadAndRenderPreview(named filename: String, targetSize: CGSize) async -> NSImage? {
        let key = url(for: filename).path as NSString
        if let cached = previewCache.object(forKey: key) {
            return cached
        }
        guard let markup = loadMarkup(named: filename) else { return nil }
        guard let image = await renderPreviewImage(from: markup, targetSize: targetSize) else { return nil }
        previewCache.setObject(image, forKey: key)
        return image
    }

    static func renderPreviewImage(from markup: PaperMarkup, targetSize: CGSize) async -> NSImage? {
        let bounds = markup.bounds
        let renderW = max(1, bounds.width > 1 ? bounds.width : targetSize.width)
        let renderH = max(1, bounds.height > 1 ? bounds.height : targetSize.height)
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
        // Flip to match PaperKit top-left coordinate space
        ctx.translateBy(x: 0, y: renderH)
        ctx.scaleBy(x: 1, y: -1)

        await markup.draw(
            in: ctx,
            frame: CGRect(x: 0, y: 0, width: renderW, height: renderH),
            options: RenderingOptions()
        )

        guard let cgImage = ctx.makeImage() else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: renderW, height: renderH))
    }

    static func cachePreview(_ image: NSImage, for filename: String) {
        previewCache.setObject(image, forKey: url(for: filename).path as NSString)
    }
}

// MARK: - Live PaperKit Interactive Drawing Canvas + Toolbar (macOS 26/27)

struct PaperKitDrawingCanvasView: NSViewControllerRepresentable {
    let noteID: UUID
    let drawingFilename: String?
    let clearToken: Int
    let onDrawingFilenameChanged: (String?) -> Void

    func makeNSViewController(context: Context) -> PaperKitContainerViewController {
        let vc = PaperKitContainerViewController(
            initialFilename: drawingFilename,
            onFilenameChanged: onDrawingFilenameChanged
        )
        return vc
    }

    func updateNSViewController(_ vc: PaperKitContainerViewController, context: Context) {
        vc.onFilenameChanged = onDrawingFilenameChanged
        vc.handleClearToken(clearToken)
    }
}

@MainActor
final class PaperKitContainerViewController: NSViewController, PaperMarkupViewController.Delegate {
    private var currentFilename: String?
    var onFilenameChanged: (String?) -> Void

    private let featureSet: FeatureSet = {
        var set = FeatureSet.latest
        set.insert(.drawing)
        set.insert(.text)
        set.insert(.shapeStrokes)
        set.insert(.shapeFills)
        return set
    }()

    private var paperVC: PaperMarkupViewController!
    private var toolbarVC: MarkupToolbarViewController!
    private var lastClearToken: Int = 0
    private var saveTask: Task<Void, Never>?
    private var hasConfiguredInitialBounds = false

    init(initialFilename: String?, onFilenameChanged: @escaping (String?) -> Void) {
        self.currentFilename = initialFilename
        self.onFilenameChanged = onFilenameChanged
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        saveTask?.cancel()
    }

    override func loadView() {
        let root = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 220))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.clear.cgColor
        self.view = root
    }

    override func viewDidLoad() {
        super.viewDidLoad()

        let initialBounds = CGRect(x: 0, y: 0, width: 280, height: 220)
        var initialMarkup: PaperMarkup
        if let filename = currentFilename,
           let loaded = DrawingStorageManager.loadMarkup(named: filename) {
            initialMarkup = loaded
            hasConfiguredInitialBounds = true
        } else {
            initialMarkup = PaperMarkup(bounds: initialBounds)
        }
        if #available(macOS 27.0, *) {
            initialMarkup.backgroundColor = CGColor(gray: 0, alpha: 0)
        }

        paperVC = PaperMarkupViewController(markup: initialMarkup, supportedFeatureSet: featureSet)
        paperVC.delegate = self
        paperVC.isEditable = true
        paperVC.indirectPointerTouchMode = .drawing
        paperVC.zoomRange = 1.0...1.0
        paperVC.drawingTool = PKInkingTool(.pen, color: MarkdownStyler.inkColor, width: 3.0)

        if #available(macOS 27.0, *) {
            paperVC.scrollConfiguration.isScrollEnabled = false
            paperVC.scrollConfiguration.bouncesZoom = false
        }

        toolbarVC = MarkupToolbarViewController(supportedFeatureSet: featureSet)
        toolbarVC.delegate = paperVC
        toolbarVC.indirectPointerTouchModes = [.drawing, .selection]
        toolbarVC.selectedIndirectPointerTouchMode = .drawing
        toolbarVC.selectedDrawingTool = paperVC.drawingTool

        addChild(paperVC)
        addChild(toolbarVC)

        let canvasView = paperVC.view
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        canvasView.wantsLayer = true
        canvasView.layer?.backgroundColor = NSColor.clear.cgColor
        view.addSubview(canvasView)

        let toolbarContainer = NSVisualEffectView()
        toolbarContainer.translatesAutoresizingMaskIntoConstraints = false
        toolbarContainer.material = .hudWindow
        toolbarContainer.blendingMode = .withinWindow
        toolbarContainer.state = .active
        toolbarContainer.wantsLayer = true
        toolbarContainer.layer?.cornerRadius = 12
        toolbarContainer.layer?.masksToBounds = true

        let toolbarView = toolbarVC.view
        toolbarView.translatesAutoresizingMaskIntoConstraints = false
        toolbarContainer.addSubview(toolbarView)
        view.addSubview(toolbarContainer)

        NSLayoutConstraint.activate([
            canvasView.topAnchor.constraint(equalTo: view.topAnchor),
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            toolbarContainer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toolbarContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
            toolbarContainer.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 8),
            toolbarContainer.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -8),

            toolbarView.topAnchor.constraint(equalTo: toolbarContainer.topAnchor, constant: 2),
            toolbarView.bottomAnchor.constraint(equalTo: toolbarContainer.bottomAnchor, constant: -2),
            toolbarView.leadingAnchor.constraint(equalTo: toolbarContainer.leadingAnchor, constant: 4),
            toolbarView.trailingAnchor.constraint(equalTo: toolbarContainer.trailingAnchor, constant: -4)
        ])

        clearOpaqueBackgroundsRecursively(in: canvasView)
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        if !hasConfiguredInitialBounds, view.bounds.width > 40, view.bounds.height > 40 {
            hasConfiguredInitialBounds = true
            var fresh = PaperMarkup(bounds: CGRect(origin: .zero, size: view.bounds.size))
            if #available(macOS 27.0, *) {
                fresh.backgroundColor = CGColor(gray: 0, alpha: 0)
            }
            paperVC.markup = fresh
            clearOpaqueBackgroundsRecursively(in: paperVC.view)
        }
    }

    func handleClearToken(_ token: Int) {
        guard token != lastClearToken else { return }
        lastClearToken = token

        saveTask?.cancel()
        let size = view.bounds.width > 40 ? view.bounds.size : CGSize(width: 280, height: 220)
        var emptyMarkup = PaperMarkup(bounds: CGRect(origin: .zero, size: size))
        if #available(macOS 27.0, *) {
            emptyMarkup.backgroundColor = CGColor(gray: 0, alpha: 0)
        }
        paperVC.markup = emptyMarkup

        if let existing = currentFilename {
            DrawingStorageManager.deleteDrawing(named: existing)
            currentFilename = nil
            onFilenameChanged(nil)
        }
    }

    func paperMarkupViewControllerDidChangeMarkup(_ paperMarkupViewController: PaperMarkupViewController) {
        guard let markup = paperMarkupViewController.markup else { return }
        scheduleSave(markup: markup)
    }

    func paperMarkupViewControllerDidBeginDrawing(_ paperMarkupViewController: PaperMarkupViewController) {
        clearOpaqueBackgroundsRecursively(in: paperMarkupViewController.view)
    }

    private func scheduleSave(markup: PaperMarkup) {
        saveTask?.cancel()
        let existingFilename = currentFilename
        let targetSize = view.bounds.size
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }
            guard let savedName = await DrawingStorageManager.saveMarkup(markup, existingFilename: existingFilename) else {
                return
            }
            if let preview = await DrawingStorageManager.renderPreviewImage(from: markup, targetSize: targetSize) {
                DrawingStorageManager.cachePreview(preview, for: savedName)
            }
            await MainActor.run { [weak self] in
                guard let self else { return }
                self.currentFilename = savedName
                self.onFilenameChanged(savedName)
            }
        }
    }

    private func clearOpaqueBackgroundsRecursively(in view: NSView) {
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.clear.cgColor
        if let scrollView = view as? NSScrollView {
            scrollView.drawsBackground = false
            scrollView.backgroundColor = .clear
        }
        for subview in view.subviews {
            clearOpaqueBackgroundsRecursively(in: subview)
        }
    }
}

// MARK: - Non-Interactive Static Drawing Overlay (Shown While Typing)

struct PaperKitStaticOverlayView: View {
    let drawingFilename: String
    let canvasSize: CGSize

    @State private var renderedImage: NSImage?

    var body: some View {
        Group {
            if let renderedImage {
                Image(nsImage: renderedImage)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .allowsHitTesting(false)
        .task(id: drawingFilename) {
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
