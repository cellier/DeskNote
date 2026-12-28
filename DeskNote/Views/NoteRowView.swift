import AppKit
import SwiftUI

enum NoteCardFormatter {
    private static let markdownLinkRegex = try! NSRegularExpression(pattern: #"\[([^\]\n]+)\]\([^\)\s\n]+\)"#)
    private static let inlineCodeRegex = try! NSRegularExpression(pattern: #"`([^`\n]+)`"#)
    private static let boldItalicRegex = try! NSRegularExpression(pattern: #"\*\*\*([^\*\n]+)\*\*\*"#)
    private static let boldRegex = try! NSRegularExpression(pattern: #"\*\*([^\*\n]+)\*\*"#)
    private static let italicRegex = try! NSRegularExpression(pattern: #"(?<!\*)\*([^\*\n]+)\*(?!\*)"#)
    private static let strikeRegex = try! NSRegularExpression(pattern: #"~~([^~\n]+)~~"#)

    private static let sameYearDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "MMM d"
        return df
    }()

    private static let priorYearDateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "MMM d, yyyy"
        return df
    }()

    /// Concise, scannable relative timestamp (`Just now`, `5m ago`, `2h ago`, `Yesterday`, `Dec 26`, `Dec 26, 2025`).
    static func relativeTimestamp(
        for date: Date,
        relativeTo now: Date = Date(),
        calendar: Calendar = .current
    ) -> String {
        let elapsed = now.timeIntervalSince(date)
        if elapsed < 60 {
            return "Just now"
        }
        if elapsed < 3600 {
            let minutes = max(1, Int(elapsed / 60))
            return "\(minutes)m ago"
        }
        if calendar.isDate(date, inSameDayAs: now) {
            let hours = max(1, Int(elapsed / 3600))
            return "\(hours)h ago"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "Yesterday"
        }
        if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
            return sameYearDateFormatter.string(from: date)
        }
        return priorYearDateFormatter.string(from: date)
    }

    /// Extracts a clean multi-line body preview snippet beyond the note's first title line,
    /// stripping Markdown list/heading/inline markers and omitting raw `attachment://` tokens.
    static func bodyExcerpt(from content: String, maxLines: Int = 2) -> String? {
        let rawLines = content.components(separatedBy: .newlines)
        var skippedTitle = false
        var excerptLines: [String] = []

        for rawLine in rawLines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            let cleaned = cleanPreviewLine(trimmed)
            guard !cleaned.isEmpty else { continue }

            if !skippedTitle {
                skippedTitle = true
                continue
            }

            excerptLines.append(cleaned)
            if excerptLines.count >= maxLines {
                break
            }
        }

        guard !excerptLines.isEmpty else { return nil }
        return excerptLines.joined(separator: "\n")
    }

    static func firstAttachmentFilename(in content: String) -> String? {
        AttachmentManager.attachmentMatches(in: content).first?.filename
    }

    static func estimatedCardHeight(for note: Note) -> CGFloat {
        let excerpt = bodyExcerpt(from: note.content)
        let hasAttachment = firstAttachmentFilename(in: note.content) != nil

        if let excerpt {
            let isTwoLines = excerpt.contains("\n") || excerpt.count > 38
            if hasAttachment || isTwoLines {
                return 96
            }
            return 80
        }
        if hasAttachment {
            return 94
        }
        return 60
    }

    /// Computes a faithful proportional gallery card height matching the note's real physical paper aspect ratio,
    /// clamped gracefully to `0.68 ... 1.55` so tall, square, and wide/petite notes interlock naturally in a waterfall grid.
    static func thumbnailCardHeight(for note: Note, columnWidth: CGFloat) -> CGFloat {
        let aspectRatio: CGFloat
        if let frame = note.undockedFrame ?? note.frame {
            let paperW = max(120, CGFloat(frame.width) - PaperCanvasMetrics.sideInset * 2)
            let paperH = max(100, CGFloat(frame.height) - PaperCanvasMetrics.topInset - PaperCanvasMetrics.bottomInset)
            aspectRatio = paperH / paperW
        } else {
            let excerpt = bodyExcerpt(from: note.content, maxLines: 5)
            let hasAttachment = firstAttachmentFilename(in: note.content) != nil
            let hasDrawing = note.drawingFilename != nil
            if hasAttachment && excerpt != nil {
                aspectRatio = 1.24
            } else if hasAttachment || hasDrawing {
                aspectRatio = 1.05
            } else if let excerpt,
                      excerpt.count > 48 || excerpt.components(separatedBy: .newlines).count >= 3 {
                aspectRatio = 1.08
            } else if excerpt != nil {
                aspectRatio = 0.88
            } else {
                aspectRatio = 0.76
            }
        }
        let clampedRatio = min(1.55, max(0.68, aspectRatio))
        return round(columnWidth * clampedRatio)
    }

    private static func cleanPreviewLine(_ line: String) -> String {
        var text = line

        for match in AttachmentManager.attachmentMatches(in: text).reversed() {
            if let swiftRange = Range(match.range, in: text) {
                text.removeSubrange(swiftRange)
            }
        }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return "" }

        if let range = text.range(of: #"^#{1,6}\s+"#, options: .regularExpression) {
            text.removeSubrange(range)
        }
        if let range = text.range(of: #"^[-*+]\s+\[[ xX]\]\s*"#, options: .regularExpression) {
            text.removeSubrange(range)
        } else if let range = text.range(of: #"^[-*+]\s+"#, options: .regularExpression) {
            text.removeSubrange(range)
        } else if let range = text.range(of: #"^\d+\.\s+"#, options: .regularExpression) {
            text.removeSubrange(range)
        }

        text = replaceMatches(of: markdownLinkRegex, in: text, template: "$1")
        text = replaceMatches(of: inlineCodeRegex, in: text, template: "$1")
        text = replaceMatches(of: boldItalicRegex, in: text, template: "$1")
        text = replaceMatches(of: boldRegex, in: text, template: "$1")
        text = replaceMatches(of: italicRegex, in: text, template: "$1")
        text = replaceMatches(of: strikeRegex, in: text, template: "$1")

        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func replaceMatches(of regex: NSRegularExpression, in text: String, template: String) -> String {
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: template)
    }
}

// MARK: - Gallery Stationery Thumbnail Card

struct NoteRowView: View {
    let note: Note
    var cardHeight: CGFloat = NoteRowView.defaultCardHeight
    let isConfirmingDelete: Bool
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onRequestDelete: () -> Void
    let onConfirmDelete: () -> Void
    let onCancelDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    @State private var drawingPreview: NSImage?

    static let defaultCardHeight: CGFloat = 136
    static let topFastenerHeadroom: CGFloat = 13

    private let cardCornerRadius: CGFloat = 10

    private var shapeSeed: UInt64 {
        PaperShapeSeed.from(note.id)
    }

    private var isEmptyContent: Bool {
        note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var bodyExcerpt: String? {
        NoteCardFormatter.bodyExcerpt(from: note.content, maxLines: cardHeight >= 160 ? 6 : 4)
    }

    private var attachmentImage: NSImage? {
        guard let filename = NoteCardFormatter.firstAttachmentFilename(in: note.content) else {
            return nil
        }
        return AttachmentManager.loadImage(named: filename)
    }

    private var activeDrawingPreview: NSImage? {
        if let drawingPreview {
            return drawingPreview
        }
        guard let filename = note.drawingFilename else { return nil }
        return DrawingStorageManager.cachedPreview(named: filename)
    }

    private var primaryInk: Color {
        Color(nsColor: MarkdownStyler.resolvedInkColor(prefersLightInk: note.tint.prefersLightInk))
    }

    private var secondaryInk: Color {
        Color(nsColor: MarkdownStyler.resolvedSecondaryInkColor(prefersLightInk: note.tint.prefersLightInk))
    }

    private var timestampInk: Color {
        (colorScheme == .dark || note.tint.prefersLightInk)
            ? Color(red: 0.88, green: 0.86, blue: 0.82).opacity(0.62)
            : Color(red: 0.36, green: 0.32, blue: 0.28).opacity(0.58)
    }

    private var topContentPadding: CGFloat {
        switch note.paperStyle {
        case .perforated: 18
        case .scalloped, .deckle, .collage: 15
        case .stitched: 14
        default: 13
        }
    }

    private var leadingContentPadding: CGFloat {
        switch note.paperStyle {
        case .looseLeaf: 22
        case .spiral: 16
        case .stitched: 12
        case .ticket, .scalloped, .deckle, .collage: 11
        default: 10
        }
    }

    private var trailingContentPadding: CGFloat {
        switch note.paperStyle {
        case .stitched: 12
        case .ticket, .scalloped, .deckle, .collage: 11
        default: 10
        }
    }

    private var bottomContentPadding: CGFloat {
        switch note.paperStyle {
        case .tornBottom, .deckle, .scalloped, .collage: 11
        case .stitched, .ticket: 10
        default: 8
        }
    }

    private var displayTiltDegrees: Double {
        let baseTilt = note.restingTiltDegrees * 0.75
        if isHovering || isConfirmingDelete {
            return baseTilt * 0.25
        }
        return baseTilt
    }

    var body: some View {
        let dark = (colorScheme == .dark)
        let cardShape = PaperCardShape(style: note.paperStyle, cornerRadius: cardCornerRadius, seed: shapeSeed)
        let clipStyle = FillStyle(eoFill: cardShape.usesEvenOddFill)
        let stock = note.tint.paperStock(for: colorScheme)

        ZStack(alignment: .top) {
            // 1. Optional peeking second sheet for `.stacked` and `.collage` stationery
            if note.paperStyle == .stacked || note.paperStyle == .collage {
                RoundedRectangle(cornerRadius: note.paperStyle == .collage ? 5 : cardCornerRadius, style: .continuous)
                    .fill(note.paperStyle == .collage ? Color(red: 0.94, green: 0.91, blue: 0.85) : stock.bottomShade)
                    .overlay(
                        RoundedRectangle(cornerRadius: note.paperStyle == .collage ? 5 : cardCornerRadius, style: .continuous)
                            .stroke(stock.cutEdgeShade.opacity(dark ? 0.55 : 0.62), lineWidth: 0.6)
                    )
                    .frame(height: cardHeight)
                    .rotationEffect(.degrees(note.paperStyle == .collage ? -2.8 : 2.8), anchor: .center)
                    .offset(x: note.paperStyle == .collage ? -2.2 : 2.2, y: 2.2)
                    .shadow(color: Color.black.opacity(dark ? 0.34 : 0.10), radius: 2.2, x: 1, y: 1.8)
                    .allowsHitTesting(false)
            }

            // 2. Main tactile stationery card
            ZStack(alignment: .bottomTrailing) {
                Button(action: onSelect) {
                    ZStack(alignment: .topLeading) {
                        PaperSurfaceView(
                            tint: note.tint,
                            cornerRadius: cardCornerRadius,
                            paperStyle: note.paperStyle,
                            shapeSeed: shapeSeed,
                            showsPinDimple: note.fastener == .pin,
                            isPinnedOnTop: note.isPinned
                        )
                        .equatable()

                        MiniPaperPatternOverlay(
                            tint: note.tint,
                            pattern: note.paperPattern,
                            paperStyle: note.paperStyle,
                            cornerRadius: cardCornerRadius,
                            shapeSeed: shapeSeed
                        )

                        if let sketch = activeDrawingPreview {
                            Image(nsImage: sketch)
                                .resizable()
                                .aspectRatio(contentMode: .fit)
                                .padding(.top, topContentPadding + (isEmptyContent ? 4 : 22))
                                .padding(.leading, leadingContentPadding)
                                .padding(.trailing, trailingContentPadding)
                                .padding(.bottom, bottomContentPadding + 16)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                                .opacity(isEmptyContent ? 0.94 : 0.84)
                                .allowsHitTesting(false)
                        }

                        cardContent

                        if isHovering || isConfirmingDelete {
                            cardShape
                                .fill(
                                    dark
                                        ? Color.white.opacity(0.045)
                                        : Color.white.opacity(0.18),
                                    style: clipStyle
                                )
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: cardHeight)
                    .clipShape(cardShape, style: clipStyle)
                    .contentShape(cardShape)
                }
                .buttonStyle(.plain)

                if isHovering || isConfirmingDelete {
                    floatingHoverControls
                        .padding(.trailing, max(4, trailingContentPadding - 4))
                        .padding(.bottom, max(4, bottomContentPadding - 3))
                        .transition(.opacity.combined(with: .scale(scale: 0.90, anchor: .bottomTrailing)))
                }
            }
            .shadow(
                color: Color.black.opacity(
                    dark
                        ? (isHovering ? 0.46 : 0.30)
                        : (isHovering ? 0.16 : 0.09)
                ),
                radius: isHovering ? 8.0 : 3.6,
                x: isHovering ? 0.7 : 0.35,
                y: isHovering ? 4.5 : 1.9
            )
            .shadow(
                color: Color.black.opacity(dark ? 0.24 : 0.06),
                radius: 1.2,
                x: 0,
                y: 0.7
            )

            // 3. Miniature top fastener straddling the top edge of the card
            MiniFastenerView(
                fastener: note.fastener,
                tint: note.tint,
                isPinnedOnTop: note.isPinned
            )
            .scaleEffect(0.84, anchor: .top)
            .allowsHitTesting(false)
        }
        .padding(.top, Self.topFastenerHeadroom)
        .rotationEffect(.degrees(displayTiltDegrees), anchor: .center)
        .scaleEffect(isHovering ? 1.03 : 1.0, anchor: .center)
        .offset(y: isHovering ? -2.5 : 0)
        .animation(.spring(response: 0.26, dampingFraction: 0.74), value: isHovering)
        .animation(.spring(response: 0.24, dampingFraction: 0.78), value: isConfirmingDelete)
        .zIndex(isHovering || isConfirmingDelete ? 10 : 0)
        .onHover { hovering in
            isHovering = hovering
            if !hovering, isConfirmingDelete {
                onCancelDelete()
            }
        }
        .task(id: note.drawingFilename) {
            await loadDrawingPreviewIfNeeded()
        }
    }

    private var cardContent: some View {
        let excerptLineLimit: Int = {
            if cardHeight >= 170 { return attachmentImage != nil ? 4 : 7 }
            if cardHeight >= 132 { return attachmentImage != nil ? 3 : 4 }
            return 2
        }()

        return VStack(alignment: .leading, spacing: 4) {
            if !isEmptyContent || activeDrawingPreview == nil {
                Text(note.titleSummary)
                    .font(note.fontStyle.swiftUIFont(size: 11.2, weight: .semibold))
                    .foregroundStyle(isEmptyContent ? secondaryInk : primaryInk)
                    .lineLimit(bodyExcerpt == nil && attachmentImage == nil ? (cardHeight >= 120 ? 3 : 2) : 2)
                    .lineSpacing(1.1)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if bodyExcerpt != nil || attachmentImage != nil {
                if let image = attachmentImage, cardHeight >= 148, let excerpt = bodyExcerpt {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(excerpt)
                            .font(note.fontStyle.swiftUIFont(size: 9.6, weight: .regular))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(3)
                            .lineSpacing(1.3)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        MiniPolaroidThumbnail(image: image, photoWidth: 46, photoHeight: 36)
                    }
                } else {
                    HStack(alignment: .top, spacing: 5) {
                        if let excerpt = bodyExcerpt {
                            Text(excerpt)
                                .font(note.fontStyle.swiftUIFont(size: 9.6, weight: .regular))
                                .foregroundStyle(secondaryInk)
                                .lineLimit(excerptLineLimit)
                                .lineSpacing(1.3)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            Spacer(minLength: 0)
                        }

                        if let image = attachmentImage {
                            MiniPolaroidThumbnail(image: image, photoWidth: 36, photoHeight: 30)
                        }
                    }
                }
            }

            Spacer(minLength: 0)

            HStack(alignment: .center, spacing: 4) {
                Text(NoteCardFormatter.relativeTimestamp(for: note.updatedAt))
                    .font(.system(size: 8.8, weight: .regular))
                    .foregroundStyle(timestampInk)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if note.isPinned && !isHovering && !isConfirmingDelete {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(Color.accentColor.opacity(0.82))
                        .help("Pinned to desktop")
                }
            }
            .opacity(isConfirmingDelete ? 0 : 1)
        }
        .padding(.top, topContentPadding)
        .padding(.leading, leadingContentPadding)
        .padding(.trailing, trailingContentPadding)
        .padding(.bottom, bottomContentPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var floatingHoverControls: some View {
        GlassEffectContainer(spacing: 4) {
            if isConfirmingDelete {
                HStack(spacing: 3) {
                    Button(action: onConfirmDelete) {
                        HStack(spacing: 2.5) {
                            Image(systemName: "trash.fill")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text("Delete")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 7)
                        .frame(height: 22)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(.red).interactive(), in: .capsule)
                    .help("Confirm delete")

                    Button(action: onCancelDelete) {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.82))
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("Cancel")
                }
            } else {
                HStack(spacing: 4) {
                    Button(action: onTogglePin) {
                        Image(systemName: note.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(note.isPinned ? Color.accentColor : .primary.opacity(0.82))
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help(note.isPinned ? "Hide from desktop" : "Pin to desktop")

                    Button(action: onRequestDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.82))
                            .frame(width: 22, height: 22)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("Delete note")
                }
            }
        }
    }

    private func loadDrawingPreviewIfNeeded() async {
        guard let filename = note.drawingFilename else {
            drawingPreview = nil
            return
        }
        if let cached = DrawingStorageManager.cachedPreview(named: filename) {
            drawingPreview = cached
            return
        }
        let rendered = await DrawingStorageManager.loadAndRenderPreview(
            named: filename,
            targetSize: CGSize(width: 240, height: 180)
        )
        if !Task.isCancelled {
            drawingPreview = rendered
        }
    }
}

// MARK: - Miniature Polaroid Attachment Frame

private struct MiniPolaroidThumbnail: View {
    let image: NSImage
    var photoWidth: CGFloat = 38
    var photoHeight: CGFloat = 32

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)

        VStack(spacing: 0) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: photoWidth, height: photoHeight)
                .clipped()
                .overlay(
                    Rectangle()
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                )
        }
        .padding(.top, 2.5)
        .padding(.horizontal, 2.5)
        .padding(.bottom, 6)
        .background(
            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                .fill(dark ? Color(red: 0.94, green: 0.93, blue: 0.90) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                .strokeBorder(Color.black.opacity(dark ? 0.28 : 0.09), lineWidth: 0.5)
        )
        .shadow(
            color: Color.black.opacity(dark ? 0.36 : 0.14),
            radius: 2.2,
            x: 0.4,
            y: 1.2
        )
        .rotationEffect(.degrees(-2.6))
        .padding(.top, 1)
        .padding(.trailing, 1)
    }
}

// MARK: - Miniature Stationery Fasteners (All 9 Fasteners)

private struct MiniFastenerView: View {
    let fastener: NoteFastener
    let tint: NoteTint
    let isPinnedOnTop: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        switch fastener {
        case .pin:
            miniPushPin
        case .clearTape:
            miniClearTape
        case .washiTape:
            miniWashiTape
        case .patternedTape:
            miniPatternedTape
        case .cornerTape:
            miniCornerTape
        case .paperclip:
            miniPaperclip
        case .binderClip:
            miniBinderClip
        case .bulldogClip:
            miniBulldogClip
        case .safetyPin:
            miniSafetyPin
        }
    }

    private var miniPushPin: some View {
        let pal = tint.pinPalette
        let dark = (colorScheme == .dark)

        return ZStack {
            Circle()
                .fill(Color.black.opacity(dark ? 0.52 : 0.24))
                .frame(width: 13.5, height: 13.5)
                .offset(x: 1.2, y: 2.6)
                .blur(radius: 1.8)

            Circle()
                .fill(
                    LinearGradient(
                        colors: [pal.reflected, pal.deepShadow],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 13.5, height: 13.5)

            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: pal.softboxTint, location: 0.0),
                            .init(color: pal.highlight, location: 0.28),
                            .init(color: pal.midtone, location: 0.68),
                            .init(color: pal.deepShadow, location: 1.0)
                        ],
                        center: UnitPoint(x: 0.34, y: 0.28),
                        startRadius: 0.5,
                        endRadius: 8.0
                    )
                )
                .frame(width: 12.0, height: 12.0)

            Ellipse()
                .fill(Color.white.opacity(0.75))
                .frame(width: 3.8, height: 2.3)
                .rotationEffect(.degrees(-28))
                .offset(x: -2.0, y: -2.4)
        }
        .offset(y: -4.5)
    }

    private var miniClearTape: some View {
        let dark = (colorScheme == .dark)
        let strip = MiniSerratedTapeShape(teethCount: 4, toothDepth: 1.3)

        return ZStack {
            strip
                .fill(Color.black.opacity(dark ? 0.24 : 0.09))
                .frame(width: 44, height: 13)
                .offset(x: 0.6, y: 1.3)
                .blur(radius: 1.1)

            ZStack {
                strip
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: Color.white.opacity(dark ? 0.26 : 0.58), location: 0.0),
                                .init(color: Color(red: 0.96, green: 0.95, blue: 0.90).opacity(dark ? 0.18 : 0.42), location: 0.5),
                                .init(color: Color.white.opacity(dark ? 0.24 : 0.54), location: 1.0)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )

                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.20),
                        .init(color: Color.white.opacity(dark ? 0.28 : 0.58), location: 0.38),
                        .init(color: .clear, location: 0.56)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(strip)

                strip
                    .stroke(Color.white.opacity(dark ? 0.38 : 0.78), lineWidth: 0.55)
            }
            .frame(width: 44, height: 13)
        }
        .rotationEffect(.degrees(-2.2))
        .offset(y: -6.2)
    }

    private var miniWashiTape: some View {
        let dark = (colorScheme == .dark)
        let pal = miniWashiPalette
        let strip = MiniTornWashiShape()

        return ZStack {
            strip
                .fill(Color.black.opacity(dark ? 0.34 : 0.13))
                .frame(width: 46, height: 13.5)
                .offset(x: 0.7, y: 1.5)
                .blur(radius: 1.2)

            ZStack {
                strip
                    .fill(
                        LinearGradient(
                            colors: [pal.base, pal.shade],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                if pal.showsGoldDots {
                    Canvas { context, _ in
                        let gold = Color(red: 0.76, green: 0.58, blue: 0.24).opacity(0.82)
                        for (x, y) in [(10.0, 4.5), (20.0, 8.8), (30.0, 4.2), (37.5, 8.4)] {
                            context.fill(
                                Path(ellipseIn: CGRect(x: x - 1.1, y: y - 1.1, width: 2.2, height: 2.2)),
                                with: .color(gold)
                            )
                        }
                    }
                    .clipShape(strip)
                }

                strip
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.35), Color.black.opacity(0.14)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
            }
            .frame(width: 46, height: 13.5)
        }
        .rotationEffect(.degrees(-1.6))
        .offset(y: -6.5)
    }

    private var miniWashiPalette: (base: Color, shade: Color, showsGoldDots: Bool) {
        switch tint {
        case .neutral:
            return (Color(red: 0.86, green: 0.38, blue: 0.23), Color(red: 0.72, green: 0.27, blue: 0.15), false)
        case .warm:
            return (Color(red: 0.84, green: 0.67, blue: 0.44), Color(red: 0.71, green: 0.53, blue: 0.32), false)
        case .butter:
            return (Color(red: 0.91, green: 0.45, blue: 0.35), Color(red: 0.77, green: 0.33, blue: 0.24), false)
        case .apricot:
            return (Color(red: 0.85, green: 0.32, blue: 0.30), Color(red: 0.70, green: 0.22, blue: 0.20), false)
        case .terracotta:
            return (Color(red: 0.90, green: 0.84, blue: 0.74), Color(red: 0.78, green: 0.71, blue: 0.60), true)
        case .blush:
            return (Color(red: 0.89, green: 0.28, blue: 0.32), Color(red: 0.74, green: 0.19, blue: 0.23), false)
        case .lavender:
            return (Color(red: 0.93, green: 0.90, blue: 0.83), Color(red: 0.82, green: 0.78, blue: 0.70), true)
        case .sky:
            return (Color(red: 0.35, green: 0.52, blue: 0.69), Color(red: 0.25, green: 0.40, blue: 0.56), false)
        case .cobalt:
            return (Color(red: 0.89, green: 0.84, blue: 0.73), Color(red: 0.77, green: 0.71, blue: 0.60), true)
        case .mint:
            return (Color(red: 0.34, green: 0.60, blue: 0.52), Color(red: 0.24, green: 0.48, blue: 0.41), false)
        case .sage:
            return (Color(red: 0.83, green: 0.77, blue: 0.66), Color(red: 0.71, green: 0.64, blue: 0.53), false)
        case .sand:
            return (Color(red: 0.79, green: 0.44, blue: 0.31), Color(red: 0.65, green: 0.32, blue: 0.21), false)
        case .charcoal:
            return (Color(red: 0.85, green: 0.78, blue: 0.64), Color(red: 0.72, green: 0.64, blue: 0.50), true)
        case .midnight:
            return (Color(red: 0.82, green: 0.76, blue: 0.60), Color(red: 0.68, green: 0.61, blue: 0.46), true)
        case .espresso:
            return (Color(red: 0.88, green: 0.78, blue: 0.64), Color(red: 0.75, green: 0.64, blue: 0.50), false)
        case .forest:
            return (Color(red: 0.86, green: 0.80, blue: 0.66), Color(red: 0.72, green: 0.66, blue: 0.52), true)
        case .burgundy:
            return (Color(red: 0.90, green: 0.78, blue: 0.72), Color(red: 0.78, green: 0.64, blue: 0.58), true)
        case .plum:
            return (Color(red: 0.86, green: 0.78, blue: 0.88), Color(red: 0.73, green: 0.64, blue: 0.76), true)
        }
    }

    private enum MiniPatternMotif {
        case gingham
        case polkaDots
        case daisies
        case stripes
        case hearts
    }

    private var miniPatternedTapeSpec: (bg: Color, accent: Color, secondary: Color, motif: MiniPatternMotif) {
        switch tint {
        case .neutral:
            return (Color(red: 0.98, green: 0.95, blue: 0.91), Color(red: 0.90, green: 0.48, blue: 0.46), Color(red: 0.96, green: 0.80, blue: 0.42), .daisies)
        case .warm:
            return (Color(red: 0.99, green: 0.95, blue: 0.86), Color(red: 0.88, green: 0.56, blue: 0.38), Color(red: 0.95, green: 0.78, blue: 0.56), .gingham)
        case .butter:
            return (Color(red: 0.99, green: 0.96, blue: 0.85), Color(red: 0.95, green: 0.68, blue: 0.26), Color(red: 0.94, green: 0.48, blue: 0.42), .polkaDots)
        case .apricot:
            return (Color(red: 0.99, green: 0.93, blue: 0.89), Color(red: 0.92, green: 0.50, blue: 0.42), Color(red: 0.98, green: 0.78, blue: 0.64), .stripes)
        case .terracotta:
            return (Color(red: 0.97, green: 0.93, blue: 0.88), Color(red: 0.82, green: 0.42, blue: 0.34), Color(red: 0.92, green: 0.74, blue: 0.58), .daisies)
        case .blush:
            return (Color(red: 0.99, green: 0.92, blue: 0.94), Color(red: 0.91, green: 0.44, blue: 0.55), Color(red: 0.96, green: 0.70, blue: 0.76), .hearts)
        case .lavender:
            return (Color(red: 0.95, green: 0.93, blue: 0.99), Color(red: 0.62, green: 0.50, blue: 0.84), Color(red: 0.88, green: 0.72, blue: 0.94), .polkaDots)
        case .sky:
            return (Color(red: 0.92, green: 0.96, blue: 0.99), Color(red: 0.42, green: 0.66, blue: 0.88), Color(red: 0.74, green: 0.86, blue: 0.96), .gingham)
        case .cobalt:
            return (Color(red: 0.93, green: 0.94, blue: 0.98), Color(red: 0.36, green: 0.48, blue: 0.78), Color(red: 0.86, green: 0.74, blue: 0.42), .stripes)
        case .mint:
            return (Color(red: 0.91, green: 0.98, blue: 0.95), Color(red: 0.34, green: 0.72, blue: 0.60), Color(red: 0.96, green: 0.78, blue: 0.46), .daisies)
        case .sage:
            return (Color(red: 0.93, green: 0.96, blue: 0.93), Color(red: 0.44, green: 0.65, blue: 0.50), Color(red: 0.82, green: 0.88, blue: 0.76), .gingham)
        case .sand:
            return (Color(red: 0.96, green: 0.94, blue: 0.90), Color(red: 0.76, green: 0.52, blue: 0.40), Color(red: 0.90, green: 0.76, blue: 0.62), .polkaDots)
        case .charcoal:
            return (Color(red: 0.94, green: 0.91, blue: 0.85), Color(red: 0.76, green: 0.60, blue: 0.34), Color(red: 0.42, green: 0.40, blue: 0.38), .gingham)
        case .midnight:
            return (Color(red: 0.90, green: 0.93, blue: 0.98), Color(red: 0.34, green: 0.46, blue: 0.74), Color(red: 0.86, green: 0.72, blue: 0.38), .polkaDots)
        case .espresso:
            return (Color(red: 0.95, green: 0.90, blue: 0.84), Color(red: 0.66, green: 0.44, blue: 0.30), Color(red: 0.86, green: 0.68, blue: 0.48), .gingham)
        case .forest:
            return (Color(red: 0.92, green: 0.95, blue: 0.91), Color(red: 0.32, green: 0.56, blue: 0.42), Color(red: 0.88, green: 0.74, blue: 0.40), .daisies)
        case .burgundy:
            return (Color(red: 0.97, green: 0.91, blue: 0.92), Color(red: 0.76, green: 0.30, blue: 0.38), Color(red: 0.90, green: 0.72, blue: 0.56), .hearts)
        case .plum:
            return (Color(red: 0.94, green: 0.91, blue: 0.97), Color(red: 0.58, green: 0.40, blue: 0.76), Color(red: 0.88, green: 0.72, blue: 0.52), .stripes)
        }
    }

    private var miniPatternedTape: some View {
        let dark = (colorScheme == .dark)
        let spec = miniPatternedTapeSpec
        let strip = MiniTornWashiShape()

        return ZStack {
            strip
                .fill(Color.black.opacity(dark ? 0.34 : 0.13))
                .frame(width: 48, height: 14)
                .offset(x: 0.7, y: 1.5)
                .blur(radius: 1.2)

            ZStack {
                strip.fill(spec.bg)

                Canvas { context, size in
                    switch spec.motif {
                    case .gingham:
                        let step: CGFloat = 5.5
                        var x: CGFloat = 0
                        while x < size.width {
                            context.fill(Path(CGRect(x: x, y: 0, width: step * 0.5, height: size.height)), with: .color(spec.accent.opacity(0.28)))
                            x += step
                        }
                        var y: CGFloat = 0
                        while y < size.height {
                            context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: step * 0.5)), with: .color(spec.accent.opacity(0.28)))
                            y += step
                        }

                    case .polkaDots:
                        let centers: [(CGFloat, CGFloat, Bool)] = [
                            (7, 4.2, true), (15, 9.8, false), (23, 4.2, true),
                            (31, 9.8, false), (39, 4.2, true), (43, 10.2, false)
                        ]
                        for (cx, cy, primary) in centers {
                            let r: CGFloat = primary ? 1.8 : 1.5
                            context.fill(
                                Path(ellipseIn: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2)),
                                with: .color((primary ? spec.accent : spec.secondary).opacity(0.85))
                            )
                        }

                    case .daisies:
                        for (cx, cy) in [(9.5, 7.0), (24.0, 6.6), (38.5, 7.2)] {
                            for p in 0..<5 {
                                let angle = CGFloat(p) * (.pi * 2 / 5) - .pi / 2
                                let px = cx + cos(angle) * 2.1
                                let py = cy + sin(angle) * 2.1
                                context.fill(
                                    Path(ellipseIn: CGRect(x: px - 1.25, y: py - 1.25, width: 2.5, height: 2.5)),
                                    with: .color(spec.accent.opacity(0.82))
                                )
                            }
                            context.fill(
                                Path(ellipseIn: CGRect(x: cx - 1.2, y: cy - 1.2, width: 2.4, height: 2.4)),
                                with: .color(spec.secondary)
                            )
                        }

                    case .stripes:
                        var path = Path()
                        var x: CGFloat = -size.height
                        while x < size.width + size.height {
                            path.move(to: CGPoint(x: x, y: size.height))
                            path.addLine(to: CGPoint(x: x + size.height, y: 0))
                            x += 6.5
                        }
                        context.stroke(path, with: .color(spec.accent.opacity(0.46)), lineWidth: 2.2)

                    case .hearts:
                        for (cx, cy, primary) in [(9.0, 6.8, true), (19.0, 7.4, false), (29.0, 6.6, true), (39.0, 7.4, false)] {
                            var heart = Path()
                            heart.move(to: CGPoint(x: cx, y: cy + 2.4))
                            heart.addCurve(
                                to: CGPoint(x: cx - 2.6, y: cy - 0.8),
                                control1: CGPoint(x: cx - 1.6, y: cy + 1.4),
                                control2: CGPoint(x: cx - 2.8, y: cy + 0.2)
                            )
                            heart.addArc(center: CGPoint(x: cx - 1.3, y: cy - 0.8), radius: 1.3, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                            heart.addArc(center: CGPoint(x: cx + 1.3, y: cy - 0.8), radius: 1.3, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: false)
                            heart.addCurve(
                                to: CGPoint(x: cx, y: cy + 2.4),
                                control1: CGPoint(x: cx + 2.8, y: cy + 0.2),
                                control2: CGPoint(x: cx + 1.6, y: cy + 1.4)
                            )
                            context.fill(heart, with: .color((primary ? spec.accent : spec.secondary).opacity(0.88)))
                        }
                    }
                }
                .clipShape(strip)

                strip
                    .stroke(
                        LinearGradient(
                            colors: [Color.white.opacity(0.45), Color.black.opacity(0.14)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
            }
            .frame(width: 48, height: 14)
        }
        .rotationEffect(.degrees(-1.6))
        .offset(y: -6.8)
    }

    private var miniPaperclip: some View {
        let dark = (colorScheme == .dark)
        let wire: (highlight: Color, mid: Color, shadow: Color) = {
            switch tint.pinPalette.metalFinish {
            case .satinBrass:
                return (Color(red: 0.96, green: 0.88, blue: 0.64), Color(red: 0.78, green: 0.64, blue: 0.36), Color(red: 0.46, green: 0.36, blue: 0.18))
            case .brushedTitanium:
                return (Color(red: 0.96, green: 0.97, blue: 0.99), Color(red: 0.74, green: 0.77, blue: 0.82), Color(red: 0.42, green: 0.45, blue: 0.50))
            case .roseBronze:
                return (Color(red: 0.96, green: 0.83, blue: 0.78), Color(red: 0.79, green: 0.58, blue: 0.52), Color(red: 0.48, green: 0.32, blue: 0.28))
            }
        }()

        return ZStack {
            MiniPaperclipWireShape()
                .stroke(
                    Color.black.opacity(dark ? 0.38 : 0.20),
                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                )
                .offset(x: 1.0, y: 1.3)
                .blur(radius: 1.0)

            MiniPaperclipWireShape()
                .stroke(
                    LinearGradient(
                        colors: [wire.highlight, wire.mid, wire.shadow, wire.highlight],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
                )

            MiniPaperclipWireShape()
                .stroke(
                    wire.highlight.opacity(0.75),
                    style: StrokeStyle(lineWidth: 0.6, lineCap: .round, lineJoin: .round)
                )
                .offset(x: -0.25, y: -0.25)
        }
        .frame(width: 15, height: 28)
        .rotationEffect(.degrees(7.0))
        .offset(y: -11.5)
    }

    private var miniBinderClip: some View {
        let dark = (colorScheme == .dark)
        let pal: (jawLight: Color, jawMid: Color, jawDark: Color, wireLight: Color, wireMid: Color) = {
            switch tint.pinPalette.metalFinish {
            case .satinBrass:
                return (
                    Color(red: 0.91, green: 0.80, blue: 0.54),
                    Color(red: 0.73, green: 0.60, blue: 0.34),
                    Color(red: 0.44, green: 0.34, blue: 0.16),
                    Color(red: 0.94, green: 0.85, blue: 0.60),
                    Color(red: 0.72, green: 0.60, blue: 0.34)
                )
            case .brushedTitanium:
                return (
                    Color(red: 0.30, green: 0.31, blue: 0.34),
                    Color(red: 0.17, green: 0.18, blue: 0.20),
                    Color(red: 0.08, green: 0.09, blue: 0.10),
                    Color(red: 0.94, green: 0.95, blue: 0.98),
                    Color(red: 0.68, green: 0.71, blue: 0.76)
                )
            case .roseBronze:
                return (
                    Color(red: 0.90, green: 0.73, blue: 0.68),
                    Color(red: 0.73, green: 0.52, blue: 0.46),
                    Color(red: 0.44, green: 0.29, blue: 0.25),
                    Color(red: 0.95, green: 0.82, blue: 0.77),
                    Color(red: 0.74, green: 0.54, blue: 0.48)
                )
            }
        }()

        return ZStack(alignment: .top) {
            MiniBinderHandleShape()
                .stroke(
                    LinearGradient(
                        colors: [pal.wireLight, pal.wireMid, pal.wireLight],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round)
                )
                .frame(width: 15, height: 14)
                .offset(y: -14.5)

            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.black.opacity(dark ? 0.42 : 0.22))
                .frame(width: 22, height: 10.5)
                .offset(x: 0.8, y: -1.5)
                .blur(radius: 1.4)

            ZStack {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(
                        LinearGradient(
                            stops: [
                                .init(color: pal.jawDark, location: 0.0),
                                .init(color: pal.jawLight, location: 0.30),
                                .init(color: pal.jawMid, location: 0.68),
                                .init(color: pal.jawDark, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )

                Capsule()
                    .fill(Color.white.opacity(0.32))
                    .frame(width: 18, height: 1.1)
                    .offset(y: -2.4)

                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(pal.jawLight.opacity(0.85))
                    .frame(width: 21, height: 2.0)
                    .offset(y: 4.0)
            }
            .frame(width: 22, height: 11.5)
            .offset(y: -3.5)
        }
    }

    private var miniCornerTape: some View {
        let dark = (colorScheme == .dark)
        let strip = MiniSerratedTapeShape(teethCount: 3, toothDepth: 1.0)

        return HStack {
            strip
                .fill(Color.white.opacity(dark ? 0.28 : 0.56))
                .overlay(strip.stroke(Color.white.opacity(dark ? 0.38 : 0.76), lineWidth: 0.5))
                .frame(width: 28, height: 9.5)
                .rotationEffect(.degrees(-34))
                .offset(x: -5, y: 1)

            Spacer(minLength: 0)

            strip
                .fill(Color.white.opacity(dark ? 0.28 : 0.56))
                .overlay(strip.stroke(Color.white.opacity(dark ? 0.38 : 0.76), lineWidth: 0.5))
                .frame(width: 28, height: 9.5)
                .rotationEffect(.degrees(34))
                .offset(x: 5, y: 1)
        }
        .padding(.horizontal, 4)
    }

    private var miniBulldogClip: some View {
        let dark = (colorScheme == .dark)
        let pal = tint.pinPalette

        return ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(Color.black.opacity(dark ? 0.45 : 0.22))
                .frame(width: 26, height: 12)
                .offset(x: 0.8, y: -1.0)
                .blur(radius: 1.5)

            ZStack {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [pal.highlight, pal.midtone, pal.deepShadow],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .frame(width: 15, height: 13)

                Circle()
                    .fill(Color.black.opacity(dark ? 0.55 : 0.25))
                    .frame(width: 5.5, height: 5.5)
                    .offset(y: -1.5)
            }
            .offset(y: -13.5)

            RoundedRectangle(cornerRadius: 2.2, style: .continuous)
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: pal.deepShadow, location: 0.0),
                            .init(color: pal.highlight, location: 0.35),
                            .init(color: pal.midtone, location: 0.78),
                            .init(color: pal.deepShadow, location: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    Capsule()
                        .fill(Color.white.opacity(0.32))
                        .frame(width: 21, height: 1.2)
                        .offset(y: -2.0)
                )
                .frame(width: 26, height: 11.5)
                .offset(y: -3.5)
        }
    }

    private var miniSafetyPin: some View {
        let dark = (colorScheme == .dark)
        let metalLight: Color = {
            switch tint.pinPalette.metalFinish {
            case .satinBrass: Color(red: 0.96, green: 0.88, blue: 0.62)
            case .brushedTitanium: Color(red: 0.94, green: 0.96, blue: 0.99)
            case .roseBronze: Color(red: 0.96, green: 0.82, blue: 0.76)
            }
        }()
        let metalDark: Color = {
            switch tint.pinPalette.metalFinish {
            case .satinBrass: Color(red: 0.62, green: 0.48, blue: 0.24)
            case .brushedTitanium: Color(red: 0.54, green: 0.58, blue: 0.64)
            case .roseBronze: Color(red: 0.64, green: 0.44, blue: 0.38)
            }
        }()

        return ZStack {
            Capsule()
                .stroke(
                    Color.black.opacity(dark ? 0.36 : 0.18),
                    lineWidth: 1.8
                )
                .frame(width: 28, height: 7.5)
                .offset(x: 0.8, y: 1.4)
                .blur(radius: 0.9)

            Capsule()
                .stroke(
                    LinearGradient(
                        colors: [metalLight, metalDark, metalLight],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.6
                )
                .frame(width: 28, height: 7.5)

            Circle()
                .stroke(metalLight, lineWidth: 1.4)
                .frame(width: 5.5, height: 5.5)
                .offset(x: -13.5)

            Capsule()
                .fill(
                    LinearGradient(
                        colors: [metalLight, metalDark],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .frame(width: 7.5, height: 6.5)
                .offset(x: 12.5)
        }
        .rotationEffect(.degrees(-14))
        .offset(y: -3.0)
    }
}

private struct MiniSerratedTapeShape: Shape {
    let teethCount: Int
    let toothDepth: CGFloat

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let step = rect.height / CGFloat(teethCount)
        p.move(to: CGPoint(x: rect.minX + toothDepth, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX - toothDepth, y: rect.minY))
        for i in 0..<teethCount {
            let yMid = rect.minY + (CGFloat(i) + 0.5) * step
            let yEnd = rect.minY + CGFloat(i + 1) * step
            p.addLine(to: CGPoint(x: rect.maxX, y: yMid))
            p.addLine(to: CGPoint(x: rect.maxX - toothDepth, y: yEnd))
        }
        p.addLine(to: CGPoint(x: rect.minX + toothDepth, y: rect.maxY))
        for i in stride(from: teethCount - 1, through: 0, by: -1) {
            let yMid = rect.minY + (CGFloat(i) + 0.5) * step
            let yStart = rect.minY + CGFloat(i) * step
            p.addLine(to: CGPoint(x: rect.minX, y: yMid))
            p.addLine(to: CGPoint(x: rect.minX + toothDepth, y: yStart))
        }
        p.closeSubpath()
        return p
    }
}

private struct MiniTornWashiShape: Shape {
    func path(in rect: CGRect) -> Path {
        let rightOffsets: [CGFloat] = [0.0, -1.2, -0.3, -1.6, -0.7, -1.3, 0.0]
        let leftOffsets: [CGFloat] = [0.0, 1.0, 0.2, 1.5, 0.6, 1.2, 0.0]
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + leftOffsets[0], y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX + rightOffsets[0], y: rect.minY))
        let count = rightOffsets.count - 1
        for i in 1...count {
            let t = CGFloat(i) / CGFloat(count)
            p.addLine(to: CGPoint(x: rect.maxX + rightOffsets[i], y: rect.minY + rect.height * t))
        }
        for i in stride(from: count, through: 0, by: -1) {
            let t = CGFloat(i) / CGFloat(count)
            p.addLine(to: CGPoint(x: rect.minX + leftOffsets[i], y: rect.minY + rect.height * t))
        }
        p.closeSubpath()
        return p
    }
}

private struct MiniPaperclipWireShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        p.move(to: CGPoint(x: w * 0.68, y: h * 0.58))
        p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.24))
        p.addArc(
            center: CGPoint(x: w * 0.50, y: h * 0.24),
            radius: w * 0.18,
            startAngle: .degrees(0),
            endAngle: .degrees(180),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.32, y: h * 0.78))
        p.addArc(
            center: CGPoint(x: w * 0.55, y: h * 0.78),
            radius: w * 0.23,
            startAngle: .degrees(180),
            endAngle: .degrees(0),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.18))
        p.addArc(
            center: CGPoint(x: w * 0.50, y: h * 0.18),
            radius: w * 0.28,
            startAngle: .degrees(0),
            endAngle: .degrees(180),
            clockwise: true
        )
        p.addLine(to: CGPoint(x: w * 0.22, y: h * 0.42))
        return p
    }
}

private struct MiniBinderHandleShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        let w = rect.width
        let h = rect.height
        p.move(to: CGPoint(x: w * 0.22, y: h * 0.96))
        p.addCurve(
            to: CGPoint(x: w * 0.36, y: h * 0.54),
            control1: CGPoint(x: w * 0.24, y: h * 0.72),
            control2: CGPoint(x: w * 0.34, y: h * 0.66)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.50, y: h * 0.08),
            control1: CGPoint(x: w * 0.14, y: h * 0.34),
            control2: CGPoint(x: w * 0.22, y: h * 0.08)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.64, y: h * 0.54),
            control1: CGPoint(x: w * 0.78, y: h * 0.08),
            control2: CGPoint(x: w * 0.86, y: h * 0.34)
        )
        p.addCurve(
            to: CGPoint(x: w * 0.78, y: h * 0.96),
            control1: CGPoint(x: w * 0.66, y: h * 0.66),
            control2: CGPoint(x: w * 0.76, y: h * 0.72)
        )
        return p
    }
}

// MARK: - Delicate Miniature Paper Pattern Overlay

private struct MiniPaperPatternOverlay: View {
    let tint: NoteTint
    let pattern: PaperPattern
    let paperStyle: PaperStyle
    let cornerRadius: CGFloat
    let shapeSeed: UInt64

    @Environment(\.colorScheme) private var colorScheme

    private var leadingInset: CGFloat {
        switch paperStyle {
        case .looseLeaf: 24
        case .spiral: 15
        default: 8
        }
    }

    private var topInset: CGFloat {
        paperStyle == .perforated ? 18 : 8
    }

    var body: some View {
        let shape = PaperCardShape(style: paperStyle, cornerRadius: cornerRadius, seed: shapeSeed)
        let clipStyle = FillStyle(eoFill: shape.usesEvenOddFill)
        let minX = leadingInset
        let minY = topInset

        Group {
            switch pattern {
            case .plain:
                EmptyView()
            case .lined:
                Canvas { context, size in
                    let ruleColor = tint.ruleInkColor(for: colorScheme).opacity(0.75)
                    let marginColor = tint.marginRuleColor(for: colorScheme).opacity(0.75)
                    var path = Path()
                    var y: CGFloat = max(minY + 12, 20.5)
                    while y < size.height - 8 {
                        path.move(to: CGPoint(x: minX, y: y))
                        path.addLine(to: CGPoint(x: size.width - 8, y: y))
                        y += 14
                    }
                    context.stroke(path, with: .color(ruleColor), lineWidth: 0.5)

                    if paperStyle != .looseLeaf {
                        var margin = Path()
                        margin.move(to: CGPoint(x: minX + 1.5, y: minY))
                        margin.addLine(to: CGPoint(x: minX + 1.5, y: size.height - 8))
                        context.stroke(margin, with: .color(marginColor), lineWidth: 0.5)
                    }
                }
            case .dotted:
                Canvas { context, size in
                    let dotColor = tint.dotInkColor(for: colorScheme).opacity(0.68)
                    let r: CGFloat = 0.65
                    var y: CGFloat = max(minY + 6, 14)
                    while y < size.height - 8 {
                        var x: CGFloat = max(minX + 4, 12)
                        while x < size.width - 8 {
                            context.fill(
                                Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                                with: .color(dotColor)
                            )
                            x += 12
                        }
                        y += 12
                    }
                }
            case .grid:
                Canvas { context, size in
                    let gridColor = tint.ruleInkColor(for: colorScheme).opacity(0.66)
                    var path = Path()
                    var x: CGFloat = max(minX + 4, 12.5)
                    while x < size.width - 6 {
                        path.move(to: CGPoint(x: x, y: minY))
                        path.addLine(to: CGPoint(x: x, y: size.height - 6))
                        x += 12
                    }
                    var y: CGFloat = max(minY + 4, 12.5)
                    while y < size.height - 6 {
                        path.move(to: CGPoint(x: minX, y: y))
                        path.addLine(to: CGPoint(x: size.width - 6, y: y))
                        y += 12
                    }
                    context.stroke(path, with: .color(gridColor), lineWidth: 0.45)
                }
            case .cornell:
                Canvas { context, size in
                    let ruleColor = tint.ruleInkColor(for: colorScheme).opacity(0.70)
                    let marginColor = tint.marginRuleColor(for: colorScheme).opacity(0.80)
                    let cueX = max(minX + 16, floor(size.width * 0.25) + 0.5)
                    var rules = Path()
                    var y: CGFloat = max(minY + 14, 22.5)
                    while y < size.height - 8 {
                        rules.move(to: CGPoint(x: minX, y: y))
                        rules.addLine(to: CGPoint(x: size.width - 8, y: y))
                        y += 14
                    }
                    context.stroke(rules, with: .color(ruleColor), lineWidth: 0.5)

                    var cue = Path()
                    cue.move(to: CGPoint(x: cueX, y: minY))
                    cue.addLine(to: CGPoint(x: cueX, y: size.height - 8))
                    context.stroke(cue, with: .color(marginColor), lineWidth: 0.55)
                }
            case .checklist:
                Canvas { context, size in
                    let ruleColor = tint.ruleInkColor(for: colorScheme).opacity(0.70)
                    let marginColor = tint.marginRuleColor(for: colorScheme).opacity(0.74)
                    var rules = Path()
                    var y: CGFloat = max(minY + 12, 20.5)
                    while y < size.height - 8 {
                        rules.move(to: CGPoint(x: minX, y: y))
                        rules.addLine(to: CGPoint(x: size.width - 8, y: y))
                        y += 14
                    }
                    context.stroke(rules, with: .color(ruleColor), lineWidth: 0.5)

                    var cols = Path()
                    cols.move(to: CGPoint(x: minX + 2.5, y: minY))
                    cols.addLine(to: CGPoint(x: minX + 2.5, y: size.height - 8))
                    cols.move(to: CGPoint(x: minX + 5.5, y: minY))
                    cols.addLine(to: CGPoint(x: minX + 5.5, y: size.height - 8))
                    context.stroke(cols, with: .color(marginColor), lineWidth: 0.45)
                }
            case .crosshair:
                Canvas { context, size in
                    let ink = tint.dotInkColor(for: colorScheme).opacity(0.62)
                    let arm: CGFloat = 1.6
                    var path = Path()
                    var y: CGFloat = max(minY + 6, 14.5)
                    while y < size.height - 8 {
                        var x: CGFloat = max(minX + 4, 12.5)
                        while x < size.width - 8 {
                            path.move(to: CGPoint(x: x - arm, y: y))
                            path.addLine(to: CGPoint(x: x + arm, y: y))
                            path.move(to: CGPoint(x: x, y: y - arm))
                            path.addLine(to: CGPoint(x: x, y: y + arm))
                            x += 14
                        }
                        y += 14
                    }
                    context.stroke(path, with: .color(ink), lineWidth: 0.45)
                }
            }
        }
        .clipShape(shape, style: clipStyle)
        .allowsHitTesting(false)
    }
}
