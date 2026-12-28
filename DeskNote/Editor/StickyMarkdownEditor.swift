import AppKit
import SwiftUI

/// NSScrollView subclass ensuring clicks anywhere inside the card body (including empty space below
/// the last line or inside bottom scroll padding) immediately focus the embedded MarkdownTextView,
/// and triggering synchronous text reflow during live window resizing.
private final class ClickableEditorScrollView: NSScrollView {
    var onLayout: (() -> Void)?
    var isDragging: Bool = false
    private var lastLayoutSize: NSSize = .zero

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func layout() {
        super.layout()
        guard !isDragging else { return }
        let currentSize = bounds.size
        guard abs(currentSize.width - lastLayoutSize.width) >= 0.5
            || abs(currentSize.height - lastLayoutSize.height) >= 0.5 else { return }
        lastLayoutSize = currentSize
        onLayout?()
    }

    override func mouseDown(with event: NSEvent) {
        if let textView = documentView as? MarkdownTextView {
            window?.makeFirstResponder(textView)
            let endLoc = (textView.string as NSString).length
            textView.setSelectedRange(NSRange(location: endLoc, length: 0))
            return
        }
        super.mouseDown(with: event)
    }
}

struct StickyMarkdownEditor: NSViewRepresentable {
    let text: String
    let shouldFocusOnAppear: Bool
    var extraLeadingInset: CGFloat = 0
    var fontStyle: NoteFontStyle = .system
    var hasDrawing: Bool = false
    var prefersLightInk: Bool = false
    var isDragging: Bool = false
    let onTextChange: (String) -> Void
    let onRequestClose: () -> Void
    let onRequestNewNote: () -> Void
    var onScrollOffsetChange: ((CGFloat) -> Void)? = nil

    /// Symmetric base horizontal padding so text stays comfortably inside the ruled lines (`size.width - 12`)
    /// and clear of scalloped/deckle edges. For left-only punch-hole styles (`.looseLeaf`, `extraLeadingInset > 6`),
    /// the extra left clearance is applied via leading frame offset so the right margin stays balanced at `18pt`.
    private var horizontalTextInset: CGFloat {
        extraLeadingInset <= 6 ? (18 + extraLeadingInset) : 18
    }

    private var asymmetricLeadingOffset: CGFloat {
        extraLeadingInset > 6 ? max(0, extraLeadingInset - 4) : 0
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = ClickableEditorScrollView()
        scrollView.wantsLayer = true
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        // Add comfortable 28pt bottom scroll inset so the bottom-right page-curl never obscures the last line,
        // while keeping top inset == 0 so Line 0 stays pixel-locked with PaperPatternView's topOffset!
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 28, right: 0)
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(size: NSSize(width: 240, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = false
        layoutManager.addTextContainer(textContainer)

        let textView = MarkdownTextView(frame: .zero, textContainer: textContainer)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.onTextChange = onTextChange
        textView.onRequestClose = onRequestClose
        textView.onRequestNewNote = onRequestNewNote
        textView.fontStyle = fontStyle
        textView.hasDrawing = hasDrawing
        textView.prefersLightInk = prefersLightInk
        textView.textContainerInset = NSSize(width: horizontalTextInset, height: 8)
        textView.setPlainText(text)

        scrollView.documentView = textView
        context.coordinator.onScrollOffsetChange = onScrollOffsetChange
        context.coordinator.leadingOffset = asymmetricLeadingOffset
        context.coordinator.attach(scrollView: scrollView, textView: textView)
        scrollView.onLayout = { [weak coordinator = context.coordinator] in
            coordinator?.syncLayout(force: false)
        }

        if shouldFocusOnAppear {
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        if let clickableScroll = scrollView as? ClickableEditorScrollView {
            clickableScroll.isDragging = isDragging
        }
        context.coordinator.isDragging = isDragging

        scrollView.wantsLayer = true
        if let layer = scrollView.layer {
            if layer.shouldRasterize != isDragging {
                layer.shouldRasterize = isDragging
            }
            if isDragging {
                layer.rasterizationScale = scrollView.window?.backingScaleFactor
                    ?? NSScreen.main?.backingScaleFactor
                    ?? 2.0
            }
        }

        // Skip layout/reflow/text syncing while actively dragging the window to prevent subpixel jitter
        guard !isDragging else { return }

        guard let textView = scrollView.documentView as? MarkdownTextView else { return }
        textView.hasDrawing = hasDrawing
        textView.prefersLightInk = prefersLightInk
        textView.onTextChange = onTextChange
        textView.onRequestClose = onRequestClose
        textView.onRequestNewNote = onRequestNewNote

        let fontChanged = textView.fontStyle != fontStyle
        if fontChanged {
            textView.fontStyle = fontStyle
        }

        let desiredInset = NSSize(width: horizontalTextInset, height: 8)
        let insetChanged = textView.textContainerInset != desiredInset
        if insetChanged {
            textView.textContainerInset = desiredInset
        }

        let offsetChanged = abs(context.coordinator.leadingOffset - asymmetricLeadingOffset) > 0.5
        context.coordinator.leadingOffset = asymmetricLeadingOffset
        context.coordinator.onScrollOffsetChange = onScrollOffsetChange

        let textUpdated: Bool
        if textView.exportMarkdown() != text && !textView.hasMarkedText() {
            textView.setPlainText(text)
            textUpdated = true
        } else {
            textUpdated = false
        }

        context.coordinator.syncLayout(force: fontChanged || insetChanged || offsetChanged || textUpdated)
    }

    @MainActor
    final class Coordinator {
        var onScrollOffsetChange: ((CGFloat) -> Void)?
        var leadingOffset: CGFloat = 0
        var isDragging: Bool = false

        private weak var scrollView: NSScrollView?
        private weak var textView: MarkdownTextView?
        private var frameObserver: NSObjectProtocol?
        private var boundsObserver: NSObjectProtocol?
        private var lastSyncedContentSize: NSSize = .zero
        private var lastSyncedInset: NSSize = .zero
        private var lastSyncedLeadingOffset: CGFloat = 0
        private var lastReportedScrollY: CGFloat = .nan
        private var isSyncingLayout = false

        func attach(scrollView: NSScrollView, textView: MarkdownTextView) {
            self.scrollView = scrollView
            self.textView = textView

            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.syncLayout(force: false)
                }
            }

            boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handleScrollBoundsChanged()
                }
            }

            syncLayout(force: true)
            handleScrollBoundsChanged()
        }

        func syncLayout(force: Bool) {
            guard !isDragging,
                  !isSyncingLayout,
                  let scrollView,
                  let textView,
                  let textContainer = textView.textContainer,
                  let layoutManager = textView.layoutManager else { return }

            // Use scrollView.bounds.width (NOT scrollView.contentSize.width!):
            // When StickyNoteView applies `.rotationEffect`, NSScrollView.contentSize reads the
            // rotated frame's axis-aligned bounding box (inflated by height * sin(angle) by 12–20pt!),
            // whereas scrollView.bounds.width is always the exact unrotated paper width.
            let visibleWidth = scrollView.bounds.width
            let visibleHeight = scrollView.bounds.height
            let minEditorHeight = max(visibleHeight - scrollView.contentInsets.bottom, 60)
            let effectiveSize = NSSize(width: visibleWidth, height: minEditorHeight)
            guard effectiveSize.width > 1 && visibleHeight > 1 else { return }

            let currentInset = textView.textContainerInset
            let effectiveLeadingOffset = min(leadingOffset, max(0, visibleWidth - 40))
            let editorWidth = max(1, visibleWidth - effectiveLeadingOffset)
            let targetContainerWidth = max(20, editorWidth - currentInset.width * 2)

            let sizeChanged = abs(effectiveSize.width - lastSyncedContentSize.width) > 0.5
                || abs(effectiveSize.height - lastSyncedContentSize.height) > 0.5
            let insetChanged = abs(currentInset.width - lastSyncedInset.width) > 0.5
                || abs(currentInset.height - lastSyncedInset.height) > 0.5
            let offsetChanged = abs(effectiveLeadingOffset - lastSyncedLeadingOffset) > 0.5
            let widthDrifted = abs(textView.frame.width - editorWidth) > 0.5
                || abs(textContainer.containerSize.width - targetContainerWidth) > 0.5
            guard force || sizeChanged || insetChanged || offsetChanged || widthDrifted else { return }

            isSyncingLayout = true
            defer { isSyncingLayout = false }

            lastSyncedContentSize = effectiveSize
            lastSyncedInset = currentInset
            lastSyncedLeadingOffset = effectiveLeadingOffset

            if abs(textView.frame.origin.x - effectiveLeadingOffset) > 0.5 {
                textView.setFrameOrigin(NSPoint(x: effectiveLeadingOffset, y: 0))
            }
            if abs(textView.frame.width - editorWidth) > 0.5 {
                textView.setFrameSize(NSSize(width: editorWidth, height: max(textView.frame.height, minEditorHeight)))
            }

            textContainer.widthTracksTextView = false
            if abs(textContainer.containerSize.width - targetContainerWidth) > 0.5 {
                textContainer.containerSize = NSSize(
                    width: targetContainerWidth,
                    height: CGFloat.greatestFiniteMagnitude
                )
            }

            // Reflow Polaroid thumbnails before measuring final document height
            textView.rescaleInlineImagesIfNeeded()

            // Force layout and measure the exact reflowed height (allowing both growth AND shrinking!)
            layoutManager.ensureLayout(for: textContainer)
            let usedHeight = ceil(layoutManager.usedRect(for: textContainer).height + currentInset.height * 2)
            let targetHeight = max(minEditorHeight, usedHeight)

            if abs(textView.minSize.height - minEditorHeight) > 0.5 {
                textView.minSize = NSSize(width: 0, height: minEditorHeight)
            }
            if abs(textView.frame.width - editorWidth) > 0.5 || abs(textView.frame.height - targetHeight) > 0.5 {
                textView.setFrameSize(NSSize(width: editorWidth, height: targetHeight))
            }

            // Clamp horizontal scroll origin to 0 and clamp vertical scroll origin within valid document bounds
            let maxScrollY = max(0, targetHeight + scrollView.contentInsets.bottom - visibleHeight)
            let currentOrigin = scrollView.contentView.bounds.origin
            let clampedY = min(max(0, currentOrigin.y), maxScrollY)
            if abs(currentOrigin.x) > 0.25 || abs(currentOrigin.y - clampedY) > 0.25 {
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: clampedY))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }

            textView.needsDisplay = true
            textView.window?.invalidateCursorRects(for: textView)
        }

        private func handleScrollBoundsChanged() {
            guard let scrollView, let textView else { return }
            let currentOrigin = scrollView.contentView.bounds.origin
            if abs(currentOrigin.x) > 0.25 {
                scrollView.contentView.scroll(to: NSPoint(x: 0, y: currentOrigin.y))
                scrollView.reflectScrolledClipView(scrollView.contentView)
            }
            let scrollY = scrollView.contentView.bounds.origin.y
            if lastReportedScrollY.isNaN || abs(scrollY - lastReportedScrollY) > 0.25 {
                lastReportedScrollY = scrollY
                onScrollOffsetChange?(scrollY)
                textView.window?.invalidateCursorRects(for: textView)
            }
        }

        deinit {
            if let frameObserver {
                NotificationCenter.default.removeObserver(frameObserver)
            }
            if let boundsObserver {
                NotificationCenter.default.removeObserver(boundsObserver)
            }
        }
    }
}
