import AppKit
import MarkdownCore
@testable import MarkdownEditor
import Testing

private func items(of text: String) -> [DocumentOutline.Item] {
    HeadingReader(text: text as NSString).items(among: MarkdownParser.parse(text).blocks)
}

@MainActor
@Suite struct DocumentOutlineTests {
    private static let longText = unevenDocument(sections: 400)

    // MARK: Items

    @Test func theOutlineListsEachHeadingAsItReads() async {
        let text = """
        # A **bold** `code` [link](/url) #

        Setext *title*
        over two lines
        ===

        > - ## Quoted

        [a]: /a
        Below a definition
        ---

        ### C# and #1
        """
        let items = await openDocument(text).controller.outline.items
        #expect(items.map { "\($0.level) \($0.title)" } == [
            "1 A bold code link", "1 Setext title over two lines", "2 Quoted", "2 Below a definition", "3 C# and #1",
        ])
        #expect(items.map(\.location) == ["# A", "Setext", "> - ##", "Below", "### C#"].map { offset(of: $0, in: text) })
    }

    /// With little text allowed to be parsed at once, most documents are provisional until a full
    /// parse corrects them.
    @Test(arguments: 0..<20, [Int.max, 40])
    func itemsMatchTheTextAfterAnyEdits(seed: Int, limit: Int) {
        var random = SeededGenerator(state: UInt64(seed) &* 7919 &+ 1)
        let pieces = ["# A\n", "\n", "B\n===\n", "text ", "```\n", "> ", "- ", "## *C* d\n\n", "[x]: /u\n", "[x] e\n---\n", "\n\n", "#"]
        let text = NSMutableString(string: (0..<20).map { _ in pieces.randomElement(using: &random)! }.joined())
        var document = MarkdownParser.parse(text as String)
        let outline = DocumentOutline()
        outline.replace(with: items(of: text as String))
        var provisional = 0
        var compared = 0
        for step in 0..<40 {
            let start = Int.random(in: 0...text.length, using: &random)
            let range = NSRange(location: start, length: min(Int.random(in: 0...6, using: &random), text.length - start))
            let replacement = Bool.random(using: &random) ? pieces.randomElement(using: &random)! : ""
            text.replaceCharacters(in: range, with: replacement)
            let change = TextChange(range: range, newLength: replacement.utf16.count)
            let reparse = MarkdownParser.reparse(document, after: change, in: text, parsingAtMost: limit)
            outline.follow(reparse, covering: 1, in: text)
            document = reparse.document
            provisional += document.isProvisional ? 1 : 0
            if document.isProvisional, step % 3 == 0 {
                let correction = Reparse(replacing: document, with: MarkdownParser.parse(text as String))
                outline.follow(correction, covering: 0, in: text)
                document = correction.document
            }
            if !document.isProvisional {
                #expect(outline.items == items(of: text as String), "step \(step): \(text)")
                compared += 1
            }
        }
        #expect((provisional > 0) == (limit < .max))
        #expect(compared > 0)
    }

    // MARK: Position

    /// A list of sections is redrawn a moment after headings come or go, and can be clicked before.
    @Test(arguments: [(NSRange(location: 0, length: 0), "## New\n\n"), (NSRange(location: 0, length: 9), "")])
    func goingToAHeadingListedBeforeOthersCameOrWentGoesToIt(range: NSRange, replacement: String) async throws {
        let text = (1...12).map { "## Part \($0)\n\n" + String(repeating: "Some text.\n\n", count: 20) }.joined()
        let document = await openDocument(text, mode: .live)
        let listed = document.controller.outline.items[5]

        document.controller.primary.textView.insertText(replacement, replacementRange: range)
        document.controller.scroll(to: listed)
        try await document.settle()

        #expect(document.topCharacterOffset == offset(of: "## Part 6\n", in: document.controller.text))
    }

    @Test(arguments: [EditorMode.read, .source])
    func theCurrentItemFollowsScrolling(mode: EditorMode) async {
        let document = await openDocument("Before.\n\n" + Self.longText, mode: mode)
        let outline = document.controller.outline

        for distance in [370.0, -290.0] {
            for _ in 0..<12 {
                autoreleasepool {
                    document.scroll(toY: document.scrollOffset + distance)
                    document.renderNow()
                }
                let expected = outline.items.last { $0.location <= document.topCharacterOffset }?.id
                #expect(await waitUntil { outline.currentItemID == expected })
            }
        }
        #expect(outline.currentItemID != nil)
        // Above the first heading no section is current.
        document.scroll(toY: 0)
        document.renderNow()
        #expect(await waitUntil { outline.currentItemID == nil })
    }

    @Test(arguments: [EditorMode.read, .source])
    func goingToAHeadingPutsItAtTheTop(mode: EditorMode) async throws {
        let document = await openDocument(Self.longText + "\n## The end\n", mode: mode)
        let outline = document.controller.outline
        func go(to item: DocumentOutline.Item) async throws {
            document.controller.scroll(to: item)
            #expect(outline.currentItemID == item.id)
            try await document.settle()
        }
        for index in [200, 0, 390, 57, 1] {
            let item = outline.items[index]
            try await go(to: item)
            let distance = try #require(document.position(ofLineAt: item.location)).y
            // The start of the text comes with the empty space above it.
            let spaceAbove = item.location == 0 ? document.spaceAboveText : 0
            #expect(abs(distance - spaceAbove) < 1)
            #expect(document.topCharacterOffset == item.location)
            #expect(outline.currentItemID == index)
        }

        // The last heading is too near the end to get to the top, and is still the one gone to.
        let last = try #require(outline.items.last)
        try await go(to: last)
        #expect(document.topCharacterOffset < last.location)
        #expect(outline.currentItemID == last.id)
    }
}
