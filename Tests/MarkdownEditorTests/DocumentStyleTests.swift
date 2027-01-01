import AppKit
@testable import MarkdownEditor
import Testing

private func style(_ design: DocumentStyle.Design, _ change: (inout DocumentStyle) -> Void = { _ in }) -> DocumentStyle {
    var style = DocumentStyle(design: design)
    change(&style)
    return style
}

extension DocumentStyle: CustomTestStringConvertible {
    public var testDescription: String {
        "\(design), \(bodyFont.displayName), \(headingFont?.displayName ?? "same"), \(codeFont.displayName), \(textSize), \(lineSpacing), \(lineWidth)"
    }
}

@MainActor
@Suite struct DocumentStyleTests {
    private static let text = (1...8).map { section in
        """
        ## Section \(section)

        Paragraph \(section) with **some** words, `code` and a [link](https://example.com). \(String(repeating: "More words that wrap. ", count: 40))
        - one
        - two

        > A quote.

        | a | b |
        |---|---|
        | 1 | 2 |

        ```
        code \(section)
        ```

        """
    }.joined(separator: "\n")

    private static let textWithFigure = "# Title\n\n*Under the title*\n\n![A missing picture](missing.png)\n\n" + text

    /// Everything about how the document looks that a snapshot of the view can tell.
    private func picture(of document: DocumentProbe) async throws -> Data {
        // Embeds are put in place a turn after they are first drawn.
        for _ in 0..<3 {
            document.renderNow()
            try await Task.sleep(for: .milliseconds(20))
        }
        // A window that is not on screen does not reliably draw a line that is only partly in view.
        let view = document.controller.view
        var area = view.bounds
        area.size.height -= 40
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: area))
        view.cacheDisplay(in: area, to: bitmap)
        return try #require(bitmap.tiffRepresentation)
    }

    @Test(arguments: zip([
        style(.editorial),
        style(.native) { $0.bodyFont = .system(.sans) },
        style(.native) { $0.headingFont = .family("Optima") },
        style(.native) { $0.codeFont = .family("Menlo") },
        style(.native) { $0.textSize = 24 },
        style(.native) { $0.lineSpacing = 2 },
        style(.native) { $0.lineWidth = 45 },
    ], [EditorMode.read, .live, .source, .read, .live, .source, .read]))
    func anOpenDocumentLooksAsIfItHadBeenOpenedInItsNewStyle(style: DocumentStyle, mode: EditorMode) async throws {
        let changed = await openDocument(Self.textWithFigure, mode: mode, appearance: .aqua, width: 1000)
        let opened = await openDocument(Self.textWithFigure, mode: mode, style: style, appearance: .aqua, width: 1000)
        let before = try await picture(of: changed)
        changed.controller.style = style
        let after = try await picture(of: changed)
        let expected = try await picture(of: opened)
        #expect(after != before)
        #expect(after == expected)
    }

    @Test(arguments: DocumentStyle.Design.allCases)
    func theDocumentFollowsTheAppearanceOfItsWindow(design: DocumentStyle.Design) async throws {
        let changed = await openDocument(Self.textWithFigure, style: style(design), appearance: .aqua, width: 1000)
        let opened = await openDocument(Self.textWithFigure, style: style(design), appearance: .darkAqua, width: 1000)
        let light = try await picture(of: changed)
        changed.window.appearance = NSAppearance(named: .darkAqua)
        let dark = try await picture(of: changed)
        let expected = try await picture(of: opened)
        #expect(dark != light)
        #expect(dark == expected)
    }
}
