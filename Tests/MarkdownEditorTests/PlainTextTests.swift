import AppKit
@testable import MarkdownEditor
import Testing

private let markdownLike = """
    # Title

    Some **bold**, *slanted* and [linked](https://example.com) words.
    - [ ] a task

    | a | b |
    |---|---|

    ![a picture](missing.png)

    ```swift
    let one = 1
    ```
    \ttabbed
        spaced

    """

@MainActor
@Suite struct PlainTextTests {
    @Test func markdownInPlainTextIsShownAsItIsWritten() async throws {
        let document = await openDocument(markdownLike, mode: .plain(isEditable: false))
        #expect(document.displayedText == markdownLike)
        #expect(document.controller.outline.items.isEmpty)
        let style = document.controller.style
        var fonts: Set<NSFont> = []
        for line in document.builtLines {
            line.enumerateAttributes(in: NSRange(location: 0, length: line.length)) { attributes, _, _ in
                fonts.formUnion([attributes[.font] as? NSFont].compactMap { $0 })
                #expect(attributes[.foregroundColor] as? NSColor == style.palette.text)
            }
        }
        #expect(fonts.count == 1)
        #expect(fonts.first?.isFixedPitch == true)
        #expect(fonts.first?.pointSize == CGFloat(style.plainTextSize))
        let tabbed = try #require(document.position(ofCharacterAt: offset(of: "tabbed", in: markdownLike)))
        let spaced = try #require(document.position(ofCharacterAt: offset(of: "spaced", in: markdownLike)))
        #expect(abs(tabbed.x - spaced.x) < 0.1)
    }

    @Test func plainTextIsEditedInPlaceHoweverLongItIs() async {
        let document = await openDocument(markdownLike, mode: .plain(isEditable: true), liveEditLineLimit: 1)
        var changes = 0
        document.controller.onChange = { changes += 1 }
        #expect(document.previewText == nil)
        document.placeCaret(at: 0)
        document.type("# ")
        #expect(document.controller.text == "# " + markdownLike)
        #expect(document.displayedText == "# " + markdownLike)
        #expect(document.controller.outline.items.isEmpty)
        #expect(changes == 1)
        document.undo()
        #expect(document.controller.text == markdownLike)
        #expect(changes == 2)
    }

    /// The style changes while the first is open, which the second is to be shown in.
    @Test(arguments: zip(
        [EditorMode.live, .source, .plain(isEditable: true)],
        [EditorMode.plain(isEditable: false), .plain(isEditable: false), .read]
    ))
    func aDocumentOfTheOtherKindShowsNothingOfTheOneBefore(first: EditorMode, second: EditorMode) async throws {
        let text = "# Title\n\nSome **bold** text.\n\n| a | b |\n|---|---|\n| 1 | 2 |\n"
        let changed = style(.native) {
            $0.textSize = 24
            $0.plainTextSize = 20
        }
        let reused = await openDocument(text, mode: first, appearance: .aqua)
        reused.placeCaret(at: 0)
        reused.type("new ")
        reused.controller.style = changed
        await reused.controller.load(text: text, kind: second.kind, baseURL: nil)
        let opened = await openDocument(text, mode: second, style: changed, appearance: .aqua)

        let shown = try await reused.picture()
        let expected = try await opened.picture()
        #expect(shown == expected)
        #expect(reused.controller.outline.items == opened.controller.outline.items)
        await reused.controller.setPresentation(.editing)
        #expect(reused.controller.undoManager?.canUndo == false)
    }

    @Test(arguments: [
        (EditorMode.plain(isEditable: false), style(.native) { $0.textSize = 24 }, false),
        (.read, style(.native) { $0.plainTextSize = 20 }, false),
        (.plain(isEditable: false), style(.native) { $0.plainTextSize = 20 }, true),
    ])
    func aChangeOfStyleRedrawsOnlyADocumentItShowsIn(
        mode: EditorMode, changed: DocumentStyle, isShown: Bool
    ) async {
        let text = (1...200).map { "Line \($0)\n\n" }.joined()
        let document = await openDocument(text, mode: mode)
        let place = offset(of: "Line 100", in: text)
        document.scrollToCharacter(place)
        document.renderNow()
        let line = document.topLine
        document.controller.style = changed
        document.renderNow()
        #expect((document.topLine !== line) == isShown)
        #expect(document.topCharacterOffset == place)
    }
}
