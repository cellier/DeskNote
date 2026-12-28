import AppKit
import SwiftUI
import XCTest
@testable import DeskNote

final class MarkdownStylerTests: XCTestCase {
    func testParseTodosFindsCheckedAndUncheckedItems() {
        let text = """
        # Shopping
        - [ ] Milk
        - [x] Bread
          - [X] Eggs
        \t- [ ] Butter
        - Regular bullet
        """

        let todos = MarkdownStyler.parseTodos(in: text)
        XCTAssertEqual(todos.count, 4)
        XCTAssertFalse(todos[0].isChecked)
        XCTAssertTrue(todos[1].isChecked)
        XCTAssertTrue(todos[2].isChecked)
        XCTAssertEqual(todos[2].indentLength, 2)
        XCTAssertFalse(todos[3].isChecked)
        XCTAssertEqual(todos[3].indentLength, 1)
    }

    func testParseBulletsExcludesTodosAndSupportsAllMarkers() {
        let text = """
        - Dash item
        * Star item
        + Plus item
        - [ ] Todo item
        """

        let bullets = MarkdownStyler.parseBullets(in: text)
        XCTAssertEqual(bullets.count, 3)
    }

    func testToggleTodoFlipsState() {
        let text = "- [ ] Buy coffee\n- [x] Send email"
        let todos = MarkdownStyler.parseTodos(in: text)
        XCTAssertEqual(todos.count, 2)

        let toggledFirst = MarkdownStyler.toggleTodo(at: todos[0].bracketRange, in: text)
        XCTAssertEqual(toggledFirst, "- [x] Buy coffee\n- [x] Send email")

        let toggledSecond = MarkdownStyler.toggleTodo(at: todos[1].bracketRange, in: text)
        XCTAssertEqual(toggledSecond, "- [ ] Buy coffee\n- [ ] Send email")
    }

    func testNewlineContinuationForListsAndTodos() {
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "- [ ] Task 1"), .insertText("\n- [ ] "))
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "  - [x] Done"), .insertText("\n  - [ ] "))
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "- [ ] "), .clearCurrentLine)

        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "- Item"), .insertText("\n- "))
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "- "), .clearCurrentLine)

        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "1. First"), .insertText("\n2. "))
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "  9. Ninth"), .insertText("\n  10. "))
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "2. "), .clearCurrentLine)

        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "Plain paragraph"), .normalNewline)
    }

    func testNewlineContinuationRespectsCursorBeforePrefix() {
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "- [ ] Task 1", cursorOffsetInLine: 0), .normalNewline)
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "- [ ] ", cursorOffsetInLine: 0), .normalNewline)
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "- Item", cursorOffsetInLine: 0), .normalNewline)
        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "1. Item", cursorOffsetInLine: 0), .normalNewline)

        XCTAssertEqual(MarkdownStyler.newlineContinuation(for: "- [ ] Buy milk", cursorOffsetInLine: 9), .insertText("\n- [ ] "))
    }

    func testToggleTodoPrefixCyclesCleanly() {
        XCTAssertEqual(MarkdownStyler.toggleTodoPrefix(for: "Call mom"), "- [ ] Call mom")
        XCTAssertEqual(MarkdownStyler.toggleTodoPrefix(for: "- Call mom"), "- [ ] Call mom")
        XCTAssertEqual(MarkdownStyler.toggleTodoPrefix(for: "- [ ] Call mom"), "- [x] Call mom")
        XCTAssertEqual(MarkdownStyler.toggleTodoPrefix(for: "- [x] Call mom"), "Call mom")
    }

    func testTodoAutoConvertSupportsHalfAndFullWidthBrackets() {
        let cases: [(String, Int, String)] = [
            ("[] ", 3, "- [ ] "),
            ("[ ] ", 4, "- [ ] "),
            ("【】 ", 3, "- [ ] "),
            ("【】\u{3000}", 3, "- [ ] "),
            ("【 】 ", 4, "- [ ] "),
            ("［］ ", 3, "- [ ] "),
            ("［ ］ ", 4, "- [ ] "),
            ("  【】 ", 5, "  - [ ] "),
            ("  [] Task", 5, "  - [ ] ")
        ]

        for (line, cursor, expectedReplacement) in cases {
            let result = MarkdownStyler.todoAutoConvertReplacement(for: line, cursorOffsetInLine: cursor)
            XCTAssertNotNil(result, "Expected conversion for \(line.debugDescription)")
            XCTAssertEqual(result?.replaceRange, NSRange(location: 0, length: cursor))
            XCTAssertEqual(result?.replacement, expectedReplacement)
        }

        // Non-matching cases
        XCTAssertNil(MarkdownStyler.todoAutoConvertReplacement(for: "[]", cursorOffsetInLine: 2))
        XCTAssertNil(MarkdownStyler.todoAutoConvertReplacement(for: "hello [] ", cursorOffsetInLine: 9))
        XCTAssertNil(MarkdownStyler.todoAutoConvertReplacement(for: "- [ ] ", cursorOffsetInLine: 6))
    }

    func testAtomicListPrefixRangeToDeleteForTodosAndBullets() {
        XCTAssertEqual(
            MarkdownStyler.atomicListPrefixRangeToDelete(in: "- [ ] Buy milk", cursorLocation: 6),
            NSRange(location: 0, length: 6)
        )
        XCTAssertEqual(
            MarkdownStyler.atomicListPrefixRangeToDelete(in: "- [x] Done", cursorLocation: 6),
            NSRange(location: 0, length: 6)
        )
        XCTAssertEqual(
            MarkdownStyler.atomicListPrefixRangeToDelete(in: "  - [ ] Nested", cursorLocation: 8),
            NSRange(location: 2, length: 6)
        )
        XCTAssertEqual(
            MarkdownStyler.atomicListPrefixRangeToDelete(in: "- Bullet", cursorLocation: 2),
            NSRange(location: 0, length: 2)
        )
        XCTAssertEqual(
            MarkdownStyler.atomicListPrefixRangeToDelete(in: "* Star", cursorLocation: 2),
            NSRange(location: 0, length: 2)
        )
        XCTAssertNil(MarkdownStyler.atomicListPrefixRangeToDelete(in: "- [ ] Buy milk", cursorLocation: 9))
        XCTAssertNil(MarkdownStyler.atomicListPrefixRangeToDelete(in: "Plain text", cursorLocation: 5))
    }

    func testTodoHiddenPrefixBounds() {
        let text = "Intro\n  - [ ] Subtask"
        let bounds = MarkdownStyler.todoHiddenPrefixBounds(forLineAt: 14, in: text)
        XCTAssertEqual(bounds?.lineStart, 6)
        XCTAssertEqual(bounds?.markerStart, 8)
        XCTAssertEqual(bounds?.bodyStart, 14)

        XCTAssertNil(MarkdownStyler.todoHiddenPrefixBounds(forLineAt: 2, in: text))
    }

    func testToggleInlineWrapperWrapsAndUnwrapsCleanly() {
        let wrap = MarkdownStyler.toggleInlineWrapper("**", in: "hello world", selection: NSRange(location: 0, length: 5))
        let afterWrap = ("hello world" as NSString).replacingCharacters(in: wrap.replacementRange, with: wrap.replacement)
        XCTAssertEqual(afterWrap, "**hello** world")
        XCTAssertEqual(wrap.newSelection, NSRange(location: 2, length: 5))

        let unwrap = MarkdownStyler.toggleInlineWrapper("**", in: afterWrap, selection: wrap.newSelection)
        let afterUnwrap = (afterWrap as NSString).replacingCharacters(in: unwrap.replacementRange, with: unwrap.replacement)
        XCTAssertEqual(afterUnwrap, "hello world")
        XCTAssertEqual(unwrap.newSelection, NSRange(location: 0, length: 5))

        let addItalic = MarkdownStyler.toggleInlineWrapper("*", in: afterWrap, selection: wrap.newSelection)
        let afterBoth = (afterWrap as NSString).replacingCharacters(in: addItalic.replacementRange, with: addItalic.replacement)
        XCTAssertEqual(afterBoth, "***hello*** world")
        XCTAssertEqual(addItalic.newSelection, NSRange(location: 3, length: 5))

        let removeItalic = MarkdownStyler.toggleInlineWrapper("*", in: afterBoth, selection: addItalic.newSelection)
        let backToBold = (afterBoth as NSString).replacingCharacters(in: removeItalic.replacementRange, with: removeItalic.replacement)
        XCTAssertEqual(backToBold, "**hello** world")
        XCTAssertEqual(removeItalic.newSelection, NSRange(location: 2, length: 5))
    }

    func testAllLineStylesLockToExact22ptBaselineGrid() {
        let sample = """
        # Heading One
        ## Heading Two
        ### Heading Three
        Plain body text
        - [ ] Unchecked todo
        - [x] Checked todo
        - Bullet item
        1. Ordered item
        Visit https://dg01docs.zoom.us/doc/HdUhwrzAQROmGeJ3Q7g6Lg and [Apple](https://apple.com)
        """
        let storage = NSTextStorage(string: sample)
        MarkdownStyler.applyStyling(to: storage)

        let nsText = sample as NSString
        nsText.enumerateSubstrings(
            in: NSRange(location: 0, length: nsText.length),
            options: [.byLines, .substringNotRequired]
        ) { _, lineRange, _, _ in
            guard lineRange.length > 0 else { return }
            let style = storage.attribute(.paragraphStyle, at: lineRange.location, effectiveRange: nil) as? NSParagraphStyle
            XCTAssertNotNil(style)
            XCTAssertEqual(style?.minimumLineHeight, MarkdownStyler.lineHeight)
            XCTAssertEqual(style?.maximumLineHeight, MarkdownStyler.lineHeight)
        }
    }

    func testInlineCodeProtectsAsterisksAndTildes() {
        let sample = "Use `a * b * c` and `~~raw~~` safely"
        let storage = NSTextStorage(string: sample)
        MarkdownStyler.applyStyling(to: storage)

        let nsText = sample as NSString
        let starIndex = nsText.range(of: "b").location
        let starFont = storage.attribute(.font, at: starIndex, effectiveRange: nil) as? NSFont
        XCTAssertNotNil(starFont)
        XCTAssertFalse(NSFontManager.shared.traits(of: starFont!).contains(.italicFontMask))

        let rawIndex = nsText.range(of: "raw").location
        let strike = storage.attribute(.strikethroughStyle, at: rawIndex, effectiveRange: nil) as? Int ?? 0
        XCTAssertEqual(strike, 0)
    }

    func testParseBareURLsAndMarkdownLinksAndIgnoreInlineCode() {
        let text = """
        Zoom doc: https://dg01docs.zoom.us/doc/HdUhwrzAQROmGeJ3Q7g6Lg
        Legacy http://example.org/path?a=1 and www.apple.com/macos
        Markdown [Apple](https://apple.com) and [Docs](www.swift.org/documentation)
        Ignore `https://inside-code.example.com` and notes.json
        """

        let links = MarkdownStyler.parseLinks(in: text)
        XCTAssertEqual(links.count, 5)

        XCTAssertEqual(links[0].url.absoluteString, "https://dg01docs.zoom.us/doc/HdUhwrzAQROmGeJ3Q7g6Lg")
        XCTAssertFalse(links[0].isMarkdownLink)

        XCTAssertEqual(links[1].url.absoluteString, "http://example.org/path?a=1")
        XCTAssertFalse(links[1].isMarkdownLink)

        XCTAssertEqual(links[2].url.absoluteString, "https://www.apple.com/macos")
        XCTAssertFalse(links[2].isMarkdownLink)

        XCTAssertEqual(links[3].url.absoluteString, "https://apple.com")
        XCTAssertTrue(links[3].isMarkdownLink)
        XCTAssertEqual((text as NSString).substring(with: links[3].clickableRange), "Apple")

        XCTAssertEqual(links[4].url.absoluteString, "https://www.swift.org/documentation")
        XCTAssertTrue(links[4].isMarkdownLink)
        XCTAssertEqual((text as NSString).substring(with: links[4].clickableRange), "Docs")
    }

    func testLinkStylingAppliesUnderlineAndMutesMarkdownSyntax() {
        let sample = "See [Design Spec](https://apple.com) or https://zoom.us and `https://ignored.test`"
        let storage = NSTextStorage(string: sample)
        MarkdownStyler.applyStyling(to: storage)

        let nsText = sample as NSString
        let labelIdx = nsText.range(of: "Design Spec").location
        let labelUnderline = storage.attribute(.underlineStyle, at: labelIdx, effectiveRange: nil) as? Int ?? 0
        XCTAssertEqual(labelUnderline, NSUnderlineStyle.single.rawValue)

        let bareIdx = nsText.range(of: "https://zoom.us").location
        let bareUnderline = storage.attribute(.underlineStyle, at: bareIdx, effectiveRange: nil) as? Int ?? 0
        XCTAssertEqual(bareUnderline, NSUnderlineStyle.single.rawValue)

        let codeIdx = nsText.range(of: "https://ignored.test").location
        let codeUnderline = storage.attribute(.underlineStyle, at: codeIdx, effectiveRange: nil) as? Int ?? 0
        XCTAssertEqual(codeUnderline, 0)
    }

    func testResolveURLNormalizesSchemesAndRejectsNonURLs() {
        XCTAssertEqual(MarkdownStyler.resolveURL(from: "https://apple.com")?.absoluteString, "https://apple.com")
        XCTAssertEqual(MarkdownStyler.resolveURL(from: "http://example.com/a")?.absoluteString, "http://example.com/a")
        XCTAssertEqual(MarkdownStyler.resolveURL(from: "www.apple.com")?.absoluteString, "https://www.apple.com")
        XCTAssertNil(MarkdownStyler.resolveURL(from: "notes.json"))
        XCTAssertNil(MarkdownStyler.resolveURL(from: "not a url"))
    }

    func testAttachmentManagerSaveLoadAndReferenceParsing() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("DeskNoteAttachTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempNotes = tempDir.appendingPathComponent("notes.json").path
        setenv("DESKNOTE_STORAGE_PATH", tempNotes, 1)
        defer { unsetenv("DESKNOTE_STORAGE_PATH") }

        let img = NSImage(size: NSSize(width: 64, height: 48), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            return true
        }
        let filename = try XCTUnwrap(AttachmentManager.saveImage(img))
        XCTAssertTrue(filename.hasSuffix(".png"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: AttachmentManager.url(for: filename).path))

        let loaded = AttachmentManager.loadImage(named: filename)
        XCTAssertNotNil(loaded)

        let md = "Sketch:\n![image](attachment://\(filename))\nDone"
        XCTAssertEqual(AttachmentManager.referencedFilenames(in: md), [filename])
    }

    @MainActor
    func testMarkdownTextViewCaretHeightMatchesFontSize() {
        let textView = makeLiveTextView(width: 280, height: 120)
        textView.setPlainText("# Heading\nBody line")

        // On body line (13.5pt font), caret should match ~17pt optical font height, NOT stretch to 22pt lineHeight
        textView.setSelectedRange(NSRange(location: 14, length: 0))
        let lineRect = NSRect(x: 20, y: 22, width: 1, height: MarkdownStyler.lineHeight)
        let bodyCaret = textView.adjustedInsertionPointRect(from: lineRect)
        XCTAssertLessThan(bodyCaret.height, MarkdownStyler.lineHeight - 3.0)
        XCTAssertGreaterThan(bodyCaret.height, 14.0)
        XCTAssertEqual(bodyCaret.maxY, lineRect.maxY, accuracy: 0.01)

        // On H1 heading line (17.5pt font), caret scales up taller than body caret while staying <= 22pt
        textView.setSelectedRange(NSRange(location: 5, length: 0))
        let headingCaret = textView.adjustedInsertionPointRect(from: lineRect)
        XCTAssertGreaterThan(headingCaret.height, bodyCaret.height)
        XCTAssertLessThanOrEqual(headingCaret.height, MarkdownStyler.lineHeight)
    }

    @MainActor
    func testMarkdownTextViewAutoConvertBracketsAndInlineImageRoundtrip() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("DeskNoteEditorTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        setenv("DESKNOTE_STORAGE_PATH", tempDir.appendingPathComponent("notes.json").path, 1)
        defer { unsetenv("DESKNOTE_STORAGE_PATH") }

        let textView = makeLiveTextView(width: 280, height: 200)
        textView.setPlainText("【】")
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        textView.insertText(" ", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(textView.string, "- [ ] ")
        XCTAssertEqual(textView.selectedRange().location, 6)

        // Inline image insertion & Markdown roundtrip
        let img = NSImage(size: NSSize(width: 80, height: 60), flipped: false) { rect in
            NSColor.systemOrange.setFill()
            rect.fill()
            return true
        }
        let filename = try XCTUnwrap(AttachmentManager.saveImage(img))
        textView.insertInlineImage(filename: filename)
        let exported = textView.exportMarkdown()
        XCTAssertTrue(exported.contains("![image](attachment://\(filename))"))

        // Reloading exported Markdown preserves attachment & roundtrips identically
        let textView2 = makeLiveTextView(width: 280, height: 200)
        textView2.setPlainText(exported)
        XCTAssertEqual(textView2.exportMarkdown(), exported)
    }

    @MainActor
    func testMarkdownTextViewLinkEndOfLineClickDoesNotTriggerLink() {
        let textView = makeLiveTextView(width: 280, height: 120)
        textView.setPlainText("https://apple.com")
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)

        let links = MarkdownStyler.parseLinks(in: textView.string)
        XCTAssertEqual(links.count, 1)
        let rects = textView.linkRects(for: links[0])
        XCTAssertEqual(rects.count, 1)

        let centerPoint = NSPoint(x: rects[0].midX, y: rects[0].midY)
        XCTAssertEqual(textView.hitLinkItem(at: centerPoint)?.url.absoluteString, "https://apple.com")

        let pastEndPoint = NSPoint(x: rects[0].maxX + 2.0, y: rects[0].midY)
        XCTAssertNil(textView.hitLinkItem(at: pastEndPoint))

        let rightEdgePoint = NSPoint(x: rects[0].maxX - 0.5, y: rects[0].midY)
        XCTAssertNil(textView.hitLinkItem(at: rightEdgePoint))
    }

    @MainActor
    func testMarkdownTextViewAtomicBackspaceAndArrowNavigation() {
        let textView = makeLiveTextView(width: 280, height: 120)
        textView.setPlainText("- [ ] Ship DeskNote")
        textView.setSelectedRange(NSRange(location: 6, length: 0))

        textView.deleteBackward(nil)
        XCTAssertEqual(textView.string, "Ship DeskNote")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))

        textView.setPlainText("- Bullet item")
        textView.setSelectedRange(NSRange(location: 2, length: 0))
        textView.deleteBackward(nil)
        XCTAssertEqual(textView.string, "Bullet item")
        XCTAssertEqual(textView.selectedRange(), NSRange(location: 0, length: 0))

        textView.setPlainText("Line 1\n- [ ] Task")
        textView.setSelectedRange(NSRange(location: 6, length: 0))
        textView.moveRight(nil)
        XCTAssertEqual(textView.selectedRange().location, 13)
        textView.moveLeft(nil)
        XCTAssertEqual(textView.selectedRange().location, 6)
    }

    @MainActor
    func testMarkdownTextViewPasteForcesPlainText() {
        let textView = makeLiveTextView(width: 280, height: 120)
        let rich = NSAttributedString(
            string: "https://apple.com",
            attributes: [
                .font: NSFont.boldSystemFont(ofSize: 28),
                .backgroundColor: NSColor.systemYellow
            ]
        )
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([rich])

        textView.setPlainText("")
        textView.paste(nil)

        XCTAssertEqual(textView.string, "https://apple.com")
        let pastedFont = textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        XCTAssertEqual(pastedFont?.pointSize ?? 0, MarkdownStyler.bodyFontSize, accuracy: 0.01)
        let pastedBg = textView.textStorage?.attribute(.backgroundColor, at: 0, effectiveRange: nil)
        XCTAssertNil(pastedBg)
    }

    func testHeadingPreservesFontSizeWithInlineItalic() {
        let sample = "# Hello *world*"
        let storage = NSTextStorage(string: sample)
        MarkdownStyler.applyStyling(to: storage)

        let nsText = sample as NSString
        let worldIndex = nsText.range(of: "world").location
        let font = storage.attribute(.font, at: worldIndex, effectiveRange: nil) as? NSFont
        XCTAssertNotNil(font)
        XCTAssertEqual(font?.pointSize ?? 0, 17.5, accuracy: 0.01)
        XCTAssertTrue(NSFontManager.shared.traits(of: font!).contains(.italicFontMask))
    }

    func testTypingAttributesMatchHeadingContext() {
        let sample = "# Title\nBody"
        let storage = NSTextStorage(string: sample)
        MarkdownStyler.applyStyling(to: storage)

        let headingAttrs = MarkdownStyler.typingAttributes(at: 7, in: storage)
        let headingFont = headingAttrs[.font] as? NSFont
        XCTAssertEqual(headingFont?.pointSize ?? 0, 17.5, accuracy: 0.01)

        let bodyAttrs = MarkdownStyler.typingAttributes(at: 12, in: storage)
        let bodyFont = bodyAttrs[.font] as? NSFont
        XCTAssertEqual(bodyFont?.pointSize ?? 0, MarkdownStyler.bodyFontSize, accuracy: 0.01)
    }

    func testTitleSummaryStripsLeadingMarkdown() {
        XCTAssertEqual(Note(content: "# Weekly goals\nDetails").titleSummary, "Weekly goals")
        XCTAssertEqual(Note(content: "- [ ] Ship DeskNote").titleSummary, "Ship DeskNote")
        XCTAssertEqual(Note(content: "1. Review PR").titleSummary, "Review PR")
        XCTAssertEqual(Note(content: "   \n\n").titleSummary, "Untitled note")
    }

    func testNoteCardRelativeTimestampFormatter() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 15, minute: 30, second: 0)))

        // Just now (< 1m)
        XCTAssertEqual(NoteCardFormatter.relativeTimestamp(for: now.addingTimeInterval(-12), relativeTo: now, calendar: calendar), "Just now")
        // Minutes ago
        XCTAssertEqual(NoteCardFormatter.relativeTimestamp(for: now.addingTimeInterval(-5 * 60), relativeTo: now, calendar: calendar), "5m ago")
        // Hours ago (same day)
        XCTAssertEqual(NoteCardFormatter.relativeTimestamp(for: now.addingTimeInterval(-3 * 3600), relativeTo: now, calendar: calendar), "3h ago")
        // Yesterday
        let yesterday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 21, minute: 0)))
        XCTAssertEqual(NoteCardFormatter.relativeTimestamp(for: yesterday, relativeTo: now, calendar: calendar), "Yesterday")
        // Earlier this year
        let earlier = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 9, minute: 0)))
        XCTAssertEqual(NoteCardFormatter.relativeTimestamp(for: earlier, relativeTo: now, calendar: calendar), "Dec 20")
        // Prior year
        let priorYear = try XCTUnwrap(calendar.date(from: DateComponents(year: 2025, month: 12, day: 26, hour: 9, minute: 0)))
        XCTAssertEqual(NoteCardFormatter.relativeTimestamp(for: priorYear, relativeTo: now, calendar: calendar), "Dec 26, 2025")
    }

    func testNoteCardBodyExcerptStripsMarkdownAndAttachmentTokens() {
        let content = """
        # Weekly design sync
        - [ ] Review **Liquid Glass** buttons
        - Check [Apple](https://apple.com) docs and `notes.json`
        ![image](attachment://sample-123.png)
        - Third line should be omitted
        """

        let excerpt = NoteCardFormatter.bodyExcerpt(from: content)
        XCTAssertEqual(excerpt, "Review Liquid Glass buttons\nCheck Apple docs and notes.json")
        XCTAssertEqual(NoteCardFormatter.firstAttachmentFilename(in: content), "sample-123.png")

        // Single-line note has no body excerpt
        XCTAssertNil(NoteCardFormatter.bodyExcerpt(from: "# Only title"))
        XCTAssertNil(NoteCardFormatter.bodyExcerpt(from: "   \n\n"))
    }

    func testDrawingStorageSaveLoadAndRenderProducesOpaquePixelsAtStrokeLocation() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("DeskNoteDrawingTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        setenv("DESKNOTE_STORAGE_PATH", tempDir.appendingPathComponent("notes.json").path, 1)
        defer { unsetenv("DESKNOTE_STORAGE_PATH") }

        let stroke = DrawingStroke(
            tool: .fountainPen,
            color: .inkBlack,
            baseWidth: 6.0,
            points: [
                DrawingPoint(x: 40, y: 30, widthFactor: 1.0),
                DrawingPoint(x: 120, y: 30, widthFactor: 1.0),
                DrawingPoint(x: 200, y: 30, widthFactor: 1.0)
            ]
        )
        let doc = DrawingDocument(canvasWidth: 240, canvasHeight: 200, strokes: [stroke])

        let filename = try XCTUnwrap(DrawingStorageManager.saveDocument(doc, existingFilename: nil))
        XCTAssertTrue(filename.hasSuffix(".drawing.json"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: DrawingStorageManager.url(for: filename).path))

        let loadedDoc = try XCTUnwrap(DrawingStorageManager.loadDocument(named: filename))
        XCTAssertEqual(loadedDoc.strokes.count, 1)

        let renderedPreview = await DrawingStorageManager.loadAndRenderPreview(
            named: filename,
            targetSize: CGSize(width: 240, height: 200)
        )
        let preview = try XCTUnwrap(renderedPreview)
        XCTAssertNotNil(DrawingStorageManager.cachedPreview(named: filename))

        let cgImage = try XCTUnwrap(preview.cgImage(forProposedRect: nil, context: nil, hints: nil))
        XCTAssertEqual(cgImage.width, 480)
        XCTAssertEqual(cgImage.height, 400)

        let data = try XCTUnwrap(cgImage.dataProvider?.data)
        let ptr = CFDataGetBytePtr(data)!
        let bytesPerRow = cgImage.bytesPerRow

        let strokeOffset = 60 * bytesPerRow + 240 * 4
        let strokeAlpha = ptr[strokeOffset + 3]
        XCTAssertGreaterThan(strokeAlpha, 200, "Rendered drawing preview must contain opaque stroke pixels at (120, 30)")

        let emptyOffset = 340 * bytesPerRow + 240 * 4
        let emptyAlpha = ptr[emptyOffset + 3]
        XCTAssertEqual(emptyAlpha, 0, "Empty region at (120, 170) must remain transparent (verifying top-left orientation)")
    }

    func testDrawingStoragePreservesAndRendersScrolledStrokeBeyondViewportHeight() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("DeskNoteScrolledDrawingTest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        setenv("DESKNOTE_STORAGE_PATH", tempDir.appendingPathComponent("notes.json").path, 1)
        defer { unsetenv("DESKNOTE_STORAGE_PATH") }

        let stroke = DrawingStroke(
            tool: .fountainPen,
            color: .inkBlue,
            baseWidth: 6.0,
            points: [
                DrawingPoint(x: 40, y: 350, widthFactor: 1.0),
                DrawingPoint(x: 120, y: 350, widthFactor: 1.0),
                DrawingPoint(x: 200, y: 350, widthFactor: 1.0)
            ]
        )
        let doc = DrawingDocument(canvasWidth: 240, canvasHeight: 200, strokes: [stroke])

        let filename = try XCTUnwrap(DrawingStorageManager.saveDocument(doc, existingFilename: nil))
        let rendered = await DrawingStorageManager.loadAndRenderPreview(
            named: filename,
            targetSize: CGSize(width: 240, height: 200)
        )
        let preview = try XCTUnwrap(rendered)
        XCTAssertGreaterThanOrEqual(preview.size.height, 374, "Preview height must expand to include scrolled strokes beyond viewport height")

        let cgImage = try XCTUnwrap(preview.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let data = try XCTUnwrap(cgImage.dataProvider?.data)
        let ptr = CFDataGetBytePtr(data)!
        let bytesPerRow = cgImage.bytesPerRow

        let strokeOffset = 700 * bytesPerRow + 240 * 4
        let strokeAlpha = ptr[strokeOffset + 3]
        XCTAssertGreaterThan(strokeAlpha, 200, "Scrolled stroke at document y=350 must render opaque pixels without truncation")
    }

    @MainActor
    func testDrawingCanvasMoveSelectedStrokesUpdatesDocumentCoordinates() throws {
        let stroke1 = DrawingStroke(
            tool: .fountainPen,
            color: .inkBlack,
            baseWidth: 3.0,
            points: [
                DrawingPoint(x: 20, y: 30, widthFactor: 1.0),
                DrawingPoint(x: 80, y: 50, widthFactor: 1.0)
            ]
        )
        let stroke2 = DrawingStroke(
            tool: .pencil,
            color: .inkRed,
            baseWidth: 2.2,
            points: [
                DrawingPoint(x: 150, y: 120, widthFactor: 1.0),
                DrawingPoint(x: 190, y: 140, widthFactor: 1.0)
            ]
        )

        let canvas = DeskNoteDrawingCanvasNSView(initialFilename: nil, onFilenameChanged: { _ in })
        canvas.setStrokesForTesting([stroke1, stroke2], selectedIDs: [stroke1.id])
        canvas.translateSelectedStrokes(dx: 45, dy: 30)

        let updated = canvas.currentStrokesForTesting
        XCTAssertEqual(updated.count, 2)
        XCTAssertEqual(updated[0].points[0].x, 65, accuracy: 0.01)
        XCTAssertEqual(updated[0].points[0].y, 60, accuracy: 0.01)
        XCTAssertEqual(updated[0].points[1].x, 125, accuracy: 0.01)
        XCTAssertEqual(updated[0].points[1].y, 80, accuracy: 0.01)
        XCTAssertEqual(updated[1].points[0].x, 150, accuracy: 0.01)
        XCTAssertEqual(updated[1].points[0].y, 120, accuracy: 0.01)
    }

    @MainActor
    func testStickyMarkdownEditorWrapsChineseTodoWithinRightMarginAcrossResizes() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("DeskNoteResizeWrap-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        setenv("DESKNOTE_STORAGE_PATH", tempDir.appendingPathComponent("notes.json").path, 1)
        defer { unsetenv("DESKNOTE_STORAGE_PATH") }

        let img = NSImage(size: NSSize(width: 240, height: 320), flipped: false) { rect in
            NSColor.systemMint.setFill()
            rect.fill()
            return true
        }
        let imgFilename = try XCTUnwrap(AttachmentManager.saveImage(img))

        let sample = """
        - [ ] 我觉得还是应该支持更多的样式
        - [ ] 还是可以更加不一样一些，今天和明天的感觉，纯照片形态也可以，纯画的形态也可以。
        - [ ] 我觉得还可以更好一些
        ![image](attachment://\(imgFilename))
        """

        let store = NoteStore(storageURL: tempDir.appendingPathComponent("notes.json"))
        let manager = StickyNoteWindowManager(store: store)
        let note = store.createNote(
            content: sample,
            frame: NoteFrame(x: 200, y: 200, width: 360, height: 420),
            tint: .mint
        )
        store.updatePaperStyle(id: note.id, style: .scalloped)
        store.updatePaperPattern(id: note.id, pattern: .lined)
        manager.openOrFocusNote(id: note.id, autoFocus: false)
        let panel = try XCTUnwrap(manager.panel(for: note.id))
        defer { manager.deleteNote(id: note.id) }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))

        func findScrollView(in view: NSView) -> NSScrollView? {
            if let sv = view as? NSScrollView { return sv }
            for sub in view.subviews {
                if let found = findScrollView(in: sub) { return found }
            }
            return nil
        }

        let contentView = try XCTUnwrap(panel.contentView)
        let scrollView = try XCTUnwrap(findScrollView(in: contentView))
        let textView = try XCTUnwrap(scrollView.documentView as? MarkdownTextView)
        let layoutManager = try XCTUnwrap(textView.layoutManager)
        let textContainer = try XCTUnwrap(textView.textContainer)

        for panelWidth in [CGFloat(320), 420, 350, 290] {
            var frame = panel.frame
            frame.size.width = panelWidth
            panel.setFrame(frame, display: true)
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.08))
            layoutManager.ensureLayout(for: textContainer)

            let paperWidth = panel.visiblePaperRectInWindow.width
            XCTAssertEqual(scrollView.bounds.width, paperWidth, accuracy: 2.0, "ScrollView width must match paper width")

            let glyphCount = layoutManager.numberOfGlyphs
            XCTAssertGreaterThan(glyphCount, 0)

            var glyphIndex = 0
            while glyphIndex < glyphCount {
                var effectiveRange = NSRange(location: 0, length: 0)
                let usedRect = layoutManager.lineFragmentUsedRect(forGlyphAt: glyphIndex, effectiveRange: &effectiveRange)
                let rightEdgeInScrollView = textView.frame.origin.x + textView.textContainerOrigin.x + usedRect.maxX
                XCTAssertLessThanOrEqual(
                    rightEdgeInScrollView,
                    scrollView.bounds.width - 18.0,
                    "At panelWidth \(panelWidth) (paper=\(paperWidth)): line \(effectiveRange) right edge \(rightEdgeInScrollView) exceeded \(scrollView.bounds.width - 18.0)"
                )
                glyphIndex = NSMaxRange(effectiveRange)
            }
        }
    }

    @MainActor
    private func makeLiveTextView(width: CGFloat, height: CGFloat) -> MarkdownTextView {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: width - 28, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        let textView = MarkdownTextView(frame: NSRect(x: 0, y: 0, width: width, height: height), textContainer: container)
        return textView
    }
}
