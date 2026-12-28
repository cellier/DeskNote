import AppKit
import SwiftUI

/// NSScrollView subclass ensuring clicks anywhere inside the card body (including empty space below
/// the last line or inside bottom scroll padding) immediately focus the embedded MarkdownTextView.
private final class ClickableEditorScrollView: NSScrollView {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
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
    let onTextChange: (String) -> Void
    let onRequestClose: () -> Void
    let onRequestNewNote: () -> Void
    var onScrollOffsetChange: ((CGFloat) -> Void)? = nil

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = ClickableEditorScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay
        // Add comfortable 28pt bottom scroll inset so the bottom-right page-curl never obscures the last line,
        // while keeping top inset == 0 so Line 0 stays pixel-locked with PaperPatternView's topOffset!
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 28, right: 0)
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true

        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)

        let textContainer = NSTextContainer(size: NSSize(width: 260, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)

        let textView = MarkdownTextView(frame: .zero, textContainer: textContainer)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.onTextChange = onTextChange
        textView.onRequestClose = onRequestClose
        textView.onRequestNewNote = onRequestNewNote
        textView.textContainerInset = NSSize(width: 14 + extraLeadingInset, height: 8)
        textView.setPlainText(text)

        scrollView.documentView = textView
        context.coordinator.onScrollOffsetChange = onScrollOffsetChange
        context.coordinator.attach(scrollView: scrollView, textView: textView)

        if shouldFocusOnAppear {
            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? MarkdownTextView else { return }
        textView.onTextChange = onTextChange
        textView.onRequestClose = onRequestClose
        textView.onRequestNewNote = onRequestNewNote
        let desiredInset = NSSize(width: 14 + extraLeadingInset, height: 8)
        if textView.textContainerInset != desiredInset {
            textView.textContainerInset = desiredInset
        }
        context.coordinator.onScrollOffsetChange = onScrollOffsetChange
        context.coordinator.syncTextViewMinimumSizeIfNeeded()

        if textView.exportMarkdown() != text && !textView.hasMarkedText() {
            textView.setPlainText(text)
        }
    }

    @MainActor
    final class Coordinator {
        var onScrollOffsetChange: ((CGFloat) -> Void)?

        private weak var scrollView: NSScrollView?
        private weak var textView: MarkdownTextView?
        private var frameObserver: NSObjectProtocol?
        private var boundsObserver: NSObjectProtocol?
        private var lastSyncedContentSize: NSSize = .zero
        private var lastReportedScrollY: CGFloat = .nan

        func attach(scrollView: NSScrollView, textView: MarkdownTextView) {
            self.scrollView = scrollView
            self.textView = textView

            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.syncTextViewMinimumSizeIfNeeded()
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

            syncTextViewMinimumSizeIfNeeded()
            handleScrollBoundsChanged()
        }

        func syncTextViewMinimumSizeIfNeeded() {
            guard let scrollView, let textView else { return }
            let visibleWidth = scrollView.contentSize.width
            // Fill the full scroll view height so clicking empty lower areas always hits MarkdownTextView directly.
            let minEditorHeight = max(scrollView.bounds.height - scrollView.contentInsets.bottom, 60)
            let effectiveSize = NSSize(width: visibleWidth, height: minEditorHeight)
            guard effectiveSize.width > 0 && effectiveSize.height > 0 else { return }

            let sizeChanged = abs(effectiveSize.width - lastSyncedContentSize.width) > 0.5
                || abs(effectiveSize.height - lastSyncedContentSize.height) > 0.5
            guard sizeChanged else { return }
            lastSyncedContentSize = effectiveSize

            if abs(textView.minSize.height - effectiveSize.height) > 0.5 {
                textView.minSize = NSSize(width: 0, height: effectiveSize.height)
            }
            if textView.frame.height < effectiveSize.height || abs(textView.frame.width - effectiveSize.width) > 0.5 {
                let targetHeight = max(textView.frame.height, effectiveSize.height)
                textView.setFrameSize(NSSize(width: effectiveSize.width, height: targetHeight))
            }
            textView.rescaleInlineImagesIfNeeded()
            textView.window?.invalidateCursorRects(for: textView)
        }

        private func handleScrollBoundsChanged() {
            guard let scrollView, let textView else { return }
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
