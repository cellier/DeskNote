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
    @State private var isHoveringPin = false
    @State private var isHoveringDelete = false
    @State private var isHoveringCancel = false

    private let cardCornerRadius: CGFloat = 11

    private var isEmptyContent: Bool {
        note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var bodyExcerpt: String? {
        NoteCardFormatter.bodyExcerpt(from: note.content)
    }

    private var attachmentImage: NSImage? {
        guard let filename = NoteCardFormatter.firstAttachmentFilename(in: note.content) else {
            return nil
        }
        return AttachmentManager.loadImage(named: filename)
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
            : Color(red: 0.36, green: 0.32, blue: 0.28).opacity(0.62)
    }

    private var iconHoverFill: Color {
        colorScheme == .dark
            ? Color.white.opacity(0.12)
            : Color.black.opacity(0.08)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cardCornerRadius, style: .continuous)
        let dark = (colorScheme == .dark)

        ZStack(alignment: .topTrailing) {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 5) {
                    // Top row: single-line title reserving space for overlaid trailing actions (zero layout shift)
                    Text(note.titleSummary)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(isEmptyContent ? secondaryInk : primaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
                        .padding(.trailing, isConfirmingDelete ? 88 : 50)

                    // Middle row: clean 2-line body excerpt and/or inline image thumbnail
                    if bodyExcerpt != nil || attachmentImage != nil {
                        HStack(alignment: .top, spacing: 8) {
                            if let excerpt = bodyExcerpt {
                                Text(excerpt)
                                    .font(.system(size: 11.5, weight: .regular))
                                    .foregroundStyle(secondaryInk)
                                    .lineLimit(2)
                                    .lineSpacing(1.5)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Spacer(minLength: 0)
                            }

                            if let image = attachmentImage {
                                Image(nsImage: image)
                                    .resizable()
                                    .aspectRatio(contentMode: .fill)
                                    .frame(width: 42, height: 34)
                                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(
                                                Color.primary.opacity(dark ? 0.16 : 0.10),
                                                lineWidth: 0.5
                                            )
                                    )
                            }
                        }
                    }

                    // Bottom row: concise scannable timestamp
                    Text(NoteCardFormatter.relativeTimestamp(for: note.updatedAt))
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(timestampInk)
                        .lineLimit(1)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(
                    ZStack {
                        PaperSurfaceView(
                            tint: note.tint,
                            cornerRadius: cardCornerRadius,
                            showsPinDimple: false
                        )

                        MiniPaperPatternOverlay(
                            tint: note.tint,
                            pattern: note.paperPattern,
                            cornerRadius: cardCornerRadius
                        )

                        if isHovering || isConfirmingDelete {
                            shape.fill(
                                dark
                                    ? Color.white.opacity(0.045)
                                    : Color.white.opacity(0.22)
                            )
                        }
                    }
                )
                .clipShape(shape)
                .contentShape(shape)
            }
            .buttonStyle(.plain)

            trailingActions
                .padding(.top, 7)
                .padding(.trailing, 7)
        }
        .shadow(
            color: Color.black.opacity(
                dark
                    ? (isHovering ? 0.40 : 0.26)
                    : (isHovering ? 0.13 : 0.075)
            ),
            radius: isHovering ? 5.5 : 2.5,
            x: 0,
            y: isHovering ? 2.4 : 1.0
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.14)) {
                isHovering = hovering
            }
            if !hovering {
                isHoveringPin = false
                isHoveringDelete = false
                isHoveringCancel = false
                if isConfirmingDelete {
                    onCancelDelete()
                }
            }
        }
    }

    @ViewBuilder
    private var trailingActions: some View {
        if isConfirmingDelete {
            HStack(spacing: 4) {
                Button("Delete", role: .destructive, action: onConfirmDelete)
                    .buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.red)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(
                        Capsule()
                            .fill(Color.red.opacity(colorScheme == .dark ? 0.22 : 0.12))
                    )
                    .contentShape(Capsule())
                    .help("Confirm delete")

                Button(action: onCancelDelete) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .medium))
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isHoveringCancel ? iconHoverFill : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .foregroundStyle(secondaryInk)
                .onHover { isHoveringCancel = $0 }
                .help("Cancel")
            }
        } else {
            // Fixed width with [trash (hover-only), pin (pinned or hover)] prevents any layout shift on hover.
            HStack(spacing: 2) {
                Button(action: onRequestDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 11, weight: .regular))
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isHoveringDelete ? iconHoverFill : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .foregroundStyle(isHoveringDelete ? Color.red : secondaryInk)
                .opacity(isHovering ? 1 : 0)
                .allowsHitTesting(isHovering)
                .onHover { isHoveringDelete = $0 }
                .help("Delete note")

                Button(action: onTogglePin) {
                    Image(systemName: note.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11, weight: .regular))
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isHoveringPin ? iconHoverFill : Color.clear)
                        )
                        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
                .buttonStyle(.plain)
                .foregroundStyle(note.isPinned ? Color.accentColor : secondaryInk)
                .opacity(note.isPinned || isHovering ? 1 : 0)
                .allowsHitTesting(note.isPinned || isHovering)
                .onHover { isHoveringPin = $0 }
                .help(note.isPinned ? "Hide from desktop" : "Pin to desktop")
            }
            .frame(width: 46, alignment: .trailing)
        }
    }
}

/// Delicate miniature pattern hint overlaid on thumbnail cards so each card visually echoes
/// its stationery style without competing with typography contrast.
private struct MiniPaperPatternOverlay: View {
    let tint: NoteTint
    let pattern: PaperPattern
    let cornerRadius: CGFloat

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            switch pattern {
            case .plain:
                EmptyView()
            case .lined:
                Canvas { context, size in
                    let ruleColor = tint.ruleInkColor(for: colorScheme).opacity(0.68)
                    let marginColor = tint.marginRuleColor(for: colorScheme).opacity(0.68)
                    var path = Path()
                    var y: CGFloat = 18.5
                    while y < size.height - 6 {
                        path.move(to: CGPoint(x: 8, y: y))
                        path.addLine(to: CGPoint(x: size.width - 8, y: y))
                        y += 14
                    }
                    context.stroke(path, with: .color(ruleColor), lineWidth: 0.5)

                    var margin = Path()
                    margin.move(to: CGPoint(x: 8.5, y: 6))
                    margin.addLine(to: CGPoint(x: 8.5, y: size.height - 6))
                    context.stroke(margin, with: .color(marginColor), lineWidth: 0.5)
                }
            case .dotted:
                Canvas { context, size in
                    let dotColor = tint.dotInkColor(for: colorScheme).opacity(0.62)
                    let r: CGFloat = 0.65
                    var y: CGFloat = 12
                    while y < size.height - 8 {
                        var x: CGFloat = 12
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
                    let gridColor = tint.ruleInkColor(for: colorScheme).opacity(0.58)
                    var path = Path()
                    var x: CGFloat = 12.5
                    while x < size.width - 6 {
                        path.move(to: CGPoint(x: x, y: 6))
                        path.addLine(to: CGPoint(x: x, y: size.height - 6))
                        x += 12
                    }
                    var y: CGFloat = 12.5
                    while y < size.height - 6 {
                        path.move(to: CGPoint(x: 6, y: y))
                        path.addLine(to: CGPoint(x: size.width - 6, y: y))
                        y += 12
                    }
                    context.stroke(path, with: .color(gridColor), lineWidth: 0.45)
                }
            case .cornell:
                Canvas { context, size in
                    let ruleColor = tint.ruleInkColor(for: colorScheme).opacity(0.65)
                    let marginColor = tint.marginRuleColor(for: colorScheme).opacity(0.75)
                    let cueX = floor(size.width * 0.24) + 0.5
                    var rules = Path()
                    var y: CGFloat = 22.5
                    while y < size.height - 6 {
                        rules.move(to: CGPoint(x: 8, y: y))
                        rules.addLine(to: CGPoint(x: size.width - 8, y: y))
                        y += 14
                    }
                    context.stroke(rules, with: .color(ruleColor), lineWidth: 0.5)

                    var cue = Path()
                    cue.move(to: CGPoint(x: cueX, y: 6))
                    cue.addLine(to: CGPoint(x: cueX, y: size.height - 6))
                    context.stroke(cue, with: .color(marginColor), lineWidth: 0.55)
                }
            case .checklist:
                Canvas { context, size in
                    let ruleColor = tint.ruleInkColor(for: colorScheme).opacity(0.65)
                    let marginColor = tint.marginRuleColor(for: colorScheme).opacity(0.68)
                    var rules = Path()
                    var y: CGFloat = 18.5
                    while y < size.height - 6 {
                        rules.move(to: CGPoint(x: 8, y: y))
                        rules.addLine(to: CGPoint(x: size.width - 8, y: y))
                        y += 14
                    }
                    context.stroke(rules, with: .color(ruleColor), lineWidth: 0.5)

                    var cols = Path()
                    cols.move(to: CGPoint(x: 10.5, y: 6))
                    cols.addLine(to: CGPoint(x: 10.5, y: size.height - 6))
                    cols.move(to: CGPoint(x: 13.5, y: 6))
                    cols.addLine(to: CGPoint(x: 13.5, y: size.height - 6))
                    context.stroke(cols, with: .color(marginColor), lineWidth: 0.45)
                }
            case .crosshair:
                Canvas { context, size in
                    let ink = tint.dotInkColor(for: colorScheme).opacity(0.56)
                    let arm: CGFloat = 1.6
                    var path = Path()
                    var y: CGFloat = 12.5
                    while y < size.height - 8 {
                        var x: CGFloat = 12.5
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
        .clipShape(shape)
        .allowsHitTesting(false)
    }
}
