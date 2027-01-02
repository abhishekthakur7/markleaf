import AppKit
import MarkdownCore
@testable import MarkdownEditor
import Testing

/// Sections whose pictures are far taller than their source, so that a line taken for the wrong kind
/// of block shows in how long the scroll bar says the document is.
private func picturedSections(_ count: Int, words: Int = 1) -> String {
    (1...count).map { section in
        """
        Paragraph \(section). \(String(repeating: "Some words. ", count: words))

        ![picture](missing-\(section).png)

        | a | b |
        |---|---|
        | 1 | 2 |

        """
    }.joined(separator: "\n")
}

private func paragraphs(_ word: String, _ count: Int) -> String {
    (1...count).map { "\(word) \($0).\n\n" }.joined()
}

private let longer = String(repeating: "Longer ", count: 20)

@MainActor
@Suite struct EditFollowingTests {
    /// How much of the document the scroll bar of the rendered pane says is in view, from the start.
    private func proportionInView(_ document: DocumentProbe) async throws -> CGFloat {
        let pane = document.controller.preview ?? document.controller.primary
        pane.scrollToCharacter(0)
        try await document.settle()
        return try #require(pane.scrollView.verticalScroller?.knobProportion)
    }

    private func expectScrollBar(of document: DocumentProbe, asWhenOpened mode: EditorMode) async throws {
        let opened = await openDocument(document.controller.text, mode: mode)
        let expected = try await proportionInView(opened)
        let proportion = try await proportionInView(document)
        #expect(abs(proportion / expected - 1) < 0.05, "\(proportion) in view, \(expected) when opened")
    }

    @Test(arguments: [EditorMode.live, .source])
    func pastedLinesTakeTheRoomTheyDoWhenOpened(mode: EditorMode) async throws {
        let text = picturedSections(60)
        // Two lines, so that it can count as too long to edit live.
        let document = await openDocument("\n", liveEditLineLimit: mode == .source ? 0 : nil)
        await document.controller.setPresentation(.editing)
        document.type(text)
        #expect(await waitUntil { mode == .live || document.controller.preview?.text == document.controller.text })
        try await expectScrollBar(of: document, asWhenOpened: mode)
    }

    /// A preview takes the edits made within a moment of each other together, and here the second moves
    /// what the first one typed.
    @Test func linesTypedBeforeAnEditFurtherUpTakeTheRoomTheyDoWhenOpened() async throws {
        // Table rows after the first have no height, which is what moved lines would be taken for.
        let text = "Intro.\n\n| a | b |\n|---|---|\n" + String(repeating: "| 1 | 2 |\n", count: 300) + "\n```\ncode\n```\n"
        let document = await openDocument(text, mode: .source)
        document.placeCaret(at: offset(of: "code\n", in: text))
        document.type(String(repeating: "code\n", count: 200))
        document.placeCaret(at: offset(of: "Intro.", in: text))
        document.type(String(repeating: "Some words. ", count: 170))
        #expect(await waitUntil { document.controller.preview?.text == document.controller.text })
        try await expectScrollBar(of: document, asWhenOpened: .source)
    }

    /// An unclosed fence turns everything below it into code. In a text over the size that an edit
    /// waits to have parsed, that is only known once a background parse has finished.
    @Test(arguments: [1, 250])
    func linesBelowATypedFenceTakeTheRoomOfCode(wordsPerParagraph: Int) async throws {
        let text = "Intro.\n\n" + picturedSections(60, words: wordsPerParagraph)
        let document = await openDocument(text, mode: .live)
        document.placeCaret(at: 0)
        document.type("~~~\n")
        #expect(document.isSettled == (text.utf16.count < 100_000))
        #expect(await waitUntil { document.isSettled })
        try await expectScrollBar(of: document, asWhenOpened: .live)
    }

    @Test func aPreviewOpenedBeforeAnEditWasParsedDoesNotLeaveItThatWay() async {
        let text = "Intro.\n\n" + picturedSections(60, words: 250)
        let document = await openDocument(text, mode: .live, liveEditLineLimit: MarkdownParser.lineCount(of: text))
        document.placeCaret(at: 0)
        document.type("~~~\n")
        #expect(!document.isSettled)
        // The line typed takes the text over the limit, so editing it again is beside a preview.
        await document.controller.setPresentation(.reading)
        await document.controller.setPresentation(.editing)
        await document.controller.setPresentation(.reading)
        #expect(await waitUntil { document.isSettled })
    }

    /// A step of undo, such as taking back text that was dragged elsewhere, can make several edits
    /// before any of them is drawn.
    @Test func linesBelowTwoEditsTakenBackAtOnceAreDrawnAsTheyWere() async throws {
        let above = paragraphs("Above", 5)
        let text = above + "```\ncode\n```\n\n" + paragraphs("Below", 8)
        let document = await openDocument(text, mode: .live, height: 900)
        func fonts() -> [NSFont?] {
            document.renderNow()
            return document.builtLines.map {
                $0.length > 0 ? $0.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
            }
        }
        let before = fonts()
        let textView = document.controller.primary.textView
        let history = try #require(document.controller.undoManager)
        history.beginUndoGrouping()
        let kept = paragraphs("Above", 1).utf16.count
        textView.insertText("", replacementRange: NSRange(location: kept, length: above.utf16.count - kept))
        textView.insertText("", replacementRange: NSRange(location: offset(of: "```\n\nBelow", in: textView.string), length: 3))
        history.endUndoGrouping()
        _ = fonts()

        document.undo()
        try await document.settle()
        // Where the caret is, syntax shows.
        document.placeCaret(at: 0)
        #expect(document.controller.text == text)
        #expect(fonts() == before)
    }

    /// Edits the source at several places at once, as Replace All does: to the view that is one change
    /// from the first to the last of them, and it leaves the source scrolled where it was.
    private func insert(_ string: String, before needles: [String], in document: DocumentProbe) throws {
        let textView = document.controller.primary.textView
        let storage = try #require(textView.textStorage)
        let ranges = needles.map { NSRange(location: offset(of: $0, in: textView.string), length: 0) }
        let strings = needles.map { _ in string }
        try #require(textView.shouldChangeText(inRanges: ranges.map(NSValue.init), replacementStrings: strings))
        storage.beginEditing()
        for range in ranges.reversed() {
            storage.replaceCharacters(in: range, with: string)
        }
        storage.endEditing()
        textView.didChangeText()
    }

    private func waitForPreview(of document: DocumentProbe) async throws {
        #expect(await waitUntil { document.controller.preview?.text == document.controller.text })
        try await document.settle()
    }

    @Test func afterAPasteThatScrollsTheSourceThePreviewShowsTheSamePlace() async throws {
        let document = await openDocument(paragraphs("Paragraph", 200), mode: .source)
        document.scrollToCharacter(offset(of: "Paragraph 50.", in: document.controller.text))
        try await document.settle()
        let caret = offset(of: "Paragraph 55.", in: document.controller.text)
        document.placeCaret(at: caret)
        document.type(paragraphs("Pasted", 100))
        try await waitForPreview(of: document)
        #expect(document.topCharacterOffset > caret)
        let preview = document.previewTopCharacterOffset
        #expect(preview == document.topCharacterOffset, "preview at \(preview ?? -1), source at \(document.topCharacterOffset)")
    }

    /// The preview is scrolled by itself, and the source stays where it is while it is edited. A
    /// window that was resized remembers what was at the top, which an edit has to make it forget.
    @Test(arguments: [
        ("Paragraph 100.", longer, ["Paragraph 5.", "Paragraph 190."], false, "Paragraph 100."),
        ("Paragraph 100.", longer, ["Paragraph 5."], true, "Paragraph 100."),
        ("Paragraph 1.", "# Title\n\n" + paragraphs("Inserted", 3), ["Paragraph 1."], false, "# Title"),
    ])
    func thePreviewKeepsItsPlaceThroughEdits(
        place: String, inserted: String, before needles: [String], resizing: Bool, shows expected: String
    ) async throws {
        let document = await openDocument(paragraphs("Paragraph", 200), mode: .source)
        let preview = try #require(document.controller.preview)
        preview.scrollToCharacter(offset(of: place, in: preview.text))
        try await document.settle()
        if resizing {
            document.resizeWindow(width: 700, height: 600)
        }
        try insert(inserted, before: needles, in: document)
        try await waitForPreview(of: document)
        if resizing {
            document.resizeWindow(width: 900, height: 600)
        }
        let shown = (preview.text as NSString).substring(from: preview.currentTopLineOffset)
        #expect(shown.hasPrefix(expected), "shows \(shown.prefix(20))")
    }
}
