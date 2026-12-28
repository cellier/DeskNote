import AppKit
import SwiftUI

/// Renders a sticky note cleanly at @2x Retina resolution (paper style, texture, ruling pattern,
/// physical fastener, Markdown text, inline Polaroid photos, PaperKit drawing, resting tilt, and soft shadow)
/// without any hover controls or blinking caret, and copies it to the system pasteboard as PNG + NSImage.
@MainActor
enum NoteImageExporter {
    static func copyNoteAsImage(
        note: Note,
        panelSize: NSSize,
        appearance: NSAppearance? = nil
    ) async -> Bool {
        let exportSize = NSSize(
            width: max(StickyNotePanel.undockedMinSize.width, panelSize.width),
            height: max(StickyNotePanel.undockedMinSize.height, panelSize.height)
        )

        let drawingImage: NSImage?
        if let filename = note.drawingFilename {
            let paperSize = CGSize(
                width: max(120, exportSize.width - PaperCanvasMetrics.sideInset * 2),
                height: max(100, exportSize.height - PaperCanvasMetrics.topInset - PaperCanvasMetrics.bottomInset)
            )
            drawingImage = await DrawingStorageManager.loadAndRenderPreview(
                named: filename,
                targetSize: paperSize
            )
        } else {
            drawingImage = nil
        }

        guard let image = renderSnapshot(
            for: note,
            size: exportSize,
            drawingImage: drawingImage,
            appearance: appearance ?? NSApp.effectiveAppearance
        ) else {
            return false
        }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
        if let pngData = pngRepresentation(of: image) {
            pasteboard.setData(pngData, forType: .png)
        }
        return true
    }

    static func renderSnapshot(
        for note: Note,
        size: NSSize,
        drawingImage: NSImage?,
        appearance: NSAppearance
    ) -> NSImage? {
        let colorScheme: ColorScheme = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light
        let snapshotView = NoteExportSnapshotView(
            note: note,
            drawingImage: drawingImage
        )
        .environment(\.colorScheme, colorScheme)
        .frame(width: size.width, height: size.height)

        let hostingView = NSHostingView(rootView: snapshotView)
        hostingView.frame = NSRect(origin: .zero, size: size)
        hostingView.appearance = appearance
        hostingView.wantsLayer = true
        hostingView.layer?.backgroundColor = NSColor.clear.cgColor

        // Attach briefly to an offscreen borderless window so AppKit/SwiftUI resolves layout, fonts, and @2x backing.
        let offscreenWindow = NSWindow(
            contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        offscreenWindow.isOpaque = false
        offscreenWindow.backgroundColor = .clear
        offscreenWindow.hasShadow = false
        offscreenWindow.appearance = appearance
        offscreenWindow.contentView = hostingView

        hostingView.layoutSubtreeIfNeeded()

        let scale: CGFloat = 2.0
        let pixelW = max(2, Int((size.width * scale).rounded()))
        let pixelH = max(2, Int((size.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        rep.size = size

        hostingView.cacheDisplay(in: hostingView.bounds, to: rep)

        let output = NSImage(size: size)
        output.addRepresentation(rep)
        return output
    }

    private static func pngRepresentation(of image: NSImage) -> Data? {
        if let bitmap = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first {
            return bitmap.representation(using: .png, properties: [:])
        }
        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        return bitmap.representation(using: .png, properties: [:])
    }
}

// MARK: - Clean Export-Only SwiftUI View (No Hover Chrome, No Caret)

private struct NoteExportSnapshotView: View {
    let note: Note
    let drawingImage: NSImage?

    private let paperTopMargin: CGFloat = 32

    var body: some View {
        let shapeSeed = PaperShapeSeed.from(note.id)
        let cardShape = PaperCardShape(
            style: note.paperStyle,
            cornerRadius: PaperCanvasMetrics.paperCornerRadius,
            seed: shapeSeed
        )
        let clipStyle = FillStyle(eoFill: cardShape.usesEvenOddFill)
        let effectiveTopMargin = paperTopMargin + note.paperStyle.extraTopContentInset

        ZStack(alignment: .top) {
            ZStack(alignment: .top) {
                PaperPatternView(
                    tint: note.tint,
                    pattern: note.paperPattern,
                    paperStyle: note.paperStyle,
                    shapeSeed: shapeSeed,
                    topOffset: effectiveTopMargin + 8,
                    clipTop: effectiveTopMargin,
                    scrollOffset: 0,
                    cornerRadius: PaperCanvasMetrics.paperCornerRadius,
                    showsPinDimple: note.fastener == .pin,
                    isPinnedOnTop: note.isAlwaysOnTop
                )

                VStack(spacing: 0) {
                    Color.clear.frame(height: effectiveTopMargin)

                    StaticMarkdownExportTextView(
                        text: note.content,
                        extraLeadingInset: note.paperStyle.extraLeadingContentInset,
                        fontStyle: note.fontStyle,
                        prefersLightInk: note.tint.prefersLightInk
                    )
                }

                if let drawingImage {
                    Image(nsImage: drawingImage)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .padding(.top, effectiveTopMargin)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .clipShape(cardShape, style: clipStyle)
            .background {
                PhysicalPaperShadowView(
                    tint: note.tint,
                    isPinnedOnTop: note.isAlwaysOnTop,
                    isDragging: false,
                    cornerRadius: PaperCanvasMetrics.paperCornerRadius,
                    paperStyle: note.paperStyle,
                    shapeSeed: shapeSeed
                )
            }
            .padding(.top, PaperCanvasMetrics.topInset)
            .padding(.leading, PaperCanvasMetrics.sideInset)
            .padding(.trailing, PaperCanvasMetrics.sideInset)
            .padding(.bottom, PaperCanvasMetrics.bottomInset)

            NoteFastenerView(
                fastener: note.fastener,
                isPinnedOnTop: note.isAlwaysOnTop,
                tint: note.tint,
                isDraggingNote: false,
                onToggleAlwaysOnTop: {}
            )
            // Flatten 3D rotation3DEffect fastener layers (binder clip wire handles, lifted push-pin)
            // into Metal before NSView cacheDisplay so 3D transforms stay centered in exported PNGs.
            .drawingGroup()
        }
        .rotationEffect(.degrees(note.restingTiltDegrees), anchor: UnitPoint(x: 0.5, y: 0.18))
    }
}

private struct StaticMarkdownExportTextView: NSViewRepresentable {
    let text: String
    let extraLeadingInset: CGFloat
    var fontStyle: NoteFontStyle = .system
    var prefersLightInk: Bool = false

    func makeNSView(context: Context) -> MarkdownTextView {
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(size: NSSize(width: 240, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = MarkdownTextView(frame: .zero, textContainer: textContainer)
        textView.isEditable = false
        textView.isSelectable = false
        textView.fontStyle = fontStyle
        textView.prefersLightInk = prefersLightInk
        textView.textContainerInset = NSSize(width: 18 + extraLeadingInset, height: 8)
        textView.setPlainText(text)
        return textView
    }

    func updateNSView(_ textView: MarkdownTextView, context: Context) {
        textView.fontStyle = fontStyle
        textView.prefersLightInk = prefersLightInk
        textView.textContainerInset = NSSize(width: 18 + extraLeadingInset, height: 8)
        if textView.exportMarkdown() != text {
            textView.setPlainText(text)
        }
        textView.rescaleInlineImagesIfNeeded()
    }
}
