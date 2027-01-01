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

extension DocumentProbe {
    /// The lines as they were built to be laid out.
    fileprivate var builtLines: [NSAttributedString] {
        guard let layoutManager = controller.primary.textView.textLayoutManager else { return [] }
        var lines: [NSAttributedString] = []
        layoutManager.enumerateTextLayoutFragments(from: layoutManager.documentRange.location, options: [.ensuresLayout]) {
            if let line = ($0.textElement as? NSTextParagraph)?.attributedString {
                lines.append(line)
            }
            return true
        }
        return lines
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

    /// The list item and the quotes take up as many columns as a tab, so that each pair of lines is in
    /// step as source too.
    private static let indentedCode = """
        ```
        \talpha
            beta
        \t\tgamma
                delta
        \(String(repeating: "\t", count: 14))omega
        \(String(repeating: "    ", count: 14))psi
        ```

        \tindented
            spaced

        1.  item

            ```
            \tlisted
                inList
            ```

        > > ```
        > > \tquoted
        > >     inQuote
        > > ```

        A quote's marker and an item's indentation each take part of the tab after them.

        > ```
        >\t\tsplitByQuote
        >       spacedInQuote
        > ```

        - item

          ```
        \tsplitByItem
            spacedInItem
          ```
        """

    @Test(arguments: zip([DocumentStyle.Design.native, .editorial, .native], [EditorMode.read, .live, .source]))
    func aTabInCodeGoesAsFarAsTheSpacesItStandsFor(design: DocumentStyle.Design, mode: EditorMode) async throws {
        let text = Self.indentedCode
        // Wide enough for the long line as source too, where a preview takes half.
        let document = await openDocument(text, mode: mode, style: style(design), width: 1400)
        func position(of needle: String) throws -> CGPoint {
            try #require(document.position(ofCharacterAt: offset(of: needle, in: text)))
        }
        for (tabbed, spaced) in [
            ("alpha", "beta"), ("gamma", "delta"), ("omega", "psi"), ("indented", "spaced"), ("listed", "inList"),
            ("quoted", "inQuote"), ("splitByQuote", "spacedInQuote"), ("splitByItem", "spacedInItem"),
        ] {
            #expect(abs(try position(of: tabbed).x - position(of: spaced).x) < 0.1, "\(tabbed)")
        }
        #expect(try position(of: "omega").y == position(of: "\t\t\t").y)
    }

    @Test func aTabAfterAHeadingsMarkerDoesNotMoveItsTitle() async throws {
        let text = "#\tTabbed\n\n# Spaced"
        let document = await openDocument(text)
        let tabbed = try #require(document.position(ofCharacterAt: offset(of: "Tabbed", in: text)))
        let spaced = try #require(document.position(ofCharacterAt: offset(of: "Spaced", in: text)))
        #expect(abs(tabbed.x - spaced.x) < 0.1)
    }

    /// The empty line of the quote is redrawn with it, so it is the line after that one which tells.
    @Test func theGapBelowABlockFollowsItWhenItIsOnlyCorrectedLater() async {
        // An edit this near a definition calls for parsing the whole text, which at this length is done
        // in the background.
        let rest = ">\n\nText\n\n[a]: url\n\n" + String(repeating: String(repeating: "Some words. ", count: 1000) + "\n\n", count: 10)
        let typed = await openDocument("> Title\n" + rest, mode: .live)
        typed.placeCaret(at: 2)
        typed.type("# ")
        #expect(!typed.isSettled)
        #expect(await waitUntil { typed.isSettled })
        let opened = await openDocument("> # Title\n" + rest, mode: .live)
        let text = typed.controller.text
        for document in [typed, opened] {
            document.placeCaret(at: offset(of: "Text", in: text))
            document.renderNow()
        }
        let blank = offset(of: "\nText", in: text)
        #expect(typed.height(ofLineAt: blank) == opened.height(ofLineAt: blank))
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

    /// The last case hangs the end of a link before a quote's text while its syntax shows.
    @Test(arguments: zip(
        ["Use `🎉` here, `👍🏽` and `a 👨‍👩‍👧`", "`cafe\u{301}`", "> [a\n> ](https://example.com/🎉) b"],
        [EditorMode.read, .read, .live]
    ))
    func paddingDoesNotSplitACharacter(text: String, mode: EditorMode) async {
        let document = await openDocument(text, mode: mode)
        var padded = false
        for line in document.builtLines {
            let string = line.string as NSString
            string.enumerateSubstrings(
                in: NSRange(location: 0, length: string.length), options: .byComposedCharacterSequences
            ) { character, range, _, _ in
                let kerns = (range.location..<range.upperBound).map {
                    line.attribute(.kern, at: $0, effectiveRange: nil) as? CGFloat ?? 0
                }
                #expect(Set(kerns).count == 1, "\(character ?? "") \(kerns)")
                padded = padded || kerns.contains { $0 != 0 }
            }
        }
        #expect(padded)
    }

    /// Editorial sets quotes and some headings in italic, where emphasis has to be upright.
    @Test(arguments: ["", "> ", "### ", "##### "])
    func emphasisIsSetOffFromTheTextAroundIt(prefix: String) async throws {
        let text = prefix + "around *stressed* **heavy** ***both*** *outer **mixed** *inner* end*"
        let document = await openDocument(text, style: style(.editorial))
        let line = try #require(document.builtLines.first)
        func traits(of needle: String) throws -> NSFontDescriptor.SymbolicTraits {
            let font = line.attribute(.font, at: offset(of: needle, in: text), effectiveRange: nil)
            return try #require(font as? NSFont).fontDescriptor.symbolicTraits
        }
        let around = try traits(of: "around").contains(.italic)
        #expect(around == (prefix == "> " || prefix == "### " || prefix == "##### "))
        for (word, isItalic, isBold) in [
            ("stressed", !around, false), ("heavy", around, true), ("both", !around, true), ("outer", !around, false),
            ("mixed", !around, true), ("inner", around, false),
        ] {
            let shown = try traits(of: word)
            #expect(shown.contains(.italic) == isItalic, "\(word)")
            // A heading is bold to begin with where its weight is.
            if try isBold || !traits(of: "around").contains(.bold) {
                #expect(shown.contains(.bold) == isBold, "\(word)")
            }
        }
    }

    @Test(arguments: [("Title\n=====", "# Title"), ("> Title\n> =====", "> # Title")], DocumentStyle.Design.allCases)
    func aSetextHeadingLooksLikeOneWrittenWithAHash(
        headings: (setext: String, hash: String), design: DocumentStyle.Design
    ) async throws {
        // Long enough for most of the heights behind the scroll knob to be estimates.
        func open(_ heading: String) async -> DocumentProbe {
            let text = String(repeating: heading + "\n\nText\n\n", count: 40)
            return await openDocument(text, style: style(design), appearance: .aqua)
        }
        let setext = await open(headings.setext)
        let hash = await open(headings.hash)
        let shown = try await picture(of: setext)
        let expected = try await picture(of: hash)
        #expect(shown == expected)
        #expect(abs(try #require(setext.scrollKnobProportion) - #require(hash.scrollKnobProportion)) < 1e-4)
    }

    @Test func aSetextUnderlineTakesRoomOnlyWhileTheCaretIsInItsHeading() async throws {
        let text = "Before\n\n- Two line\n  title\n  =====\n\n" + String(repeating: "After.\n\n", count: 60)
        let document = await openDocument(text, mode: .live)
        let underline = offset(of: "  =====", in: text)
        let below = offset(of: "After", in: text)
        document.scrollToCharacter(below)
        let place = try #require(document.position(ofLineAt: below))
        for (caret, isShown) in [(offset(of: "title", in: text), true), (below, false)] {
            document.placeCaret(at: caret)
            document.renderNow()
            #expect(abs(try #require(document.position(ofLineAt: below)).y - place.y) < 0.5)
            let height = document.height(ofLineAt: underline)
            #expect(isShown ? height > 10 : height < 1)
        }
    }
}
