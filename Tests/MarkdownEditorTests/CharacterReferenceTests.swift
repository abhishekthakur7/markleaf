@testable import MarkdownEditor
import Testing

@MainActor
@Suite struct CharacterReferenceTests {
    @Test(arguments: [
        (EditorMode.read, "AT&amp;T **&copy; &#x1F600;**&NewLine;x\n", "AT&T © 😀 x\n"),
        // The block with the caret shows its source.
        (.live, "&lt;a\n\n&gt;b", "&lt;a\n\n>b"),
        (.source, "&amp;", "&amp;"),
    ])
    func theCharacterIsShownWhereSyntaxIsHidden(mode: EditorMode, source: String, shown: String) async {
        let document = await openDocument(source, mode: mode)
        if mode == .live {
            document.placeCaret(at: 0)
            document.renderNow()
        }
        #expect(document.displayedText == shown)
    }

    @Test func theOutlineShowsTheCharacterToo() async {
        let document = await openDocument("# Q&amp;A\n")
        #expect(document.controller.outline.items.map(\.title) == ["Q&A"])
    }
}
