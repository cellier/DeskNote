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

    private static func cleanPreviewLine(_ line: String) -> String {
        var text = line

        // Strip raw inline image attachment syntax (`![image](attachment://...)`)
        for match in AttachmentManager.attachmentMatches(in: text).reversed() {
            if let swiftRange = Range(match.range, in: text) {
                text.removeSubrange(swiftRange)
            }
        }
        text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return "" }

        // Strip leading headings, todo checkboxes, bullets, and numbered prefixes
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

        // Simplify inline Markdown wrappers for crisp plain-text readability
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
    let isConfirmingDelete: Bool
    let onSelect: () -> Void
    let onTogglePin: () -> Void
    let onRequestDelete: () -> Void
    let onConfirmDelete: () -> Void
    let onCancelDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovering = false
    @State private var drawingPreview: NSImage?

    static let cardHeight: CGFloat = 158
    static let topFastenerHeadroom: CGFloat = 15

    private let cardCornerRadius: CGFloat = 12

    private var shapeSeed: UInt64 {
        PaperShapeSeed.from(note.id)
    }

    private var isEmptyContent: Bool {
        note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var bodyExcerpt: String? {
        NoteCardFormatter.bodyExcerpt(from: note.content, maxLines: 4)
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
        Color(nsColor: MarkdownStyler.inkColor)
    }

    private var secondaryInk: Color {
        Color(nsColor: MarkdownStyler.secondaryInkColor)
    }

    private var timestampInk: Color {
        colorScheme == .dark
            ? Color(red: 0.84, green: 0.81, blue: 0.77).opacity(0.56)
            : Color(red: 0.36, green: 0.32, blue: 0.28).opacity(0.58)
    }

    private var topContentPadding: CGFloat {
        switch note.paperStyle {
        case .perforated: 21
        case .scalloped, .deckle: 18
        default: 16
        }
    }

    private var leadingContentPadding: CGFloat {
        switch note.paperStyle {
        case .looseLeaf: 25
        case .ticket, .scalloped, .deckle: 14
        default: 12
        }
    }

    private var trailingContentPadding: CGFloat {
        switch note.paperStyle {
        case .ticket, .scalloped, .deckle: 14
        default: 12
        }
    }

    private var bottomContentPadding: CGFloat {
        switch note.paperStyle {
        case .tornBottom, .deckle, .scalloped: 13
        case .ticket: 12
        default: 10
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
            // 1. Optional peeking second sheet for `.stacked` sticky pad stationery
            if note.paperStyle == .stacked {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(stock.bottomShade)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(stock.cutEdgeShade.opacity(dark ? 0.55 : 0.62), lineWidth: 0.6)
                    )
                    .frame(height: Self.cardHeight)
                    .rotationEffect(.degrees(2.8), anchor: .center)
                    .offset(x: 2.5, y: 2.5)
                    .shadow(color: Color.black.opacity(dark ? 0.34 : 0.10), radius: 2.5, x: 1, y: 2)
                    .allowsHitTesting(false)
            }

            // 2. Main tactile stationery card
            ZStack(alignment: .bottomTrailing) {
                Button(action: onSelect) {
                    ZStack(alignment: .topLeading) {
                        // Paper stock + texture + style details
                        PaperSurfaceView(
                            tint: note.tint,
                            cornerRadius: cardCornerRadius,
                            paperStyle: note.paperStyle,
                            shapeSeed: shapeSeed,
                            showsPinDimple: note.fastener == .pin,
                            isPinnedOnTop: note.isPinned
                        )
                        .equatable()

                        // Miniature ruling pattern clipped to the exact stationery silhouette
                        MiniPaperPatternOverlay(
                            tint: note.tint,
                            pattern: note.paperPattern,
                            paperStyle: note.paperStyle,
                            cornerRadius: cardCornerRadius,
                            shapeSeed: shapeSeed
                        )

                        // Cached PaperKit sketch preview blended naturally onto the paper surface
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

                        // Card typography + miniature Polaroid attachment + footer
                        cardContent

                        // Subtle studio sheen on hover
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
                    .frame(height: Self.cardHeight)
                    .clipShape(cardShape, style: clipStyle)
                    .contentShape(cardShape)
                }
                .buttonStyle(.plain)

                // Floating Liquid Glass hover / delete-confirm controls
                if isHovering || isConfirmingDelete {
                    floatingHoverControls
                        .padding(.trailing, trailingContentPadding - 4)
                        .padding(.bottom, bottomContentPadding - 3)
                        .transition(.opacity.combined(with: .scale(scale: 0.90, anchor: .bottomTrailing)))
                }
            }
            .shadow(
                color: Color.black.opacity(
                    dark
                        ? (isHovering ? 0.46 : 0.30)
                        : (isHovering ? 0.16 : 0.09)
                ),
                radius: isHovering ? 9.0 : 4.2,
                x: isHovering ? 0.8 : 0.4,
                y: isHovering ? 5.2 : 2.2
            )
            .shadow(
                color: Color.black.opacity(dark ? 0.24 : 0.06),
                radius: 1.4,
                x: 0,
                y: 0.8
            )

            // 3. Miniature top fastener straddling the top edge of the card
            MiniFastenerView(
                fastener: note.fastener,
                tint: note.tint,
                isPinnedOnTop: note.isPinned
            )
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
        VStack(alignment: .leading, spacing: 5) {
            // Note title
            if !isEmptyContent || activeDrawingPreview == nil {
                Text(note.titleSummary)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(isEmptyContent ? secondaryInk : primaryInk)
                    .lineLimit(bodyExcerpt == nil && attachmentImage == nil ? 3 : 2)
                    .lineSpacing(1.2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Body excerpt + optional miniature Polaroid attachment
            if bodyExcerpt != nil || attachmentImage != nil {
                HStack(alignment: .top, spacing: 7) {
                    if let excerpt = bodyExcerpt {
                        Text(excerpt)
                            .font(.system(size: 10.8, weight: .regular))
                            .foregroundStyle(secondaryInk)
                            .lineLimit(attachmentImage != nil ? 4 : 5)
                            .lineSpacing(1.5)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Spacer(minLength: 0)
                    }

                    if let image = attachmentImage {
                        MiniPolaroidThumbnail(image: image)
                    }
                }
            }

            Spacer(minLength: 0)

            // Bottom metadata row: relative timestamp + subtle desktop-pinned indicator
            HStack(alignment: .center, spacing: 4) {
                Text(NoteCardFormatter.relativeTimestamp(for: note.updatedAt))
                    .font(.system(size: 9.8, weight: .regular))
                    .foregroundStyle(timestampInk)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if note.isPinned && !isHovering && !isConfirmingDelete {
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9, weight: .medium))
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
        GlassEffectContainer(spacing: 5) {
            if isConfirmingDelete {
                HStack(spacing: 4) {
                    Button(action: onConfirmDelete) {
                        HStack(spacing: 3) {
                            Image(systemName: "trash.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text("Delete")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, 8)
                        .frame(height: 24)
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(.red).interactive(), in: .capsule)
                    .help("Confirm delete")

                    Button(action: onCancelDelete) {
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.primary.opacity(0.82))
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help("Cancel")
                }
            } else {
                HStack(spacing: 5) {
                    Button(action: onTogglePin) {
                        Image(systemName: note.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(note.isPinned ? Color.accentColor : .primary.opacity(0.82))
                            .frame(width: 24, height: 24)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .help(note.isPinned ? "Hide from desktop" : "Pin to desktop")

                    Button(action: onRequestDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.primary.opacity(0.82))
                            .frame(width: 24, height: 24)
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

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let dark = (colorScheme == .dark)

        VStack(spacing: 0) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 46, height: 38)
                .clipped()
                .overlay(
                    Rectangle()
                        .strokeBorder(Color.black.opacity(0.08), lineWidth: 0.5)
                )
        }
        .padding(.top, 3)
        .padding(.horizontal, 3)
        .padding(.bottom, 7.5)
        .background(
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .fill(dark ? Color(red: 0.94, green: 0.93, blue: 0.90) : Color.white)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                .strokeBorder(Color.black.opacity(dark ? 0.28 : 0.09), lineWidth: 0.5)
        )
        .shadow(
            color: Color.black.opacity(dark ? 0.36 : 0.14),
            radius: 2.6,
            x: 0.4,
            y: 1.4
        )
        .rotationEffect(.degrees(-2.6))
        .padding(.top, 1)
        .padding(.trailing, 1)
    }
}

// MARK: - Miniature Stationery Fasteners (Push-Pin, Clear Tape, Washi Tape, Paperclip, Binder Clip)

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
        case .paperclip:
            miniPaperclip
        case .binderClip:
            miniBinderClip
        }
    }

    // 1. Glossy miniature lacquer/metal push-pin tack straddling the top edge
    private var miniPushPin: some View {
        let pal = tint.pinPalette
        let dark = (colorScheme == .dark)

        return ZStack {
            // Soft cast shadow onto the stationery
            Circle()
                .fill(Color.black.opacity(dark ? 0.52 : 0.24))
                .frame(width: 13.5, height: 13.5)
                .offset(x: 1.2, y: 2.6)
                .blur(radius: 1.8)

            // Outer metallic collar rim
            Circle()
                .fill(
                    LinearGradient(
                        colors: [pal.reflected, pal.deepShadow],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 13.5, height: 13.5)

            // Domed lacquer / enamel crown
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

            // Crisp studio specular catchlight dot
            Ellipse()
                .fill(Color.white.opacity(0.75))
                .frame(width: 3.8, height: 2.3)
                .rotationEffect(.degrees(-28))
                .offset(x: -2.0, y: -2.4)
        }
        .offset(y: -4.5)
    }

    // 2. Miniature translucent frosted clear tape strip with serrated ends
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

    // 3. Miniature color-harmonized opaque matte washi tape with torn ends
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
        }
    }

    // 4. Miniature metallic wire paperclip straddling the top edge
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

    // 5. Miniature foldback metallic binder clip gripping the top edge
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
            // Wire handle above jaw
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

            // Jaw shadow
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(Color.black.opacity(dark ? 0.42 : 0.22))
                .frame(width: 22, height: 10.5)
                .offset(x: 0.8, y: -1.5)
                .blur(radius: 1.4)

            // Trapezoidal folded metal jaw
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

/// Delicate miniature pattern hint overlaid on thumbnail cards so each card visually echoes
/// its stationery style without competing with typography contrast.
private struct MiniPaperPatternOverlay: View {
    let tint: NoteTint
    let pattern: PaperPattern
    let paperStyle: PaperStyle
    let cornerRadius: CGFloat
    let shapeSeed: UInt64

    @Environment(\.colorScheme) private var colorScheme

    private var leadingInset: CGFloat {
        paperStyle == .looseLeaf ? 24 : 8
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
