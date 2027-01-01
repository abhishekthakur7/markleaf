import AppKit
@testable import MarkdownEditor
import Testing

/// Which block each attachment stands for after the text changed.
@MainActor
@Suite(.serialized) struct EmbedReuseTests {
    private nonisolated static let longLabel = String(repeating: "a reference that is not defined yet ", count: 4)

    @Test(arguments: [
        ("![a][ref]\n\n[ref]: one.png\n", String?.some("one"), "two"),
        ("| h |\n|---|\n| [x][\(longLabel)] |\n\n", nil, "[\(longLabel)]: https://example.com\n"),
    ])
    func anEmbedShowsWhatItsMarkdownResolvesToNow(text: String, selected: String?, typed: String) async throws {
        let images = try TestImages()
        try images.write("one.png", width: 200, height: 100)
        try images.write("two.png", width: 200, height: 300)
        let document = await openDocument(text, mode: .live, baseURL: images.directory, width: 400)
        let selection = selected.map { (text as NSString).range(of: $0) }
        document.controller.primary.textView.setSelectedRange(selection ?? NSRange(location: text.utf16.count, length: 0))
        document.type(typed)
        await document.controller.setPresentation(.reading)

        let fresh = await openDocument(document.controller.text, baseURL: images.directory, width: 400)
        #expect(abs(document.layoutEntireDocument() - fresh.layoutEntireDocument()) < 1)
    }

    /// Too long to parse while typing, with a link definition close enough to the top that an edit
    /// there cannot be parsed by itself.
    private static let longText = "![](picture.png)\n\n[ref]: https://example.com\n\n"
        + String(repeating: "A paragraph of text.\n\n", count: 5_000)

    /// A picture read anew would take the size its file has by then.
    @Test(arguments: [false, true])
    func aPictureLeftOutUntilTheTextIsParsedIsTheSameOne(isRemovedAndTypedAgain: Bool) async throws {
        let images = try TestImages()
        try images.write("picture.png", width: 200, height: 100)
        let document = await openDocument(Self.longText, mode: .live, baseURL: images.directory)
        func expectPicture(height: CGFloat) async {
            #expect(await waitUntil {
                document.renderNow()
                let picture = firstView(ImageView.self, in: document.controller.primary.textView)
                return picture?.layer?.contents != nil && picture?.frame.size == CGSize(width: 200, height: height)
            })
        }
        let line = "![](picture.png)\n"
        // A picture with the caret in its block shows as source.
        document.placeCaret(at: line.utf16.count)
        await expectPicture(height: 100)
        try images.write("picture.png", width: 200, height: 300)

        if isRemovedAndTypedAgain {
            document.controller.primary.textView.setSelectedRange(NSRange(location: 0, length: line.utf16.count))
            document.type("")
            try #require(!document.isSettled)
            try #require(await waitUntil { document.isSettled })
            document.type(line)
        } else {
            // A return inside the block's line, which leaves the picture out for now.
            document.placeCaret(at: line.utf16.count - 1)
            document.type("\n")
        }
        try #require(!document.isSettled)
        try #require(await waitUntil { document.isSettled })
        await expectPicture(height: isRemovedAndTypedAgain ? 300 : 100)
    }

    /// Taken out to be drawn as source, even until the text is parsed, a playing video would stop.
    @Test func aVideoStaysShownWhileTypingBelowItInALongDocument() async throws {
        let line = "![](clip.mp4)\n"
        let document = await openDocument(
            line + "\n" + Self.longText.dropFirst("![](picture.png)\n\n".count), mode: .live
        )
        document.placeCaret(at: line.utf16.count)
        document.type("# A heading")
        try #require(!document.isSettled)
        #expect(document.displayedText.hasPrefix("\u{FFFC}"))
    }

    @Test(arguments: [true, false])
    func anEditedDiagramStaysAsItWasUntilItIsDrawnAgain(isValid: Bool) async throws {
        let text = "```mermaid\nflowchart TD\n  A --> B --> C --> D\n```\n"
        let document = await openDocument(text, mode: .source)
        let preview = try #require(document.controller.preview)
        func height() -> CGFloat {
            document.renderNow()
            guard let layoutManager = preview.textView.textLayoutManager else { return 0 }
            let start = layoutManager.documentRange.location
            return layoutManager.textLayoutFragment(for: start)?.layoutFragmentFrame.height ?? 0
        }
        // Drawing takes far longer than anything else when many tests are running.
        func waitUntilDrawn(_ condition: () -> Bool) async -> Bool {
            for _ in 0..<10 {
                if await waitUntil(condition) { return true }
            }
            return false
        }
        // Taller than what stands for a diagram that has not been drawn.
        try #require(await waitUntilDrawn { height() > 200 })
        let before = height()

        var heightWhenTaken: CGFloat?
        preview.onReparse = { [weak preview] _, _, _ in
            preview?.onReparse = nil
            DispatchQueue.main.async { heightWhenTaken = height() }
        }
        document.placeCaret(at: offset(of: "\n```\n", in: text))
        // Named anew each time, so that it is not already drawn.
        document.type(isValid ? "\n  D --> E\(UUID().uuidString.prefix(8))" : "\n  D -->")
        try #require(await waitUntil { heightWhenTaken != nil })
        #expect(heightWhenTaken == before)

        if isValid {
            #expect(await waitUntilDrawn { height() > before })
        } else {
            #expect(await waitUntilDrawn { height() > 0 && document.previewText?.contains("flowchart TD") == true })
        }
    }
}
