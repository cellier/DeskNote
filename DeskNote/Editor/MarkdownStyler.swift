import AppKit
import Foundation

struct MarkdownTodoItem: Equatable, Sendable {
    let lineRange: NSRange
    let indentLength: Int
    /// Range of `- [ ]` or `- [x]` (excluding trailing space), used for drawing & hit-testing.
    let checkboxVisualRange: NSRange
    /// Range of `[ ]` or `[x]` used when toggling state.
    let bracketRange: NSRange
    let isChecked: Bool
}

struct MarkdownBulletItem: Equatable, Sendable {
    let lineRange: NSRange
    /// Range of `-`, `*`, or `+` character.
    let markerRange: NSRange
}

struct MarkdownLinkItem: Equatable, Sendable {
    /// Range that renders as clickable link text and responds to hover/click.
    let clickableRange: NSRange
    /// Full syntax range (`[label](url)` for Markdown links, or bare URL range).
    let fullRange: NSRange
    /// Resolved navigable URL.
    let url: URL
    let isMarkdownLink: Bool
}

enum MarkdownNewlineAction: Equatable, Sendable {
    case normalNewline
    case insertText(String)
    case clearCurrentLine
}

enum MarkdownStyler {
    static let bodyFontSize: CGFloat = 13.5
    static let lineHeight: CGFloat = 22.0

    // MARK: - Archival Stationery Ink Palette

    static let inkColor = NSColor(name: nil) { appearance in
        appearance.isDarkMode
            ? NSColor(srgbRed: 0.937, green: 0.925, blue: 0.902, alpha: 1.0) // #EFECE6 warm off-white ink
            : NSColor(srgbRed: 0.149, green: 0.129, blue: 0.114, alpha: 1.0) // #26211D warm charcoal ink
    }

    static let secondaryInkColor = NSColor(name: nil) { appearance in
        appearance.isDarkMode
            ? NSColor(srgbRed: 0.850, green: 0.824, blue: 0.784, alpha: 0.70)
            : NSColor(srgbRed: 0.365, green: 0.325, blue: 0.286, alpha: 0.78)
    }

    static let syntaxInkColor = NSColor(name: nil) { appearance in
        appearance.isDarkMode
            ? NSColor(srgbRed: 0.840, green: 0.808, blue: 0.760, alpha: 0.42)
            : NSColor(srgbRed: 0.410, green: 0.360, blue: 0.310, alpha: 0.48)
    }

    static let linkInkColor = NSColor(name: nil) { appearance in
        appearance.isDarkMode
            ? NSColor(srgbRed: 0.494, green: 0.702, blue: 0.961, alpha: 1.0) // #7EB3F5 luminous fountain-pen blue
            : NSColor(srgbRed: 0.122, green: 0.337, blue: 0.588, alpha: 1.0) // #1F5696 vintage fountain-pen sapphire
    }

    static let linkUnderlineColor = NSColor(name: nil) { appearance in
        appearance.isDarkMode
            ? NSColor(srgbRed: 0.494, green: 0.702, blue: 0.961, alpha: 0.48)
            : NSColor(srgbRed: 0.122, green: 0.337, blue: 0.588, alpha: 0.44)
    }

    // MARK: - Explicit Light-Ink Helpers (for Dark Archival Paper Stocks in Both Light & Dark Mode)

    static let lightInkColor = NSColor(srgbRed: 0.949, green: 0.937, blue: 0.914, alpha: 1.0) // #F2EFE9 warm chalk ivory
    static let lightSecondaryInkColor = NSColor(srgbRed: 0.875, green: 0.855, blue: 0.820, alpha: 0.78)
    static let lightSyntaxInkColor = NSColor(srgbRed: 0.860, green: 0.835, blue: 0.790, alpha: 0.48)
    static let lightLinkInkColor = NSColor(srgbRed: 0.545, green: 0.765, blue: 0.992, alpha: 1.0)
    static let lightLinkUnderlineColor = NSColor(srgbRed: 0.545, green: 0.765, blue: 0.992, alpha: 0.52)

    static func resolvedInkColor(prefersLightInk: Bool) -> NSColor {
        prefersLightInk ? lightInkColor : inkColor
    }

    static func resolvedSecondaryInkColor(prefersLightInk: Bool) -> NSColor {
        prefersLightInk ? lightSecondaryInkColor : secondaryInkColor
    }

    static func resolvedSyntaxInkColor(prefersLightInk: Bool) -> NSColor {
        prefersLightInk ? lightSyntaxInkColor : syntaxInkColor
    }

    static func resolvedLinkInkColor(prefersLightInk: Bool) -> NSColor {
        prefersLightInk ? lightLinkInkColor : linkInkColor
    }

    static func resolvedLinkUnderlineColor(prefersLightInk: Bool) -> NSColor {
        prefersLightInk ? lightLinkUnderlineColor : linkUnderlineColor
    }

    // Precompiled regexes & detectors
    private static let headingRegex = try! NSRegularExpression(pattern: #"^(#{1,3})(\s+)(.*)$"#)
    private static let todoRegex = try! NSRegularExpression(pattern: #"^([ \t]*)([-*+]\s+\[([ xX])\])(\s*)(.*)$"#)
    private static let unorderedRegex = try! NSRegularExpression(pattern: #"^([ \t]*)([-*+])(\s+)(.*)$"#)
    private static let orderedRegex = try! NSRegularExpression(pattern: #"^([ \t]*)(\d+\.)(\s+)(.*)$"#)

    private static let inlineCodeRegex = try! NSRegularExpression(pattern: #"(`)([^`\n]+)(`)"#)
    private static let markdownLinkRegex = try! NSRegularExpression(pattern: #"(\[)([^\]\n]+)(\]\()([^\)\s\n]+)(\))"#)
    private static let todoAutoConvertRegex = try! NSRegularExpression(
        pattern: #"^([ \t]*)(?:\[[ \u3000]?\]|【[ \u3000]?】|［[ \u3000]?］)([ \u3000])$"#
    )
    private static let boldItalicRegex = try! NSRegularExpression(pattern: #"(\*\*\*)([^\*\n]+)(\*\*\*)"#)
    private static let boldRegex = try! NSRegularExpression(pattern: #"(?<!\*)(\*\*)([^\*\n]+)(\*\*)(?!\*)"#)
    private static let italicRegex = try! NSRegularExpression(pattern: #"(?<!\*)(\*)([^\*\n]+)(\*)(?!\*)"#)
    private static let strikeRegex = try! NSRegularExpression(pattern: #"(~~)([^~\n]+)(~~)"#)
    private static let linkDetector = try! NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    // MARK: - Parsing helpers

    static func parseTodos(in text: String) -> [MarkdownTodoItem] {
        let nsText = text as NSString
        var results: [MarkdownTodoItem] = []

        nsText.enumerateSubstrings(
            in: NSRange(location: 0, length: nsText.length),
            options: [.byLines, .substringNotRequired]
        ) { _, substringRange, _, _ in
            let line = nsText.substring(with: substringRange)
            let localRange = NSRange(location: 0, length: (line as NSString).length)
            guard let match = todoRegex.firstMatch(in: line, range: localRange) else { return }

            let indentRange = match.range(at: 1)
            let visualLocal = match.range(at: 2)
            let stateLocal = match.range(at: 3)
            let stateChar = (line as NSString).substring(with: stateLocal)

            let visualRange = NSRange(
                location: substringRange.location + visualLocal.location,
                length: visualLocal.length
            )
            // Bracket range is `[ ]` / `[x]` (1 char before stateChar, length 3)
            let bracketRange = NSRange(
                location: substringRange.location + stateLocal.location - 1,
                length: 3
            )

            results.append(
                MarkdownTodoItem(
                    lineRange: substringRange,
                    indentLength: indentRange.length,
                    checkboxVisualRange: visualRange,
                    bracketRange: bracketRange,
                    isChecked: stateChar.lowercased() == "x"
                )
            )
        }

        return results
    }

    static func parseBullets(in text: String) -> [MarkdownBulletItem] {
        let nsText = text as NSString
        var results: [MarkdownBulletItem] = []

        nsText.enumerateSubstrings(
            in: NSRange(location: 0, length: nsText.length),
            options: [.byLines, .substringNotRequired]
        ) { _, substringRange, _, _ in
            let line = nsText.substring(with: substringRange)
            let localRange = NSRange(location: 0, length: (line as NSString).length)
            if todoRegex.firstMatch(in: line, range: localRange) != nil { return }
            guard let match = unorderedRegex.firstMatch(in: line, range: localRange) else { return }

            let markerLocal = match.range(at: 2)
            let markerRange = NSRange(
                location: substringRange.location + markerLocal.location,
                length: markerLocal.length
            )
            results.append(MarkdownBulletItem(lineRange: substringRange, markerRange: markerRange))
        }

        return results
    }

    static func parseLinks(in text: String) -> [MarkdownLinkItem] {
        let nsText = text as NSString
        var results: [MarkdownLinkItem] = []

        nsText.enumerateSubstrings(
            in: NSRange(location: 0, length: nsText.length),
            options: [.byLines, .substringNotRequired]
        ) { _, lineRange, _, _ in
            let line = nsText.substring(with: lineRange)
            let localRange = NSRange(location: 0, length: (line as NSString).length)
            let codeRanges = inlineCodeRegex.matches(in: line, range: localRange).map(\.range)
            results.append(contentsOf: parseLinks(inLine: line, lineOffset: lineRange.location, codeRanges: codeRanges))
        }

        return results
    }

    static func resolveURL(from rawString: String) -> URL? {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        let lower = trimmed.lowercased()
        let candidate: String
        if lower.hasPrefix("https://") || lower.hasPrefix("http://") || lower.hasPrefix("mailto:") {
            candidate = trimmed
        } else if lower.hasPrefix("www.") {
            candidate = "https://\(trimmed)"
        } else {
            return nil
        }

        guard let url = URL(string: candidate), let scheme = url.scheme?.lowercased() else { return nil }
        if scheme == "http" || scheme == "https" {
            guard let host = url.host, !host.isEmpty, host.contains(".") else { return nil }
        }
        return url
    }

    private static func parseLinks(inLine line: String, lineOffset: Int, codeRanges: [NSRange]) -> [MarkdownLinkItem] {
        let nsLine = line as NSString
        let localRange = NSRange(location: 0, length: nsLine.length)
        var items: [MarkdownLinkItem] = []
        var claimedLocalRanges: [NSRange] = []

        func intersects(_ range: NSRange, anyOf list: [NSRange]) -> Bool {
            list.contains { NSIntersectionRange($0, range).length > 0 }
        }

        // 1. Markdown inline links: [Label](url)
        for match in markdownLinkRegex.matches(in: line, range: localRange) {
            guard !intersects(match.range, anyOf: codeRanges) else { continue }
            let rawURL = nsLine.substring(with: match.range(at: 4))
            guard let url = resolveURL(from: rawURL) else { continue }

            claimedLocalRanges.append(match.range)
            items.append(
                MarkdownLinkItem(
                    clickableRange: offset(match.range(at: 2), by: lineOffset),
                    fullRange: offset(match.range, by: lineOffset),
                    url: url,
                    isMarkdownLink: true
                )
            )
        }

        // 2. Bare URLs via NSDataDetector (https://, http://, www.)
        for match in linkDetector.matches(in: line, range: localRange) {
            guard match.resultType == .link else { continue }
            let range = match.range
            guard !intersects(range, anyOf: codeRanges), !intersects(range, anyOf: claimedLocalRanges) else { continue }

            let rawText = nsLine.substring(with: range)
            guard let url = resolveURL(from: rawText) else { continue }

            claimedLocalRanges.append(range)
            let globalRange = offset(range, by: lineOffset)
            items.append(
                MarkdownLinkItem(
                    clickableRange: globalRange,
                    fullRange: globalRange,
                    url: url,
                    isMarkdownLink: false
                )
            )
        }

        return items.sorted { $0.fullRange.location < $1.fullRange.location }
    }

    static func toggledCheckboxString(for item: MarkdownTodoItem) -> String {
        item.isChecked ? "[ ]" : "[x]"
    }

    static func toggleTodo(at bracketRange: NSRange, in text: String) -> String? {
        let nsText = text as NSString
        guard NSMaxRange(bracketRange) <= nsText.length else { return nil }
        let current = nsText.substring(with: bracketRange)
        let replacement: String
        if current == "[ ]" {
            replacement = "[x]"
        } else if current == "[x]" || current == "[X]" {
            replacement = "[ ]"
        } else {
            return nil
        }
        return nsText.replacingCharacters(in: bracketRange, with: replacement)
    }

    static func newlineContinuation(for lineText: String) -> MarkdownNewlineAction {
        newlineContinuation(for: lineText, cursorOffsetInLine: (lineText as NSString).length)
    }

    static func newlineContinuation(for lineText: String, cursorOffsetInLine: Int) -> MarkdownNewlineAction {
        let nsLine = lineText as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)

        // Todo line
        if let match = todoRegex.firstMatch(in: lineText, range: fullRange) {
            let indent = nsLine.substring(with: match.range(at: 1))
            let bodyRange = match.range(at: 5)
            let body = nsLine.substring(with: bodyRange).trimmingCharacters(in: .whitespaces)
            // Cursor before the marker prefix -> standard newline so we don't duplicate markers.
            if cursorOffsetInLine < bodyRange.location {
                return .normalNewline
            }
            if body.isEmpty {
                return .clearCurrentLine
            }
            return .insertText("\n\(indent)- [ ] ")
        }

        // Unordered list line
        if let match = unorderedRegex.firstMatch(in: lineText, range: fullRange) {
            let indent = nsLine.substring(with: match.range(at: 1))
            let marker = nsLine.substring(with: match.range(at: 2))
            let bodyRange = match.range(at: 4)
            let body = nsLine.substring(with: bodyRange).trimmingCharacters(in: .whitespaces)
            if cursorOffsetInLine < bodyRange.location {
                return .normalNewline
            }
            if body.isEmpty {
                return .clearCurrentLine
            }
            return .insertText("\n\(indent)\(marker) ")
        }

        // Ordered list line
        if let match = orderedRegex.firstMatch(in: lineText, range: fullRange) {
            let indent = nsLine.substring(with: match.range(at: 1))
            let numStr = nsLine.substring(with: match.range(at: 2)).dropLast()
            let bodyRange = match.range(at: 4)
            let body = nsLine.substring(with: bodyRange).trimmingCharacters(in: .whitespaces)
            if cursorOffsetInLine < bodyRange.location {
                return .normalNewline
            }
            if body.isEmpty {
                return .clearCurrentLine
            }
            let nextNumber = (Int(numStr) ?? 1) + 1
            return .insertText("\n\(indent)\(nextNumber). ")
        }

        return .normalNewline
    }

    static func toggleTodoPrefix(for lineText: String) -> String {
        let nsLine = lineText as NSString
        let fullRange = NSRange(location: 0, length: nsLine.length)

        if let match = todoRegex.firstMatch(in: lineText, range: fullRange) {
            let indent = nsLine.substring(with: match.range(at: 1))
            let state = nsLine.substring(with: match.range(at: 3)).lowercased()
            let body = nsLine.substring(with: match.range(at: 5))
            if state == "x" {
                return "\(indent)\(body)"
            } else {
                return "\(indent)- [x] \(body)"
            }
        }

        if let match = unorderedRegex.firstMatch(in: lineText, range: fullRange) {
            let indent = nsLine.substring(with: match.range(at: 1))
            let body = nsLine.substring(with: match.range(at: 4))
            return "\(indent)- [ ] \(body)"
        }

        let leadingSpaces = lineText.prefix { $0 == " " || $0 == "\t" }
        let rest = lineText.dropFirst(leadingSpaces.count)
        return "\(leadingSpaces)- [ ] \(rest)"
    }

    /// Detects line-start todo shorthand (`[] `, `[ ] `, `【】 `, `【 】 `, `［］ `, `［ ］ `, with ASCII or full-width space)
    /// immediately before `cursorOffsetInLine` and returns the local replacement range and `<indent>- [ ] `.
    static func todoAutoConvertReplacement(
        for lineText: String,
        cursorOffsetInLine: Int
    ) -> (replaceRange: NSRange, replacement: String)? {
        let nsLine = lineText as NSString
        guard cursorOffsetInLine > 0, cursorOffsetInLine <= nsLine.length else { return nil }

        let prefix = nsLine.substring(to: cursorOffsetInLine)
        let prefixNS = prefix as NSString
        let prefixRange = NSRange(location: 0, length: prefixNS.length)

        guard let match = todoAutoConvertRegex.firstMatch(in: prefix, range: prefixRange) else {
            return nil
        }
        let indent = prefixNS.substring(with: match.range(at: 1))
        return (prefixRange, "\(indent)- [ ] ")
    }

    /// Returns the prefix range to delete atomically when pressing Backspace right after a
    /// todo prefix (`- [ ] ` / `- [x] `) or unordered bullet (`- ` / `* ` / `+ `).
    static func atomicListPrefixRangeToDelete(in text: String, cursorLocation: Int) -> NSRange? {
        let nsText = text as NSString
        guard cursorLocation > 0, cursorLocation <= nsText.length else { return nil }

        let lineRange = nsText.lineRange(for: NSRange(location: cursorLocation, length: 0))
        let contentRange = trimLineBreak(lineRange, in: nsText)
        let line = nsText.substring(with: contentRange)
        let localRange = NSRange(location: 0, length: (line as NSString).length)
        let offsetInLine = cursorLocation - contentRange.location

        if let match = todoRegex.firstMatch(in: line, range: localRange) {
            let markerStart = match.range(at: 2).location
            let bodyStart = match.range(at: 5).location
            if offsetInLine > markerStart && offsetInLine <= bodyStart {
                return NSRange(location: contentRange.location + markerStart, length: bodyStart - markerStart)
            }
        } else if let match = unorderedRegex.firstMatch(in: line, range: localRange) {
            let markerStart = match.range(at: 2).location
            let bodyStart = match.range(at: 4).location
            if offsetInLine == bodyStart {
                return NSRange(location: contentRange.location + markerStart, length: bodyStart - markerStart)
            }
        }

        return nil
    }

    /// Returns global bounds `(lineStart, markerStart, bodyStart)` if the line containing `location`
    /// has a hidden todo prefix (`- [ ] ` / `- [x] `), so arrow-key navigation can skip over invisible glyphs.
    static func todoHiddenPrefixBounds(
        forLineAt location: Int,
        in text: String
    ) -> (lineStart: Int, markerStart: Int, bodyStart: Int)? {
        let nsText = text as NSString
        guard location >= 0, location <= nsText.length else { return nil }

        let lineRange = nsText.lineRange(for: NSRange(location: location, length: 0))
        let contentRange = trimLineBreak(lineRange, in: nsText)
        let line = nsText.substring(with: contentRange)
        let localRange = NSRange(location: 0, length: (line as NSString).length)

        guard let match = todoRegex.firstMatch(in: line, range: localRange) else { return nil }
        let markerStart = contentRange.location + match.range(at: 2).location
        let bodyStart = contentRange.location + match.range(at: 5).location
        guard bodyStart > markerStart else { return nil }
        return (contentRange.location, markerStart, bodyStart)
    }

    /// Toggles an inline Markdown wrapper (e.g. `**` or `*`) cleanly on a selection,
    /// handling both selected wrappers (`**word**`) and immediately surrounding wrappers (`**|word|**`).
    static func toggleInlineWrapper(
        _ wrapper: String,
        in text: String,
        selection: NSRange
    ) -> (replacementRange: NSRange, replacement: String, newSelection: NSRange) {
        let nsText = text as NSString
        let clampedLoc = min(max(0, selection.location), nsText.length)
        let clampedLen = min(max(0, selection.length), nsText.length - clampedLoc)
        let sel = NSRange(location: clampedLoc, length: clampedLen)
        let selectedText = nsText.substring(with: sel)
        let wrapperLen = (wrapper as NSString).length

        // 1. Check if selection itself contains matching opening & closing wrapper
        if selectedText.hasPrefix(wrapper) && selectedText.hasSuffix(wrapper) && selectedText.count >= wrapper.count * 2 {
            let isDoubleStarWhenTogglingSingle = wrapper == "*"
                && selectedText.hasPrefix("**")
                && selectedText.hasSuffix("**")
                && !(selectedText.hasPrefix("***") && selectedText.hasSuffix("***"))

            if !isDoubleStarWhenTogglingSingle {
                let unwrapped = String(selectedText.dropFirst(wrapper.count).dropLast(wrapper.count))
                let newSel = NSRange(location: sel.location, length: (unwrapped as NSString).length)
                return (sel, unwrapped, newSel)
            }
        }

        // 2. Check if wrapper immediately surrounds the selection
        if sel.location >= wrapperLen && NSMaxRange(sel) + wrapperLen <= nsText.length {
            let beforeRange = NSRange(location: sel.location - wrapperLen, length: wrapperLen)
            let afterRange = NSRange(location: NSMaxRange(sel), length: wrapperLen)
            if nsText.substring(with: beforeRange) == wrapper && nsText.substring(with: afterRange) == wrapper {
                var shouldUnwrapSurrounding = true

                // Avoid mistaking `**bold**` for italic when toggling `*`
                if wrapper == "*" {
                    let leftStars = countStars(in: nsText, before: sel.location)
                    let rightStars = countStars(in: nsText, startingAt: NSMaxRange(sel))
                    if leftStars == 2 && rightStars == 2 {
                        shouldUnwrapSurrounding = false
                    }
                }

                if shouldUnwrapSurrounding {
                    let outerRange = NSRange(
                        location: sel.location - wrapperLen,
                        length: sel.length + wrapperLen * 2
                    )
                    let newSel = NSRange(location: sel.location - wrapperLen, length: sel.length)
                    return (outerRange, selectedText, newSel)
                }
            }
        }

        // 3. Wrap selection
        let wrapped = "\(wrapper)\(selectedText)\(wrapper)"
        let newSel = NSRange(location: sel.location + wrapperLen, length: sel.length)
        return (sel, wrapped, newSel)
    }

    private static func countStars(in nsText: NSString, before index: Int) -> Int {
        var count = 0
        var pos = index - 1
        while pos >= 0 && nsText.character(at: pos) == 42 { // '*'
            count += 1
            pos -= 1
        }
        return count
    }

    private static func countStars(in nsText: NSString, startingAt index: Int) -> Int {
        var count = 0
        var pos = index
        while pos < nsText.length && nsText.character(at: pos) == 42 { // '*'
            count += 1
            pos += 1
        }
        return count
    }

    // MARK: - Live TextStorage Styling

    static func defaultParagraphStyle() -> NSParagraphStyle {
        makeBaseParagraphStyle()
    }

    static func defaultTypingAttributes(
        fontStyle: NoteFontStyle = .system,
        prefersLightInk: Bool = false
    ) -> [NSAttributedString.Key: Any] {
        [
            .font: fontStyle.nsFont(size: bodyFontSize, weight: .regular),
            .foregroundColor: resolvedInkColor(prefersLightInk: prefersLightInk),
            .paragraphStyle: makeBaseParagraphStyle()
        ]
    }

    /// Context-aware typing attributes at `location` so live typing and IME composition
    /// inside headings or list items never flicker in font size or caret height.
    static func typingAttributes(
        at location: Int,
        in textStorage: NSTextStorage,
        fontStyle: NoteFontStyle = .system,
        prefersLightInk: Bool = false
    ) -> [NSAttributedString.Key: Any] {
        let base = defaultTypingAttributes(fontStyle: fontStyle, prefersLightInk: prefersLightInk)
        let activeInk = resolvedInkColor(prefersLightInk: prefersLightInk)
        let activeSecondary = resolvedSecondaryInkColor(prefersLightInk: prefersLightInk)
        let activeSyntax = resolvedSyntaxInkColor(prefersLightInk: prefersLightInk)
        let length = textStorage.length
        guard length > 0 else { return base }

        let nsText = textStorage.string as NSString
        let clampedLoc = min(max(0, location), length)
        let lineRange = nsText.lineRange(for: NSRange(location: clampedLoc, length: 0))
        let lineContentRange = trimLineBreak(lineRange, in: nsText)
        let line = nsText.substring(with: lineContentRange)
        let localRange = NSRange(location: 0, length: (line as NSString).length)
        let offsetInLine = clampedLoc - lineContentRange.location

        if let match = headingRegex.firstMatch(in: line, range: localRange) {
            let prefixEnd = match.range(at: 2).location + match.range(at: 2).length
            if offsetInLine >= prefixEnd {
                let fontSize = headingFontSize(forLevel: match.range(at: 1).length)
                return [
                    .font: fontStyle.nsFont(size: fontSize, weight: .semibold),
                    .foregroundColor: activeInk,
                    .paragraphStyle: makeBaseParagraphStyle()
                ]
            }
        } else if let match = todoRegex.firstMatch(in: line, range: localRange) {
            let indent = nsText.substring(with: offset(match.range(at: 1), by: lineContentRange.location))
            let stateChar = (line as NSString).substring(with: match.range(at: 3))
            let isChecked = stateChar.lowercased() == "x"
            let paragraph = makeListParagraphStyle(indentLevel: indentLevel(for: indent), headIndentOffset: 24.0)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: fontStyle.nsFont(size: bodyFontSize, weight: .regular),
                .foregroundColor: isChecked ? activeSecondary : activeInk,
                .paragraphStyle: paragraph
            ]
            if isChecked && offsetInLine >= match.range(at: 5).location {
                attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                attrs[.strikethroughColor] = activeSyntax
            }
            return attrs
        } else if let match = unorderedRegex.firstMatch(in: line, range: localRange) {
            let indent = nsText.substring(with: offset(match.range(at: 1), by: lineContentRange.location))
            return [
                .font: fontStyle.nsFont(size: bodyFontSize, weight: .regular),
                .foregroundColor: activeInk,
                .paragraphStyle: makeListParagraphStyle(indentLevel: indentLevel(for: indent), headIndentOffset: 13.5)
            ]
        } else if let match = orderedRegex.firstMatch(in: line, range: localRange) {
            let indent = nsText.substring(with: offset(match.range(at: 1), by: lineContentRange.location))
            let numLen = match.range(at: 2).length
            let headOffset: CGFloat = numLen >= 3 ? 23.0 : 16.0
            return [
                .font: fontStyle.nsFont(size: bodyFontSize, weight: .regular),
                .foregroundColor: activeInk,
                .paragraphStyle: makeListParagraphStyle(indentLevel: indentLevel(for: indent), headIndentOffset: headOffset)
            ]
        }

        return base
    }

    static func applyStyling(
        to textStorage: NSTextStorage,
        fontStyle: NoteFontStyle = .system,
        prefersLightInk: Bool = false
    ) {
        let fullRange = NSRange(location: 0, length: textStorage.length)
        guard fullRange.length > 0 else { return }

        let activeInk = resolvedInkColor(prefersLightInk: prefersLightInk)
        let activeSecondary = resolvedSecondaryInkColor(prefersLightInk: prefersLightInk)
        let activeSyntax = resolvedSyntaxInkColor(prefersLightInk: prefersLightInk)

        let nsText = textStorage.string as NSString
        let baseFont = fontStyle.nsFont(size: bodyFontSize, weight: .regular)
        let baseParagraph = makeBaseParagraphStyle()

        textStorage.beginEditing()
        defer { textStorage.endEditing() }

        // Reset base attributes cleanly across full range while preserving inline NSTextAttachment attributes
        textStorage.removeAttribute(.backgroundColor, range: fullRange)
        textStorage.removeAttribute(.kern, range: fullRange)
        textStorage.removeAttribute(.underlineColor, range: fullRange)
        textStorage.removeAttribute(.strikethroughColor, range: fullRange)
        textStorage.addAttributes([
            .font: baseFont,
            .foregroundColor: activeInk,
            .paragraphStyle: baseParagraph,
            .strikethroughStyle: 0,
            .underlineStyle: 0
        ], range: fullRange)

        let attachmentChar = String(UnicodeScalar(NSTextAttachment.character)!)

        nsText.enumerateSubstrings(
            in: fullRange,
            options: [.byLines, .substringNotRequired]
        ) { _, lineRange, _, _ in
            let line = nsText.substring(with: lineRange)
            let localRange = NSRange(location: 0, length: (line as NSString).length)

            // Let lines with inline image attachments expand naturally to full thumbnail height
            if line.contains(attachmentChar) {
                let imageParagraph = NSMutableParagraphStyle()
                imageParagraph.minimumLineHeight = 0
                imageParagraph.maximumLineHeight = 0
                imageParagraph.paragraphSpacingBefore = 4
                imageParagraph.paragraphSpacing = 6
                textStorage.addAttribute(.paragraphStyle, value: imageParagraph, range: lineRange)
                return
            }

            var isCheckedTodo = false
            var lineFontSize = bodyFontSize
            var lineFontWeight: NSFont.Weight = .regular

            // 1. Headings — locked to exact 22.0pt lineHeight so Lined paper rules stay perfectly aligned
            if let match = headingRegex.firstMatch(in: line, range: localRange) {
                let hashesRange = match.range(at: 1)
                let fontSize = headingFontSize(forLevel: hashesRange.length)
                lineFontSize = fontSize
                lineFontWeight = .semibold

                let headingFont = fontStyle.nsFont(size: fontSize, weight: .semibold)
                textStorage.addAttributes([
                    .font: headingFont,
                    .paragraphStyle: baseParagraph
                ], range: lineRange)

                let markerGlobal = NSRange(
                    location: lineRange.location + hashesRange.location,
                    length: hashesRange.length + match.range(at: 2).length
                )
                textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: markerGlobal)
            }
            // 2. Todo items
            else if let match = todoRegex.firstMatch(in: line, range: localRange) {
                let indent = (line as NSString).substring(with: match.range(at: 1))
                let visualLocal = match.range(at: 2)
                let stateChar = (line as NSString).substring(with: match.range(at: 3))
                let bodyLocal = match.range(at: 5)
                isCheckedTodo = stateChar.lowercased() == "x"

                let paragraph = makeListParagraphStyle(indentLevel: indentLevel(for: indent), headIndentOffset: 24.0)
                textStorage.addAttribute(.paragraphStyle, value: paragraph, range: lineRange)

                // Hide raw `- [ ]` / `- [x]` glyphs at compact 6.5pt mono (~20.1pt + 3.7pt space = 23.8pt)
                // so MarkdownTextView draws a crisp native checkbox with tight, balanced gap before text.
                let visualGlobal = NSRange(
                    location: lineRange.location + visualLocal.location,
                    length: visualLocal.length
                )
                textStorage.addAttributes([
                    .foregroundColor: NSColor.clear,
                    .font: NSFont.monospacedSystemFont(ofSize: 6.5, weight: .regular)
                ], range: visualGlobal)

                if isCheckedTodo && bodyLocal.length > 0 {
                    let bodyGlobal = NSRange(
                        location: lineRange.location + bodyLocal.location,
                        length: bodyLocal.length
                    )
                    textStorage.addAttributes([
                        .foregroundColor: activeSecondary,
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .strikethroughColor: activeSyntax
                    ], range: bodyGlobal)
                }
            }
            // 3. Unordered lists
            else if let match = unorderedRegex.firstMatch(in: line, range: localRange) {
                let indent = (line as NSString).substring(with: match.range(at: 1))
                let markerLocal = match.range(at: 2)
                let paragraph = makeListParagraphStyle(indentLevel: indentLevel(for: indent), headIndentOffset: 13.5)
                textStorage.addAttribute(.paragraphStyle, value: paragraph, range: lineRange)

                let markerGlobal = NSRange(
                    location: lineRange.location + markerLocal.location,
                    length: markerLocal.length
                )
                textStorage.addAttributes([
                    .foregroundColor: NSColor.clear,
                    .kern: 3.0
                ], range: markerGlobal)
            }
            // 4. Ordered lists
            else if let match = orderedRegex.firstMatch(in: line, range: localRange) {
                let indent = (line as NSString).substring(with: match.range(at: 1))
                let numLocal = match.range(at: 2)
                let headOffset: CGFloat = numLocal.length >= 3 ? 23.0 : 16.0
                let paragraph = makeListParagraphStyle(indentLevel: indentLevel(for: indent), headIndentOffset: headOffset)
                textStorage.addAttribute(.paragraphStyle, value: paragraph, range: lineRange)

                let numGlobal = NSRange(
                    location: lineRange.location + numLocal.location,
                    length: numLocal.length
                )
                textStorage.addAttributes([
                    .foregroundColor: activeSecondary,
                    .font: NSFont.monospacedDigitSystemFont(ofSize: bodyFontSize, weight: .regular)
                ], range: numGlobal)
            }

            // 5. Inline styles + clickable links (preserving heading font size, protecting inline code spans)
            applyInlineStyles(
                to: textStorage,
                line: line,
                lineOffset: lineRange.location,
                lineFontSize: lineFontSize,
                lineFontWeight: lineFontWeight,
                fontStyle: fontStyle,
                prefersLightInk: prefersLightInk,
                isMutedLine: isCheckedTodo
            )
        }
    }

    private static func applyInlineStyles(
        to textStorage: NSTextStorage,
        line: String,
        lineOffset: Int,
        lineFontSize: CGFloat,
        lineFontWeight: NSFont.Weight,
        fontStyle: NoteFontStyle,
        prefersLightInk: Bool,
        isMutedLine: Bool
    ) {
        let activeInk = resolvedInkColor(prefersLightInk: prefersLightInk)
        let activeSecondary = resolvedSecondaryInkColor(prefersLightInk: prefersLightInk)
        let activeSyntax = resolvedSyntaxInkColor(prefersLightInk: prefersLightInk)
        let activeLink = resolvedLinkInkColor(prefersLightInk: prefersLightInk)
        let activeLinkUnderline = resolvedLinkUnderlineColor(prefersLightInk: prefersLightInk)

        let localRange = NSRange(location: 0, length: (line as NSString).length)

        // 1. Inline code `code` first so `*`, `~`, and URLs inside code are never misinterpreted
        var codeRanges: [NSRange] = []
        for match in inlineCodeRegex.matches(in: line, range: localRange) {
            codeRanges.append(match.range)
            let openRange = offset(match.range(at: 1), by: lineOffset)
            let contentRange = offset(match.range(at: 2), by: lineOffset)
            let closeRange = offset(match.range(at: 3), by: lineOffset)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: max(11.5, lineFontSize - 1.0), weight: .regular),
                .backgroundColor: activeInk.withAlphaComponent(prefersLightInk ? 0.12 : 0.07)
            ]
            if !isMutedLine {
                attrs[.foregroundColor] = activeInk
            }
            textStorage.addAttributes(attrs, range: contentRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: openRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: closeRange)
        }

        // 2. Links (Markdown `[label](url)` + bare `https://`, `http://`, `www.`)
        let links = parseLinks(inLine: line, lineOffset: lineOffset, codeRanges: codeRanges)
        let linkLocalRanges = links.map {
            NSRange(location: $0.fullRange.location - lineOffset, length: $0.fullRange.length)
        }

        func intersectsProtected(_ range: NSRange) -> Bool {
            codeRanges.contains { NSIntersectionRange($0, range).length > 0 }
                || linkLocalRanges.contains { NSIntersectionRange($0, range).length > 0 }
        }

        // 3. Bold + Italic ***text***
        var boldItalicRanges: [NSRange] = []
        for match in boldItalicRegex.matches(in: line, range: localRange) {
            guard !intersectsProtected(match.range) else { continue }
            boldItalicRanges.append(match.range)
            let openRange = offset(match.range(at: 1), by: lineOffset)
            let contentRange = offset(match.range(at: 2), by: lineOffset)
            let closeRange = offset(match.range(at: 3), by: lineOffset)
            let boldItalicFont = fontStyle.nsFont(size: lineFontSize, weight: .semibold, italic: true)
            textStorage.addAttribute(.font, value: boldItalicFont, range: contentRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: openRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: closeRange)
        }

        func intersectsBoldItalic(_ range: NSRange) -> Bool {
            boldItalicRanges.contains { NSIntersectionRange($0, range).length > 0 }
        }

        // 4. Bold **text**
        for match in boldRegex.matches(in: line, range: localRange) {
            guard !intersectsProtected(match.range), !intersectsBoldItalic(match.range) else { continue }
            let openRange = offset(match.range(at: 1), by: lineOffset)
            let contentRange = offset(match.range(at: 2), by: lineOffset)
            let closeRange = offset(match.range(at: 3), by: lineOffset)
            textStorage.addAttribute(.font, value: fontStyle.nsFont(size: lineFontSize, weight: .semibold), range: contentRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: openRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: closeRange)
        }

        // 5. Italic *text*
        for match in italicRegex.matches(in: line, range: localRange) {
            guard !intersectsProtected(match.range), !intersectsBoldItalic(match.range) else { continue }
            let openRange = offset(match.range(at: 1), by: lineOffset)
            let contentRange = offset(match.range(at: 2), by: lineOffset)
            let closeRange = offset(match.range(at: 3), by: lineOffset)
            let italicFont = fontStyle.nsFont(size: lineFontSize, weight: lineFontWeight, italic: true)
            textStorage.addAttribute(.font, value: italicFont, range: contentRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: openRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: closeRange)
        }

        // 6. Strikethrough ~~text~~
        for match in strikeRegex.matches(in: line, range: localRange) {
            guard !intersectsProtected(match.range) else { continue }
            let openRange = offset(match.range(at: 1), by: lineOffset)
            let contentRange = offset(match.range(at: 2), by: lineOffset)
            let closeRange = offset(match.range(at: 3), by: lineOffset)
            textStorage.addAttributes([
                .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                .strikethroughColor: activeSyntax,
                .foregroundColor: activeSecondary
            ], range: contentRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: openRange)
            textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: closeRange)
        }

        // 7. Apply archival fountain-pen link styling (keeping 22pt baseline grid intact)
        for link in links {
            if link.isMarkdownLink {
                // Mute `[` and `](url)` syntax markers
                let openBracket = NSRange(location: link.fullRange.location, length: 1)
                let suffixStart = NSMaxRange(link.clickableRange)
                let suffixLen = NSMaxRange(link.fullRange) - suffixStart
                textStorage.addAttribute(.foregroundColor, value: activeSyntax, range: openBracket)
                if suffixLen > 0 {
                    textStorage.addAttribute(
                        .foregroundColor,
                        value: activeSyntax,
                        range: NSRange(location: suffixStart, length: suffixLen)
                    )
                }
            }

            let fgColor = isMutedLine ? activeLink.withAlphaComponent(0.62) : activeLink
            textStorage.addAttributes([
                .foregroundColor: fgColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: activeLinkUnderline
            ], range: link.clickableRange)
        }
    }

    private static func headingFontSize(forLevel level: Int) -> CGFloat {
        switch level {
        case 1: 17.5
        case 2: 15.5
        default: 14.0
        }
    }

    private static func indentLevel(for indent: String) -> Int {
        let columns = indent.reduce(0) { partial, ch in
            partial + (ch == "\t" ? 2 : 1)
        }
        return columns / 2
    }

    private static func offset(_ range: NSRange, by delta: Int) -> NSRange {
        NSRange(location: range.location + delta, length: range.length)
    }

    private static func trimLineBreak(_ range: NSRange, in nsText: NSString) -> NSRange {
        var length = range.length
        while length > 0 {
            let ch = nsText.character(at: range.location + length - 1)
            if ch == 10 || ch == 13 {
                length -= 1
            } else {
                break
            }
        }
        return NSRange(location: range.location, length: length)
    }

    private static func makeBaseParagraphStyle(lineHeight: CGFloat = MarkdownStyler.lineHeight) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        return style
    }

    private static func makeListParagraphStyle(indentLevel: Int, headIndentOffset: CGFloat) -> NSMutableParagraphStyle {
        let style = makeBaseParagraphStyle()
        let extra = CGFloat(max(0, indentLevel)) * 14.0
        style.headIndent = headIndentOffset + extra
        return style
    }
}

private extension NSAppearance {
    var isDarkMode: Bool {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}
