import AppKit

final class DeskNoteImageAttachment: NSTextAttachment {
    let filename: String
    let altText: String

    init(filename: String, altText: String = "image", thumbnail: NSImage) {
        self.filename = filename
        self.altText = altText
        super.init(data: nil, ofType: nil)
        applyThumbnail(thumbnail)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func applyThumbnail(_ thumbnail: NSImage) {
        let cell = NSTextAttachmentCell(imageCell: thumbnail)
        self.attachmentCell = cell
        self.image = thumbnail
        self.bounds = NSRect(origin: .zero, size: thumbnail.size)
    }
}

final class MarkdownTextView: NSTextView {
    var onTextChange: ((String) -> Void)?
    var onRequestClose: (() -> Void)?
    var onRequestNewNote: (() -> Void)?
    var fontStyle: NoteFontStyle = .system {
        didSet {
            guard oldValue != fontStyle else { return }
            font = bodyFont
            if !hasMarkedText() {
                restyleAndCache()
            }
        }
    }
    var hasDrawing: Bool = false {
        didSet {
            if oldValue != hasDrawing {
                needsDisplay = true
            }
        }
    }
    var prefersLightInk: Bool = false {
        didSet {
            guard oldValue != prefersLightInk else { return }
            insertionPointColor = MarkdownStyler.resolvedInkColor(prefersLightInk: prefersLightInk)
            if !hasMarkedText() {
                restyleAndCache()
            }
            needsDisplay = true
        }
    }

    private var cachedTodos: [MarkdownTodoItem] = []
    private var cachedBullets: [MarkdownBulletItem] = []
    private var cachedLinks: [MarkdownLinkItem] = []
    private var trackingArea: NSTrackingArea?
    private var isApplyingStyle = false
    private var contextMenuLinkURL: URL?
    private var lastThumbnailMaxWidth: CGFloat = 0

    private var bodyFont: NSFont {
        fontStyle.nsFont(size: MarkdownStyler.bodyFontSize, weight: .regular)
    }

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        drawsBackground = false
        backgroundColor = .clear
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isContinuousSpellCheckingEnabled = false
        isHorizontallyResizable = false
        isVerticallyResizable = true
        autoresizingMask = [.width]
        textContainerInset = NSSize(width: 18, height: 8)
        textContainer?.lineFragmentPadding = 2
        textContainer?.lineBreakMode = .byWordWrapping
        textContainer?.widthTracksTextView = true
        font = bodyFont
        defaultParagraphStyle = MarkdownStyler.defaultParagraphStyle()
        typingAttributes = MarkdownStyler.defaultTypingAttributes()
        insertionPointColor = MarkdownStyler.inkColor
        registerForDraggedTypes([.fileURL, .png, .tiff])
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        insertionPointColor = MarkdownStyler.resolvedInkColor(prefersLightInk: prefersLightInk)
        if !hasMarkedText() {
            restyleAndCache()
        }
    }

    // MARK: - Font-Matched Caret Height (Never Stretches to 22pt Line Height)

    func adjustedInsertionPointRect(from rect: NSRect) -> NSRect {
        let currentFont = (typingAttributes[.font] as? NSFont) ?? bodyFont
        let opticalFontHeight = ceil(currentFont.ascender - currentFont.descender) + 1.0
        let targetHeight = min(rect.height, max(12.0, opticalFontHeight))
        // In flipped coordinates with minimumLineHeight, text glyphs sit at the bottom of the line fragment.
        let adjustedY = rect.maxY - targetHeight
        return NSRect(x: rect.origin.x, y: adjustedY, width: max(rect.width, 1.0), height: targetHeight)
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        let adjusted = adjustedInsertionPointRect(from: rect)
        super.drawInsertionPoint(in: adjusted, color: color, turnedOn: flag)
    }

    override func setNeedsDisplay(_ rect: NSRect, avoidAdditionalLayout flag: Bool) {
        // Expand narrow caret-blink invalidation rects to cover the full line height so blink-off never leaves ghost trails.
        if rect.width <= 4.0 && rect.height <= MarkdownStyler.lineHeight + 8.0 {
            super.setNeedsDisplay(rect.insetBy(dx: -2.0, dy: -MarkdownStyler.lineHeight), avoidAdditionalLayout: flag)
        } else {
            super.setNeedsDisplay(rect, avoidAdditionalLayout: flag)
        }
    }

    // MARK: - Markdown <-> Inline Attachment Serialization

    func setPlainText(_ markdown: String) {
        guard exportMarkdown() != markdown else { return }
        let previousSelection = selectedRange()

        let matches = AttachmentManager.attachmentMatches(in: markdown)
        if matches.isEmpty {
            string = markdown
        } else {
            let built = buildAttributedString(from: markdown, matches: matches)
            textStorage?.setAttributedString(built)
        }

        restyleAndCache()
        let maxLen = (string as NSString).length
        let clampedLocation = min(previousSelection.location, maxLen)
        setSelectedRange(NSRange(location: clampedLocation, length: 0))
    }

    func exportMarkdown() -> String {
        exportMarkdown(in: NSRange(location: 0, length: (string as NSString).length))
    }

    func exportMarkdown(in range: NSRange) -> String {
        guard let storage = textStorage, range.length > 0 else { return "" }
        let nsText = storage.string as NSString
        let clampedLoc = min(max(0, range.location), nsText.length)
        let clampedLen = min(max(0, range.length), nsText.length - clampedLoc)
        let safeRange = NSRange(location: clampedLoc, length: clampedLen)
        guard safeRange.length > 0 else { return "" }

        var result = ""
        storage.enumerateAttribute(.attachment, in: safeRange, options: []) { value, subrange, _ in
            if let attachment = value as? DeskNoteImageAttachment {
                for _ in 0..<subrange.length {
                    result += "![\(attachment.altText)](\(AttachmentManager.urlPrefix)\(attachment.filename))"
                }
            } else {
                result += nsText.substring(with: subrange)
            }
        }
        return result
    }

    private func buildAttributedString(
        from markdown: String,
        matches: [(range: NSRange, altText: String, filename: String)]
    ) -> NSMutableAttributedString {
        let nsText = markdown as NSString
        let result = NSMutableAttributedString()
        let maxThumbWidth = availableImageWidth()
        lastThumbnailMaxWidth = maxThumbWidth
        var cursor = 0

        for match in matches {
            if match.range.location > cursor {
                let plain = nsText.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
                result.append(NSAttributedString(string: plain))
            }

            if let image = AttachmentManager.loadImage(named: match.filename) {
                let thumb = AttachmentManager.polaroidThumbnail(
                    for: image,
                    seedKey: match.filename,
                    maxWidth: maxThumbWidth
                )
                let attachment = DeskNoteImageAttachment(
                    filename: match.filename,
                    altText: match.altText,
                    thumbnail: thumb
                )
                result.append(NSAttributedString(attachment: attachment))
            } else {
                result.append(NSAttributedString(string: nsText.substring(with: match.range)))
            }

            cursor = NSMaxRange(match.range)
        }

        if cursor < nsText.length {
            result.append(NSAttributedString(string: nsText.substring(from: cursor)))
        }
        return result
    }

    func rescaleInlineImagesIfNeeded() {
        guard let storage = textStorage, storage.length > 0 else { return }
        let targetWidth = availableImageWidth()
        guard abs(targetWidth - lastThumbnailMaxWidth) > 2.0 else { return }
        lastThumbnailMaxWidth = targetWidth

        var updatedAny = false
        let fullRange = NSRange(location: 0, length: storage.length)
        storage.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, _ in
            guard let attachment = value as? DeskNoteImageAttachment,
                  let original = AttachmentManager.loadImage(named: attachment.filename) else { return }
            let thumb = AttachmentManager.polaroidThumbnail(
                for: original,
                seedKey: attachment.filename,
                maxWidth: targetWidth
            )
            attachment.applyThumbnail(thumb)
            layoutManager?.invalidateLayout(forCharacterRange: range, actualCharacterRange: nil)
            updatedAny = true
        }
        if updatedAny {
            if let textContainer {
                layoutManager?.ensureLayout(for: textContainer)
            }
            needsDisplay = true
            window?.invalidateCursorRects(for: self)
        }
    }

    private func availableImageWidth() -> CGFloat {
        let visibleTextWidth: CGFloat
        if let containerWidth = textContainer?.containerSize.width,
           containerWidth > 1,
           containerWidth < 10_000 {
            visibleTextWidth = containerWidth
        } else {
            visibleTextWidth = bounds.width - textContainerInset.width * 2
        }
        return max(120, visibleTextWidth - 4)
    }

    // MARK: - Paste & Drag-and-Drop (Text, Links, and Images)

    override func copy(_ sender: Any?) {
        let sel = selectedRange()
        guard sel.length > 0 else { return }

        let pb = NSPasteboard.general
        pb.clearContents()

        // If a single inline image attachment is selected, copy both image data and Markdown syntax
        if sel.length == 1,
           let attachment = textStorage?.attribute(.attachment, at: sel.location, effectiveRange: nil) as? DeskNoteImageAttachment,
           let fullImage = AttachmentManager.loadImage(named: attachment.filename) {
            pb.writeObjects([fullImage])
            pb.setString(exportMarkdown(in: sel), forType: .string)
            return
        }

        pb.setString(exportMarkdown(in: sel), forType: .string)
    }

    override func paste(_ sender: Any?) {
        let pb = NSPasteboard.general

        // 1. Check for image file URLs copied from Finder
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            let imageURLs = urls.filter { AttachmentManager.isSupportedImageFileURL($0) }
            if !imageURLs.isEmpty {
                for url in imageURLs {
                    if let filename = AttachmentManager.saveImageFile(at: url) {
                        insertInlineImage(filename: filename)
                    }
                }
                return
            }
        }

        // 2. Check for raw screenshot / image data on pasteboard
        let imageTypes: [NSPasteboard.PasteboardType] = [
            .png,
            .tiff,
            NSPasteboard.PasteboardType("public.jpeg"),
            NSPasteboard.PasteboardType("public.heic")
        ]
        if pb.availableType(from: imageTypes) != nil, let image = NSImage(pasteboard: pb) {
            if let filename = AttachmentManager.saveImage(image) {
                insertInlineImage(filename: filename)
                return
            }
        }

        // 3. Otherwise paste clean plain text / URLs (auto-styled into clickable sapphire links)
        pasteAsPlainText(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if extractDraggedImagePayload(from: sender.draggingPasteboard) != nil {
            return .copy
        }
        return super.draggingEntered(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let filenames = saveDraggedImages(from: sender.draggingPasteboard), !filenames.isEmpty {
            let dropPoint = convert(sender.draggingLocation, from: nil)
            let dropCharIndex = characterIndexForInsertion(at: dropPoint)
            setSelectedRange(NSRange(location: dropCharIndex, length: 0))
            for filename in filenames {
                insertInlineImage(filename: filename)
            }
            return true
        }
        return super.performDragOperation(sender)
    }

    private func extractDraggedImagePayload(from pb: NSPasteboard) -> Bool? {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           urls.contains(where: { AttachmentManager.isSupportedImageFileURL($0) }) {
            return true
        }
        if pb.availableType(from: [.png, .tiff]) != nil {
            return true
        }
        return nil
    }

    private func saveDraggedImages(from pb: NSPasteboard) -> [String]? {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
            let imageURLs = urls.filter { AttachmentManager.isSupportedImageFileURL($0) }
            if !imageURLs.isEmpty {
                return imageURLs.compactMap { AttachmentManager.saveImageFile(at: $0) }
            }
        }
        if pb.availableType(from: [.png, .tiff]) != nil,
           let image = NSImage(pasteboard: pb),
           let filename = AttachmentManager.saveImage(image) {
            return [filename]
        }
        return nil
    }

    func insertInlineImage(filename: String, altText: String = "image") {
        guard let storage = textStorage,
              let image = AttachmentManager.loadImage(named: filename) else { return }

        let sel = selectedRange()
        let nsText = string as NSString
        let needsLeadingNewline = sel.location > 0 && nsText.character(at: sel.location - 1) != 10

        let maxThumbWidth = availableImageWidth()
        lastThumbnailMaxWidth = maxThumbWidth
        let thumb = AttachmentManager.polaroidThumbnail(
            for: image,
            seedKey: filename,
            maxWidth: maxThumbWidth
        )
        let attachment = DeskNoteImageAttachment(filename: filename, altText: altText, thumbnail: thumb)

        let insertion = NSMutableAttributedString()
        if needsLeadingNewline {
            insertion.append(NSAttributedString(string: "\n"))
        }
        insertion.append(NSAttributedString(attachment: attachment))
        insertion.append(NSAttributedString(string: "\n"))

        if shouldChangeText(in: sel, replacementString: insertion.string) {
            storage.replaceCharacters(in: sel, with: insertion)
            setSelectedRange(NSRange(location: sel.location + insertion.length, length: 0))
            didChangeText()
        }
    }

    // MARK: - Tracking Areas, Cursor Rects & Styling

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        for item in cachedTodos {
            guard let rect = checkboxRect(for: item) else { continue }
            addCursorRect(rect.insetBy(dx: -4, dy: -3), cursor: .pointingHand)
        }
        for link in cachedLinks {
            for rect in linkRects(for: link) {
                let safeWidth = max(0, rect.width - 1.5)
                if safeWidth > 0 {
                    addCursorRect(
                        NSRect(x: rect.minX, y: rect.minY, width: safeWidth, height: rect.height),
                        cursor: .pointingHand
                    )
                }
            }
        }
        for rect in attachmentRects() {
            addCursorRect(rect, cursor: .pointingHand)
        }
    }

    override func didChangeText() {
        super.didChangeText()
        guard !hasMarkedText() else { return }
        restyleAndCache()
        onTextChange?(exportMarkdown())
    }

    override func setSelectedRange(
        _ charRange: NSRange,
        affinity: NSSelectionAffinity,
        stillSelecting stillSelectingFlag: Bool
    ) {
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelectingFlag)
        if !stillSelectingFlag && !isApplyingStyle && !hasMarkedText() {
            updateTypingAttributesForSelection()
        }
    }

    func restyleAndCache() {
        guard !isApplyingStyle, let storage = textStorage else { return }
        isApplyingStyle = true
        defer { isApplyingStyle = false }

        let savedSelection = selectedRange()
        MarkdownStyler.applyStyling(to: storage, fontStyle: fontStyle, prefersLightInk: prefersLightInk)

        let currentText = string
        cachedTodos = MarkdownStyler.parseTodos(in: currentText)
        cachedBullets = MarkdownStyler.parseBullets(in: currentText)
        cachedLinks = MarkdownStyler.parseLinks(in: currentText)

        let maxLen = (currentText as NSString).length
        let clampedLoc = min(savedSelection.location, maxLen)
        let clampedLen = min(savedSelection.length, maxLen - clampedLoc)
        super.setSelectedRange(NSRange(location: clampedLoc, length: clampedLen), affinity: .downstream, stillSelecting: false)

        updateTypingAttributesForSelection()
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    private func updateTypingAttributesForSelection() {
        guard let storage = textStorage else {
            typingAttributes = MarkdownStyler.defaultTypingAttributes(
                fontStyle: fontStyle,
                prefersLightInk: prefersLightInk
            )
            return
        }
        typingAttributes = MarkdownStyler.typingAttributes(
            at: selectedRange().location,
            in: storage,
            fontStyle: fontStyle,
            prefersLightInk: prefersLightInk
        )
    }

    // MARK: - Custom Drawing (Checkboxes, Bullets, Placeholder)

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        if (textStorage?.length ?? 0) == 0 && string.isEmpty {
            if !hasDrawing {
                drawPlaceholder()
            }
            return
        }

        drawTodoCheckboxes(in: dirtyRect)
        drawUnorderedBullets(in: dirtyRect)
    }

    private func drawPlaceholder() {
        let placeholder = "Write a note..." as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: bodyFont,
            .foregroundColor: MarkdownStyler.resolvedSyntaxInkColor(prefersLightInk: prefersLightInk),
            .paragraphStyle: MarkdownStyler.defaultParagraphStyle()
        ]
        let padding = textContainer?.lineFragmentPadding ?? 2
        let x = textContainerOrigin.x + padding
        let availableWidth = max(40, bounds.width - x - textContainerInset.width)
        let rect = NSRect(
            x: x,
            y: textContainerOrigin.y,
            width: availableWidth,
            height: MarkdownStyler.lineHeight
        )
        placeholder.draw(with: rect, options: [.usesLineFragmentOrigin], attributes: attrs)
    }

    private func drawTodoCheckboxes(in dirtyRect: NSRect) {
        guard !cachedTodos.isEmpty else { return }

        for item in cachedTodos {
            guard let boxRect = checkboxRect(for: item), boxRect.intersects(dirtyRect) else { continue }

            let path = NSBezierPath(roundedRect: boxRect, xRadius: 3.5, yRadius: 3.5)
            if item.isChecked {
                NSColor.controlAccentColor.setFill()
                path.fill()

                // Crisp checkmark inside checkbox
                let check = NSBezierPath()
                check.lineWidth = 1.6
                check.lineCapStyle = .round
                check.lineJoinStyle = .round
                check.move(to: NSPoint(x: boxRect.minX + boxRect.width * 0.23, y: boxRect.midY + 0.3))
                check.line(to: NSPoint(x: boxRect.minX + boxRect.width * 0.43, y: boxRect.maxY - boxRect.height * 0.25))
                check.line(to: NSPoint(x: boxRect.maxX - boxRect.width * 0.21, y: boxRect.minY + boxRect.height * 0.27))
                NSColor.white.setStroke()
                check.stroke()
            } else {
                MarkdownStyler.resolvedSecondaryInkColor(prefersLightInk: prefersLightInk)
                    .withAlphaComponent(prefersLightInk ? 0.85 : 0.72)
                    .setStroke()
                path.lineWidth = 1.25
                path.stroke()
            }
        }
    }

    private func drawUnorderedBullets(in dirtyRect: NSRect) {
        guard !cachedBullets.isEmpty else { return }

        for item in cachedBullets {
            guard let metrics = glyphMetrics(for: item.markerRange) else { continue }
            let dotSize: CGFloat = 4.4
            let opticalCenterY = metrics.baselineY - bodyFont.xHeight * 0.56
            let dotRect = NSRect(
                x: round((metrics.rect.minX + 2.5) * 2) / 2,
                y: round((opticalCenterY - dotSize / 2) * 2) / 2,
                width: dotSize,
                height: dotSize
            )
            guard dotRect.intersects(dirtyRect) else { continue }
            MarkdownStyler.resolvedSecondaryInkColor(prefersLightInk: prefersLightInk).setFill()
            NSBezierPath(ovalIn: dotRect).fill()
        }
    }

    private func checkboxRect(for item: MarkdownTodoItem) -> NSRect? {
        guard let metrics = glyphMetrics(for: item.checkboxVisualRange) else { return nil }
        let size: CGFloat = 13.5
        let opticalCenterY = metrics.baselineY - bodyFont.capHeight * 0.48
        let x = round((metrics.rect.minX + 2.0) * 2) / 2
        let y = round((opticalCenterY - size / 2) * 2) / 2
        return NSRect(x: x, y: y, width: size, height: size)
    }

    private func glyphMetrics(for charRange: NSRange) -> (rect: NSRect, baselineY: CGFloat)? {
        guard let layoutManager, let textContainer else { return nil }
        guard NSMaxRange(charRange) <= (string as NSString).length else { return nil }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: charRange, actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return nil }
        layoutManager.ensureLayout(forGlyphRange: glyphRange)

        var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
        rect.origin.x += textContainerOrigin.x
        rect.origin.y += textContainerOrigin.y

        let lineFragment = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)
        let glyphLocation = layoutManager.location(forGlyphAt: glyphRange.location)
        let baselineY = textContainerOrigin.y + lineFragment.minY + glyphLocation.y
        return (rect, baselineY)
    }

    func linkRects(for item: MarkdownLinkItem) -> [NSRect] {
        guard let layoutManager, let textContainer else { return [] }
        guard NSMaxRange(item.clickableRange) <= (string as NSString).length else { return [] }
        let glyphRange = layoutManager.glyphRange(forCharacterRange: item.clickableRange, actualCharacterRange: nil)
        guard glyphRange.length > 0 else { return [] }
        layoutManager.ensureLayout(forGlyphRange: glyphRange)

        var rects: [NSRect] = []
        layoutManager.enumerateEnclosingRects(
            forGlyphRange: glyphRange,
            withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
            in: textContainer
        ) { rect, _ in
            var shifted = rect
            shifted.origin.x += self.textContainerOrigin.x
            shifted.origin.y += self.textContainerOrigin.y
            rects.append(shifted)
        }
        return rects
    }

    private func attachmentRects() -> [NSRect] {
        guard let storage = textStorage, let layoutManager, let textContainer, storage.length > 0 else { return [] }
        var rects: [NSRect] = []
        let fullRange = NSRange(location: 0, length: storage.length)
        storage.enumerateAttribute(.attachment, in: fullRange, options: []) { value, range, _ in
            guard value is DeskNoteImageAttachment else { return }
            let glyphRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { return }
            layoutManager.ensureLayout(forGlyphRange: glyphRange)
            var rect = layoutManager.boundingRect(forGlyphRange: glyphRange, in: textContainer)
            rect.origin.x += textContainerOrigin.x
            rect.origin.y += textContainerOrigin.y
            rects.append(rect)
        }
        return rects
    }

    // MARK: - Mouse Interaction (Todo Checkboxes, Clickable Browser Links, Inline Images & Context Menu)

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let isOptionHeld = event.modifierFlags.contains(.option)
        if hitTodoItem(at: point) != nil
            || (!isOptionHeld && hitLinkItem(at: point) != nil)
            || (!isOptionHeld && hitImageAttachment(at: point) != nil) {
            NSCursor.pointingHand.set()
        } else {
            NSCursor.iBeam.set()
            super.mouseMoved(with: event)
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
        super.mouseExited(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let downPoint = convert(event.locationInWindow, from: nil)
        if let item = hitTodoItem(at: downPoint) {
            toggleTodoItem(item)
            return
        }

        let isOptionHeld = event.modifierFlags.contains(.option)
        let candidateLink = (!isOptionHeld && event.clickCount == 1) ? hitLinkItem(at: downPoint) : nil
        let candidateImage = (candidateLink == nil && !isOptionHeld && event.clickCount == 1)
            ? hitImageAttachment(at: downPoint)
            : nil

        super.mouseDown(with: event)

        let upPoint: NSPoint
        if let window {
            upPoint = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        } else {
            upPoint = downPoint
        }
        let distance = hypot(upPoint.x - downPoint.x, upPoint.y - downPoint.y)

        if let link = candidateLink, selectedRange().length == 0, distance <= 4.0, hitLinkItem(at: upPoint) == link {
            NSWorkspace.shared.open(link.url)
        } else if let imageAttachment = candidateImage, distance <= 4.0, hitImageAttachment(at: upPoint) === imageAttachment {
            NSWorkspace.shared.open(AttachmentManager.url(for: imageAttachment.filename))
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        let point = convert(event.locationInWindow, from: nil)
        if let link = hitLinkItem(at: point) {
            contextMenuLinkURL = link.url
            let openItem = NSMenuItem(title: "Open Link", action: #selector(openContextMenuLink(_:)), keyEquivalent: "")
            openItem.target = self
            let copyItem = NSMenuItem(title: "Copy Link", action: #selector(copyContextMenuLink(_:)), keyEquivalent: "")
            copyItem.target = self
            menu.insertItem(.separator(), at: 0)
            menu.insertItem(copyItem, at: 0)
            menu.insertItem(openItem, at: 0)
        } else {
            contextMenuLinkURL = nil
        }
        return menu
    }

    @objc private func openContextMenuLink(_ sender: Any?) {
        guard let url = contextMenuLinkURL else { return }
        NSWorkspace.shared.open(url)
    }

    @objc private func copyContextMenuLink(_ sender: Any?) {
        guard let url = contextMenuLinkURL else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(url.absoluteString, forType: .string)
    }

    private func hitTodoItem(at point: NSPoint) -> MarkdownTodoItem? {
        for item in cachedTodos {
            guard let rect = checkboxRect(for: item) else { continue }
            let hitRect = rect.insetBy(dx: -4, dy: -3)
            if hitRect.contains(point) {
                return item
            }
        }
        return nil
    }

    private func hitImageAttachment(at point: NSPoint) -> DeskNoteImageAttachment? {
        guard let storage = textStorage, let layoutManager, let textContainer, storage.length > 0 else { return nil }
        let containerPoint = NSPoint(
            x: point.x - textContainerOrigin.x,
            y: point.y - textContainerOrigin.y
        )
        guard containerPoint.x >= 0, containerPoint.y >= 0 else { return nil }

        var fraction: CGFloat = 0
        let glyphIndex = layoutManager.glyphIndex(
            for: containerPoint,
            in: textContainer,
            fractionOfDistanceThroughGlyph: &fraction
        )
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }
        let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
        guard charIndex < storage.length,
              let attachment = storage.attribute(.attachment, at: charIndex, effectiveRange: nil) as? DeskNoteImageAttachment else {
            return nil
        }

        let glyphRect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: textContainer)
        guard glyphRect.contains(containerPoint) else { return nil }
        return attachment
    }

    /// Surgical glyph-level link hit-test: excludes blank space past the final character of a URL
    /// (`point.x <= rect.maxX - 1.5`) so end-of-line clicks place the caret cleanly without opening the browser.
    func hitLinkItem(at point: NSPoint) -> MarkdownLinkItem? {
        guard let layoutManager, let textContainer else { return nil }

        let containerPoint = NSPoint(
            x: point.x - textContainerOrigin.x,
            y: point.y - textContainerOrigin.y
        )
        guard containerPoint.x >= 0, containerPoint.y >= 0 else { return nil }

        for link in cachedLinks {
            let rects = linkRects(for: link)
            let insideStrictRect = rects.contains { rect in
                point.x >= rect.minX
                    && point.x <= rect.maxX - 1.5
                    && point.y >= rect.minY
                    && point.y <= rect.maxY
            }
            guard insideStrictRect else { continue }

            var fraction: CGFloat = 0
            let glyphIndex = layoutManager.glyphIndex(
                for: containerPoint,
                in: textContainer,
                fractionOfDistanceThroughGlyph: &fraction
            )
            guard glyphIndex < layoutManager.numberOfGlyphs else { continue }

            let charIndex = layoutManager.characterIndexForGlyph(at: glyphIndex)
            guard NSLocationInRange(charIndex, link.clickableRange) else { continue }

            // Guard against clicking the trailing edge of the very last glyph to place the end-of-line caret.
            if charIndex == NSMaxRange(link.clickableRange) - 1 {
                let lastGlyphRect = layoutManager.boundingRect(
                    forGlyphRange: NSRange(location: glyphIndex, length: 1),
                    in: textContainer
                )
                if containerPoint.x > lastGlyphRect.maxX - 1.5 {
                    continue
                }
            }
            return link
        }
        return nil
    }

    private func toggleTodoItem(_ item: MarkdownTodoItem) {
        let replacement = MarkdownStyler.toggledCheckboxString(for: item)
        if shouldChangeText(in: item.bracketRange, replacementString: replacement) {
            textStorage?.replaceCharacters(in: item.bracketRange, with: replacement)
            didChangeText()
        }
    }

    // MARK: - Smart Editing (`【】 `/`[] ` Auto-Todo, Atomic Backspace, Arrow Navigation, Newline, Tab, Shortcuts)

    override func insertText(_ insertString: Any, replacementRange: NSRange) {
        super.insertText(insertString, replacementRange: replacementRange)

        guard !hasMarkedText(), selectedRange().length == 0 else { return }

        let insertedText: String
        if let str = insertString as? String {
            insertedText = str
        } else if let attr = insertString as? NSAttributedString {
            insertedText = attr.string
        } else {
            return
        }

        // Auto-convert `[] `, `[ ] `, `【】 `, `【 】 `, `［］ `, `［ ］ ` (including full-width space `　`) to live todo `- [ ] `
        guard insertedText.hasSuffix(" ") || insertedText.hasSuffix("\u{3000}") else { return }

        let sel = selectedRange()
        let nsText = string as NSString
        let lineRange = nsText.lineRange(for: sel)
        let contentRange = contentRangeWithoutNewline(lineRange, in: nsText)
        let lineText = nsText.substring(with: contentRange)
        let offsetInLine = sel.location - contentRange.location

        if let conversion = MarkdownStyler.todoAutoConvertReplacement(for: lineText, cursorOffsetInLine: offsetInLine) {
            let globalReplace = NSRange(
                location: contentRange.location + conversion.replaceRange.location,
                length: conversion.replaceRange.length
            )
            if shouldChangeText(in: globalReplace, replacementString: conversion.replacement) {
                textStorage?.replaceCharacters(in: globalReplace, with: conversion.replacement)
                setSelectedRange(
                    NSRange(location: globalReplace.location + (conversion.replacement as NSString).length, length: 0)
                )
                didChangeText()
            }
        }
    }

    override func deleteBackward(_ sender: Any?) {
        guard !hasMarkedText(), selectedRange().length == 0 else {
            super.deleteBackward(sender)
            return
        }

        let loc = selectedRange().location
        if let prefixRange = MarkdownStyler.atomicListPrefixRangeToDelete(in: string, cursorLocation: loc) {
            if shouldChangeText(in: prefixRange, replacementString: "") {
                textStorage?.replaceCharacters(in: prefixRange, with: "")
                setSelectedRange(NSRange(location: prefixRange.location, length: 0))
                didChangeText()
            }
            return
        }

        super.deleteBackward(sender)
    }

    override func moveLeft(_ sender: Any?) {
        guard !hasMarkedText(), selectedRange().length == 0 else {
            super.moveLeft(sender)
            return
        }

        let loc = selectedRange().location
        if let bounds = MarkdownStyler.todoHiddenPrefixBounds(forLineAt: loc, in: string),
           loc > bounds.markerStart && loc <= bounds.bodyStart {
            if bounds.markerStart > bounds.lineStart {
                setSelectedRange(NSRange(location: bounds.markerStart, length: 0))
            } else if bounds.lineStart > 0 {
                setSelectedRange(NSRange(location: bounds.lineStart - 1, length: 0))
            } else {
                setSelectedRange(NSRange(location: 0, length: 0))
            }
            return
        }

        super.moveLeft(sender)
    }

    override func moveRight(_ sender: Any?) {
        guard !hasMarkedText(), selectedRange().length == 0 else {
            super.moveRight(sender)
            return
        }

        let beforeLoc = selectedRange().location
        super.moveRight(sender)
        let afterLoc = selectedRange().location

        if afterLoc > beforeLoc,
           let bounds = MarkdownStyler.todoHiddenPrefixBounds(forLineAt: afterLoc, in: string),
           afterLoc >= bounds.markerStart && afterLoc < bounds.bodyStart {
            setSelectedRange(NSRange(location: bounds.bodyStart, length: 0))
        }
    }

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText() else {
            super.insertNewline(sender)
            return
        }

        let sel = selectedRange()
        guard sel.length == 0 else {
            super.insertNewline(sender)
            return
        }

        let nsText = string as NSString
        let lineRange = nsText.lineRange(for: sel)
        let lineContentRange = contentRangeWithoutNewline(lineRange, in: nsText)
        let lineText = nsText.substring(with: lineContentRange)
        let cursorOffsetInLine = max(0, sel.location - lineContentRange.location)

        let action = MarkdownStyler.newlineContinuation(for: lineText, cursorOffsetInLine: cursorOffsetInLine)
        switch action {
        case .normalNewline:
            super.insertNewline(sender)
        case .insertText(let insertion):
            if shouldChangeText(in: sel, replacementString: insertion) {
                textStorage?.replaceCharacters(in: sel, with: insertion)
                setSelectedRange(NSRange(location: sel.location + (insertion as NSString).length, length: 0))
                didChangeText()
            }
        case .clearCurrentLine:
            if shouldChangeText(in: lineContentRange, replacementString: "") {
                textStorage?.replaceCharacters(in: lineContentRange, with: "")
                setSelectedRange(NSRange(location: lineContentRange.location, length: 0))
                didChangeText()
            }
        }
    }

    override func insertTab(_ sender: Any?) {
        guard !hasMarkedText() else {
            super.insertTab(sender)
            return
        }

        let sel = selectedRange()
        let nsText = string as NSString
        let linesRange = nsText.lineRange(for: sel)
        let linesText = nsText.substring(with: linesRange)
        let firstTrimmed = linesText.components(separatedBy: .newlines).first?.trimmingCharacters(in: .whitespaces) ?? ""

        let isListLine = firstTrimmed.hasPrefix("- ")
            || firstTrimmed.hasPrefix("* ")
            || firstTrimmed.hasPrefix("+ ")
            || firstTrimmed.range(of: #"^\d+\.\s"#, options: .regularExpression) != nil

        if isListLine {
            let lineRanges = individualLineRanges(in: linesRange, nsText: nsText)
            var updated = ""
            for range in lineRanges {
                updated += "  " + nsText.substring(with: range)
            }
            if shouldChangeText(in: linesRange, replacementString: updated) {
                textStorage?.replaceCharacters(in: linesRange, with: updated)
                let addedTotal = lineRanges.count * 2
                let newSel = sel.length == 0
                    ? NSRange(location: sel.location + 2, length: 0)
                    : NSRange(location: sel.location + 2, length: sel.length + max(0, addedTotal - 2))
                setSelectedRange(newSel)
                didChangeText()
            }
            return
        }
        super.insertTab(sender)
    }

    override func insertBacktab(_ sender: Any?) {
        guard !hasMarkedText() else {
            super.insertBacktab(sender)
            return
        }

        let sel = selectedRange()
        let nsText = string as NSString
        let linesRange = nsText.lineRange(for: sel)
        let lineRanges = individualLineRanges(in: linesRange, nsText: nsText)

        var updated = ""
        var removedFirst = 0
        var removedTotal = 0

        for (index, range) in lineRanges.enumerated() {
            let line = nsText.substring(with: range)
            let removeCount: Int
            if line.hasPrefix("  ") {
                removeCount = 2
            } else if line.hasPrefix("\t") || line.hasPrefix(" ") {
                removeCount = 1
            } else {
                removeCount = 0
            }

            if index == 0 {
                removedFirst = removeCount
            }
            removedTotal += removeCount
            updated += String(line.dropFirst(removeCount))
        }

        guard removedTotal > 0 else { return }

        if shouldChangeText(in: linesRange, replacementString: updated) {
            textStorage?.replaceCharacters(in: linesRange, with: updated)
            let newLoc = max(linesRange.location, sel.location - removedFirst)
            let removedInsideSel = max(0, removedTotal - removedFirst)
            let newLen = max(0, sel.length - removedInsideSel)
            setSelectedRange(NSRange(location: newLoc, length: newLen))
            didChangeText()
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
        let isFocused = window?.firstResponder === self

        if flags == .command {
            switch key {
            case "c" where isFocused:
                copy(nil)
                return true
            case "v" where isFocused:
                paste(nil)
                return true
            case "x" where isFocused:
                cut(nil)
                return true
            case "a" where isFocused:
                selectAll(nil)
                return true
            case "z" where isFocused:
                undoManager?.undo()
                return true
            case "b" where isFocused:
                toggleInlineWrapper("**")
                return true
            case "i" where isFocused:
                toggleInlineWrapper("*")
                return true
            case "w":
                onRequestClose?()
                return true
            case "n":
                onRequestNewNote?()
                return true
            default:
                break
            }
        } else if flags == [.command, .shift], isFocused {
            switch key {
            case "z":
                undoManager?.redo()
                return true
            case "t":
                toggleTodoOnCurrentLine()
                return true
            default:
                break
            }
        } else if flags == [.command, .option, .shift], key == "v", isFocused {
            pasteAsPlainText(nil)
            return true
        }

        return super.performKeyEquivalent(with: event)
    }

    private func toggleInlineWrapper(_ wrapper: String) {
        guard !hasMarkedText() else { return }
        let result = MarkdownStyler.toggleInlineWrapper(wrapper, in: string, selection: selectedRange())
        if shouldChangeText(in: result.replacementRange, replacementString: result.replacement) {
            textStorage?.replaceCharacters(in: result.replacementRange, with: result.replacement)
            setSelectedRange(result.newSelection)
            didChangeText()
        }
    }

    private func toggleTodoOnCurrentLine() {
        guard !hasMarkedText() else { return }
        let sel = selectedRange()
        let nsText = string as NSString
        let lineRange = nsText.lineRange(for: sel)
        let contentRange = contentRangeWithoutNewline(lineRange, in: nsText)
        let lineText = nsText.substring(with: contentRange)
        let updated = MarkdownStyler.toggleTodoPrefix(for: lineText)

        if shouldChangeText(in: contentRange, replacementString: updated) {
            textStorage?.replaceCharacters(in: contentRange, with: updated)
            let updatedLen = (updated as NSString).length
            let delta = updatedLen - contentRange.length
            let preservedLoc = min(
                max(contentRange.location, sel.location + delta),
                contentRange.location + updatedLen
            )
            setSelectedRange(NSRange(location: preservedLoc, length: 0))
            didChangeText()
        }
    }

    private func individualLineRanges(in range: NSRange, nsText: NSString) -> [NSRange] {
        var ranges: [NSRange] = []
        var cursor = range.location
        let end = NSMaxRange(range)
        while cursor < end {
            let lr = nsText.lineRange(for: NSRange(location: cursor, length: 0))
            ranges.append(lr)
            cursor = NSMaxRange(lr)
        }
        if ranges.isEmpty {
            ranges.append(range)
        }
        return ranges
    }

    private func contentRangeWithoutNewline(_ lineRange: NSRange, in nsText: NSString) -> NSRange {
        var length = lineRange.length
        while length > 0 {
            let ch = nsText.character(at: lineRange.location + length - 1)
            if ch == 10 || ch == 13 {
                length -= 1
            } else {
                break
            }
        }
        return NSRange(location: lineRange.location, length: length)
    }
}
