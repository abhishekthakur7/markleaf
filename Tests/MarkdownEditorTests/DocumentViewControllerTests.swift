import AppKit
@testable import MarkdownEditor
import Observation
import Testing

private let embed = "\u{FFFC}"
private let sample = "# Title\n\nSome **bold** text.\n\n- item\n"
private let table = "| a | b |\n|---|---|\n| 1 | 2 |\n"

/// The margin a view 900 wide would have, which it asks for again only when told to.
@MainActor
private final class AskedMargin {
    private(set) var width: CGFloat = 0
    private let controller: DocumentViewController

    init(of controller: DocumentViewController) {
        self.controller = controller
        ask()
    }

    private func ask() {
        withObservationTracking {
            width = controller.leadingMargin(forWidth: 900)
        } onChange: {
            Task { @MainActor in self.ask() }
        }
    }
}

@MainActor
@Suite struct DocumentViewControllerTests {
    @Test(arguments: [
        (sample, "Title", "# Title\n\nSome bold text.\n\nitem\n"),
        (sample, "bold", "Title\n\nSome **bold** text.\n\nitem\n"),
        (sample, "item", "Title\n\nSome bold text.\n\n- item\n"),
        ("intro\n\n" + table, "intro", "intro\n\n" + embed),
        ("intro\n\n" + table, "| 1", "intro\n\n" + table),
        ("Some **bold** text.\r", nil, "Some bold text.\r"),
        ("```\ncode\n", nil, "```\ncode\n"),
        ("```\ncode\n```\n", nil, "code\n"),
        ("- ```\n  code\n", nil, "code\n"),
    ])
    func liveEditingShowsSyntaxOnlyInTheBlockBeingEdited(text: String, caretAt: String?, displayed: String) async {
        let document = await openDocument(text, mode: .live)
        document.placeCaret(at: caretAt.map { offset(of: $0, in: text) } ?? text.utf16.count)
        #expect(document.displayedText == displayed)
        #expect(document.usesViewportLayout)
    }

    @Test(arguments: [("one\r\ntwo", "one\ntwo\nthree", false), ("one\rtwo\rthree", "one", true)])
    func howADocumentIsEditedGoesByItsLinesWhenEditingStarts(
        opened: String, rewritten: String, startsBesideAPreview: Bool
    ) async {
        let document = await openDocument(opened, mode: .live, liveEditLineLimit: 2)
        #expect((document.previewText != nil) == startsBesideAPreview)
        document.selectAll()
        document.type(rewritten)
        #expect((document.previewText != nil) == startsBesideAPreview)

        await document.controller.setPresentation(.reading)
        await document.controller.setPresentation(.editing)
        #expect((document.previewText != nil) != startsBesideAPreview)
    }

    @Test(arguments: [EditorMode.live, .source, .plain(isEditable: true)])
    func theMarginReportedClearEndsWhereTheTextStarts(mode: EditorMode) async throws {
        let document = await openDocument(
            sample, mode: mode.kind == .plainText ? .plain(isEditable: false) : .read,
            liveEditLineLimit: mode == .source ? 1 : nil
        )
        let controller = document.controller
        func margin(width: CGFloat = 900) -> CGFloat { controller.leadingMargin(forWidth: width) }
        let asked = AskedMargin(of: controller)

        func expectMarginUpToTheText(width: CGFloat = 900) throws {
            let textStart = try #require(document.position(ofLineAt: 0)).x
            #expect(abs(margin(width: width) - textStart) < 1)
        }
        /// In the split, source text is at the edge and nothing is clear there.
        func expectMarginWhileEditing() async throws {
            #expect(await waitUntil { asked.width == margin() })
            if mode == .source {
                #expect(asked.width == 0)
            } else {
                try expectMarginUpToTheText()
            }
        }
        try expectMarginUpToTheText()

        await controller.setPresentation(.editing)
        try await expectMarginWhileEditing()
        controller.style = DocumentStyle(design: .editorial)
        try await expectMarginWhileEditing()
        await controller.setPresentation(.reading)
        #expect(await waitUntil { asked.width == margin() })
        try expectMarginUpToTheText()

        document.resizeWindow(width: 700, height: 600)
        try expectMarginUpToTheText(width: 700)
        document.useScrollBarThatTakesRoom()
        document.renderNow()
        try expectMarginUpToTheText(width: 700)
    }

    /// Built lines add up to far more than the text itself when a long document is read, and take
    /// long to scroll back over.
    @Test(arguments: [EditorMode.read, .live, .source])
    func linesOfALongDocumentAreHeldOnlyNearTheView(mode: EditorMode) async throws {
        let text = unevenDocument(sections: 1500)
        let document = await openDocument(text, mode: mode)
        weak let firstLine = document.topLine
        #expect(firstLine != nil)

        var topCharacter = 0
        while firstLine != nil, topCharacter < text.utf16.count / 2 {
            let previous = topCharacter
            autoreleasepool {
                document.scroll(toY: document.scrollOffset + document.viewportHeight)
                document.renderNow()
            }
            topCharacter = document.topCharacterOffset
            try #require(topCharacter > previous)
            try? await Task.sleep(for: .milliseconds(1))
            #expect(document.topCharacterOffset == topCharacter)
        }
        #expect(firstLine == nil)
    }

    private static let longText: String = {
        let filler = String(repeating: "More words to parse. ", count: 130)
        return (1...40).map { "Paragraph \($0) with **bold**. \(filler)\n" }.joined(separator: "\n")
    }()

    /// Leaves `document` editing with a change that is still being parsed in the background: an
    /// unclosed fence turns everything after it into code, which in a text this long takes more
    /// parsing than an edit waits for.
    private func makeFarReachingEdit(in document: DocumentProbe) async {
        await document.controller.setPresentation(.editing)
        document.placeCaret(at: offset(of: "Paragraph 3 ", in: Self.longText))
        document.type("~~~\n")
    }

    @Test(arguments: ["", "let more = 1\n"])
    func farReachingEditShowsInFullOnceTheTextIsParsed(typedMeanwhile: String) async {
        let document = await openDocument(Self.longText)
        await makeFarReachingEdit(in: document)
        document.type(typedMeanwhile)
        document.placeCaret(at: 0)
        #expect(!document.isSettled)
        #expect(document.displayedText.contains("Paragraph 9 with bold."))

        #expect(await waitUntil { document.isSettled })
        let reopened = await openDocument(document.controller.text, mode: .live)
        #expect(document.displayedText == reopened.displayedText)
        #expect(document.displayedText.contains("Paragraph 9 with **bold**."))
    }

    @Test func longDocumentsAreEditedAsSourceBesideAPreviewThatFollows() async {
        let document = await openDocument(sample, mode: .source)
        #expect(document.displayedText == sample)
        #expect(document.previewText == "Title\n\nSome bold text.\n\nitem\n")

        document.placeCaret(at: offset(of: "text", in: sample))
        document.type("*new* ")
        #expect(await waitUntil { document.previewText == "Title\n\nSome bold new text.\n\nitem\n" })

        document.type("*more* ")
        // Queued from within the preview's last update, this is typed after that update is over and
        // before whoever is leaving the editor carries on.
        let preview = document.controller.preview
        preview?.onReparse = { [weak preview] _, _, _ in
            preview?.onReparse = nil
            DispatchQueue.main.async { document.type("*last* ") }
        }
        await document.controller.setPresentation(.reading)
        #expect(document.previewText == nil)
        #expect(document.displayedText == "Title\n\nSome bold new more last text.\n\nitem\n")
    }

    @Test(arguments: [
        ("# top\n\n```sh\n# comment\n```\n# after\n", ["# top", "# after"], false),
        ("~~~\n# comment\n~~~\n# after\n", ["# after"], false),
        ("````\n```\n~~~~\n# comment\n````\n# after\n", ["# after"], false),
        // The fence that closes the block of a list item opens none.
        ("- ```\n  code\n  ```\n# after\n", ["# after"], false),
        ("intro\n\n# after\n", ["# after"], true),
    ])
    func sourceLinesInsideAFencedBlockAreNotDrawnAsHeadings(text: String, headings: [String], fenceTypedAbove: Bool) async {
        let document = await openDocument(text, mode: .source)
        #expect(document.strongSourceLines == headings)
        guard fenceTypedAbove else { return }

        document.placeCaret(at: 0)
        document.type("```\n")
        #expect(document.strongSourceLines == [])
        // An undone edit is drawn in a later turn.
        document.undo()
        #expect(await waitUntil { document.strongSourceLines == headings })
    }

    /// Blocks whose rendered height is far from their source height, which is what makes
    /// unvisited parts of a document hard to estimate.
    private static let mixedDocument = (1...150).map { section in
        """
        ## Section \(section)

        Paragraph \(section) with **some** words and a [link](https://example.com) in it.

        | a | b |
        |---|---|
        | 1 | 2 |
        | 3 | 4 |

        ```
        code \(section)
        more code
        ```

        """
    }.joined(separator: "\n")

    @Test(arguments: [EditorMode.live, .source])
    func editingKeepsThePlace(mode: EditorMode) async {
        let text = Self.mixedDocument
        let document = await openDocument(text, liveEditLineLimit: mode == .source ? 1 : nil)
        let target = offset(of: "## Section 90\n", in: text)
        document.scrollToCharacter(target)
        document.renderNow()
        #expect(document.topCharacterOffset == target)

        await document.controller.setPresentation(.editing)
        document.renderNow()
        #expect(document.topCharacterOffset == target)
        if mode == .source {
            #expect(document.previewTopCharacterOffset == target)
        }

        document.placeCaret(at: offset(of: "Paragraph 90 ", in: text))
        document.renderNow()
        #expect(document.topCharacterOffset == target)
        document.type("typed ")
        document.renderNow()
        #expect(document.controller.text.contains("typed Paragraph 90 "))
        #expect(document.topCharacterOffset == target)

        var place = target
        if mode == .source {
            // The preview goes where the source is scrolled to.
            place = offset(of: "## Section 40\n", in: text)
            document.scrollToCharacter(place)
            #expect(await waitUntil { document.previewTopCharacterOffset == place })
        }

        await document.controller.setPresentation(.reading)
        document.renderNow()
        #expect(document.topCharacterOffset == place)
    }

    /// Taller than the view, however it is shown.
    private static let tallParagraph = String(repeating: "Many more words of one long paragraph. ", count: 200)

    /// The line at the top of `pane`, and how far into it the view starts as a part of its height.
    private func place(in pane: MarkdownPane) throws -> (offset: Int, depth: CGFloat, height: CGFloat) {
        let offset = pane.currentTopLineOffset
        let location = try #require(pane.textView.textContentStorage?.location(at: offset))
        let frame = try #require(pane.textView.textLayoutManager?.textLayoutFragment(for: location)).layoutFragmentFrame
        let top = pane.viewport.openRect.minY - pane.textView.textContainerOrigin.y
        return (offset, (top - frame.minY) / frame.height, frame.height)
    }

    @Test(arguments: [EditorMode.live, .source])
    func togglingKeepsThePlaceWithinATallLine(mode: EditorMode) async throws {
        let text = "\(Self.mixedDocument)\n\(Self.tallParagraph)\n\n\(Self.mixedDocument)"
        let document = await openDocument(text, liveEditLineLimit: mode == .source ? 1 : nil)
        let controller = document.controller
        document.scrollToCharacter(offset(of: Self.tallParagraph, in: text))
        document.renderNow()
        document.scroll(toY: document.scrollOffset + document.height(ofLineAt: document.topCharacterOffset) / 2)
        document.renderNow()
        let start = try place(in: controller.primary)
        #expect(start.offset == offset(of: Self.tallParagraph, in: text))

        func expectTheSamePlace(in pane: MarkdownPane) throws {
            let now = try place(in: pane)
            #expect(now.offset == start.offset)
            #expect(abs(now.depth - start.depth) * now.height < 1)
        }

        for presentation in [DocumentViewController.Presentation.editing, .reading] {
            await controller.setPresentation(presentation)
            // The preview is scrolled along with the source a turn later.
            try await document.settle()
            try expectTheSamePlace(in: controller.primary)
            if let preview = controller.preview {
                try expectTheSamePlace(in: preview)
            }
        }
    }

    @Test func leavingTheEditorKeepsScrollingDoneWhileThePreviewCatchesUp() async {
        let text = Self.mixedDocument
        let document = await openDocument(text, mode: .source)
        let target = offset(of: "## Section 90\n", in: text)
        document.placeCaret(at: 0)
        document.type("new ")
        let preview = document.controller.preview
        preview?.onReparse = { [weak preview] _, _, _ in
            preview?.onReparse = nil
            DispatchQueue.main.async { document.scrollToCharacter(target + "new ".count) }
        }

        await document.controller.setPresentation(.reading)
        document.renderNow()
        #expect(document.topCharacterOffset == target + "new ".count)
    }

    /// With a last line taller than the view, alone or after parts whose height is only estimated.
    @Test(arguments: ["", unevenDocument(sections: 100) + "\n"])
    func draggingTheScrollKnobToTheBottomShowsTheEnd(before: String) async throws {
        let document = await openDocument(before + Self.tallParagraph)
        let pane = document.controller.primary
        let scroller = try #require(pane.scrollView.verticalScroller as? DocumentScroller)
        func drag(to value: Double) -> (above: CGFloat, below: CGFloat) {
            scroller.onMove?(value)
            document.renderNow()
            let shown = pane.viewport.openRect
            return (shown.minY, pane.textView.frame.height - shown.maxY)
        }

        let nearEnd = drag(to: 0.999)
        let end = drag(to: 1)
        #expect(abs(end.below) < 1)
        // A thousandth of the travel is about that much of the document.
        let travelled = end.above - nearEnd.above
        #expect(travelled < 0.0012 * document.layoutEntireDocument())
        #expect(scroller.doubleValue > 0.999)
        #expect(drag(to: 0).above == 0)
        #expect(scroller.doubleValue == 0)
    }

    /// Reflowing moves text far down a long document a long way from where it was, and at its end a
    /// wider or taller window cannot keep the same text at the top until it is made smaller again.
    @Test(arguments: [0.5, 1])
    func resizingTheWindowKeepsThePlace(position: Double) async {
        let text = unevenDocument(sections: 600)
        let document = await openDocument(text)
        document.scrollToCharacter(Int(Double(text.utf16.count - 1) * position))
        document.renderNow()
        let place = document.topCharacterOffset

        func resize(width: Double = 900, height: Double = 600) async -> Int {
            document.resizeWindow(width: width, height: height)
            await Task.yield()
            return document.topCharacterOffset
        }
        for _ in 1...2 {
            #expect(await resize(width: 500) == place)
            #expect(await resize() == place)
        }
        _ = await resize(width: 1300)
        #expect(await resize() == place)
        _ = await resize(height: 900)
        #expect(await resize() == place)

        document.scroll(toY: document.scrollOffset + (position < 1 ? 1000 : -1000))
        document.renderNow()
        let newPlace = document.topCharacterOffset
        #expect(newPlace != place)
        #expect(await resize(width: 500) == newPlace)
    }
}
