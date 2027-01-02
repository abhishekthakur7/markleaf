import AppKit
@testable import MarkdownEditor
import Testing

extension DocumentProbe {
    /// The fragment of the line at `offset`, laid out.
    private func decoratedFragment(at offset: Int) -> DecoratedLayoutFragment? {
        _ = height(ofLineAt: offset)
        let textView = controller.primary.textView
        guard let location = textView.textContentStorage?.location(at: offset) else { return nil }
        return textView.textLayoutManager?.textLayoutFragment(for: location) as? DecoratedLayoutFragment
    }

    /// The quote bars drawn beside the line at `offset`, in the coordinates of the text.
    func barFrames(ofLineAt offset: Int) -> [CGRect] {
        frames(ofLineAt: offset) { $0.barFrames }
    }

    /// The bars, bullets, numbers, checkboxes and rules drawn for the line at `offset`.
    func decorationFrames(ofLineAt offset: Int) -> [CGRect] {
        frames(ofLineAt: offset) { $0.barFrames + $0.markerFrames + [$0.ruleFrame].compactMap(\.self) }
    }

    private func frames(ofLineAt offset: Int, _ frames: (DecoratedLayoutFragment) -> [CGRect]) -> [CGRect] {
        guard let fragment = decoratedFragment(at: offset) else { return [] }
        let origin = fragment.layoutFragmentFrame.origin
        return frames(fragment).map { $0.offsetBy(dx: origin.x, dy: origin.y) }
    }

    /// Where the text of the line at `offset` is set.
    func textFrame(ofLineAt offset: Int) -> CGRect? {
        _ = height(ofLineAt: offset)
        let textView = controller.primary.textView
        guard let location = textView.textContentStorage?.location(at: offset),
              let fragment = textView.textLayoutManager?.textLayoutFragment(for: location),
              let line = fragment.textLineFragments.first
        else { return nil }
        let origin = fragment.layoutFragmentFrame.origin
        return line.typographicBounds.offsetBy(dx: origin.x, dy: origin.y)
    }
}

private func lineStarts(of text: String) -> [(offset: Int, line: Substring)] {
    var offset = 0
    return text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
        defer { offset += line.utf16.count + 1 }
        return (offset, line)
    }
}

@MainActor
@Suite struct DecorationTests {
    /// Every line with a `>` is to have that many bars, each going on from the line above it. Only a
    /// definition is set another way while its syntax shows.
    @Test(arguments: [
        (">\n> text", EditorMode.read),
        ("> text\n>\n\nNext", .read),
        ("> text\n>", .read),
        ("> text\n>\n>\n\nNext", .read),
        ("> > deep\n> >\n>\n\nNext", .read),
        ("- > item\n  >", .read),
        ("> text\n>\n> [a]: url\n>\n> more", .read),
        ("> text\n>\n> [a]: url\n>\n> more", .live),
        ("> [a]: url\n> text", .read),
        ("> [a]: url\n> text", .live),
    ])
    func aLineOfQuoteMarkersOrADefinitionIsPartOfItsQuote(text: String, mode: EditorMode) async {
        let document = await openDocument(text, mode: mode)
        if mode == .live {
            document.placeCaret(at: text.utf16.count)
            document.renderNow()
        }
        var above: [CGRect] = []
        for (offset, line) in lineStarts(of: text) {
            let bars = document.barFrames(ofLineAt: offset)
            #expect(bars.count == line.count { $0 == ">" }, "line \(line)")
            for (bar, previous) in zip(bars, above) {
                #expect(bar.minX == previous.minX && abs(bar.minY - previous.maxY) < 0.5, "line \(line)")
            }
            above = bars
        }
        if mode == .read {
            #expect(!document.displayedText.contains(">"))
        }
    }

    @Test func textNestedDeeperThanTheColumnIsWideKeepsRoomToBeRead() async throws {
        let text = (0..<18).map { String(repeating: "  ", count: $0) + "- item \($0) with a few words" }
            .joined(separator: "\n")
        var style = DocumentStyle(design: .native)
        style.textSize = 18
        let document = await openDocument(text, style: style, width: 480)
        let items = lineStarts(of: text)
        for (offset, line) in items {
            #expect(try #require(document.textFrame(ofLineAt: offset)).width > 40, "\(line)")
            #expect(document.height(ofLineAt: offset) < 150, "\(line)")
        }

        // With room for it, each level is further in than the one above.
        document.resizeWindow(width: 1200, height: 600)
        let starts = try items.map { try #require(document.textFrame(ofLineAt: $0.offset)).minX }
        #expect(zip(starts, starts.dropFirst()).allSatisfy(<))
    }

    @Test(arguments: [">\n> text\n>\n> text", "> text\n>\n> text\n>\n\nNext", "> text\n>\n> text\n>"])
    func anEmptyLineAtAQuotesEdgeIsAsTallAsOneInsideIt(text: String) async {
        let document = await openDocument(text)
        let heights = lineStarts(of: text).filter { $0.line == ">" }.map { document.height(ofLineAt: $0.offset) }
        #expect(heights.count == 2)
        #expect(Set(heights.map { $0.rounded() }).count == 1, "\(heights)")
    }

    @Test func aQuoteAfterABlankLineIsAnotherQuote() async {
        let separate = await openDocument("> a\n\n> b")
        let alone = await openDocument("x\n\n> b")
        #expect(separate.barFrames(ofLineAt: 5).first?.height == alone.barFrames(ofLineAt: 3).first?.height)
    }

    /// Each text has its blank line, or empty line of a quote, that makes up the gap at `blank`.
    @Test(arguments: [("> a\n>\n\n> b", 6), ("> > a\n>\n> > b", 6)])
    func theGapBetweenTwoQuotesIsThatBeforeAQuote(text: String, blank: Int) async {
        let quotes = await openDocument(text)
        let alone = await openDocument("x\n\n> b")
        #expect(quotes.height(ofLineAt: blank) == alone.height(ofLineAt: 2))
    }

    @Test(arguments: [
        ("    code\n\ny", "x\n\n    code\n\ny", "code", DocumentStyle.Design.native),
        ("x\n\n    code", "x\n\n    code\n\ny", "code", .native),
        ("```\ncode\n```", "x\n\n```\ncode\n```\n\ny", "```", .editorial),
        ("x\n\n```\ncode\n````", "x\n\n```\ncode\n````\n\ny", "````", .editorial),
    ])
    func aCodeBoxIsPaddedAlikeAtTheEdgesOfTheDocument(
        edge: String, inside: String, line: String, design: DocumentStyle.Design
    ) async {
        let atEdge = await openDocument(edge, style: DocumentStyle(design: design))
        let within = await openDocument(inside, style: DocumentStyle(design: design))
        let height = atEdge.height(ofLineAt: offset(of: line, in: edge))
        let expected = within.height(ofLineAt: offset(of: line, in: inside))
        #expect(abs(height - expected) < 0.5, "\(height) at the edge, \(expected) within")
    }

    @Test(arguments: DocumentStyle.Design.allCases)
    func aMarkerTypedBetweenTwoQuotesJoinsTheirBars(design: DocumentStyle.Design) async {
        let document = await openDocument("> a\n \n> b", mode: .live, style: DocumentStyle(design: design))
        // In place of the space, so that nothing after it moves.
        document.controller.primary.textView.setSelectedRange(NSRange(location: 4, length: 1))
        document.type(">")
        document.renderNow()
        let bars = [0, 4, 6].compactMap { document.barFrames(ofLineAt: $0).first }
        #expect(bars.count == 3)
        for (above, below) in zip(bars, bars.dropFirst()) {
            #expect(abs(above.maxY - below.minY) < 0.5)
        }
    }

    @Test(arguments: [
        ("- one\n  - two", "- مرحبا\n  - بالعالم"),
        ("> quote\n> > nested\n>", "> שלום\n> > עולם\n>"),
        ("1. [ ] task\n2. more", "1. [ ] مهمة\n2. المزيد"),
        ("> - one\n>   two", "> - שלום\n>   world"),
        // An empty item, a picture and a rule have nothing of their own to tell which way they run.
        ("- one\n- ", "- שלום\n- "),
        ("- \n- one", "- \n- שלום"),
        ("- one\n- ![a](missing.png)", "- שלום\n- ![a](missing.png)"),
        ("> one\n>\n> ---", "> שלום\n>\n> ---"),
    ])
    func aRightToLeftBlockIsTheMirrorImageOfALeftToRightOne(leftToRight: String, rightToLeft: String) async throws {
        let left = await openDocument(leftToRight)
        let right = await openDocument(rightToLeft)
        let width = try #require(left.textWidth)
        for (a, b) in zip(lineStarts(of: leftToRight), lineStarts(of: rightToLeft)) {
            let drawn = left.decorationFrames(ofLineAt: a.offset)
            let mirrored = right.decorationFrames(ofLineAt: b.offset)
            #expect(!drawn.isEmpty && drawn.count == mirrored.count, "line \(b.line)")
            for (frame, mirror) in zip(drawn, mirrored) {
                #expect(abs(width - frame.maxX - mirror.minX) < 1, "line \(b.line): \(frame) \(mirror)")
            }
            // A line of nothing but markers has no text to speak of.
            guard a.line.contains(where: \.isLetter) else { continue }
            let text = try #require(left.textFrame(ofLineAt: a.offset))
            let mirroredText = try #require(right.textFrame(ofLineAt: b.offset))
            #expect(abs(width - text.minX - mirroredText.maxX) < 1, "line \(b.line): \(text) \(mirroredText)")
        }
    }

    /// An empty item above the one that is typed in, and one with another between.
    @Test(arguments: [("- \n- a\n\nx", 5, 0), ("- a\n- \n- \n\nx", 2, 7)])
    func anEmptyItemTurnsWithTheTextOfItsList(text: String, letter: Int, emptyItem: Int) async throws {
        let document = await openDocument(text, mode: .live)
        document.controller.primary.textView.setSelectedRange(NSRange(location: letter, length: 1))
        document.type("ש")
        document.renderNow()
        let bullet = try #require(document.decorationFrames(ofLineAt: emptyItem).first)
        #expect(bullet.minX > (try #require(document.textWidth)) / 2)
    }

    @Test(arguments: ["- مرحبا", "> שלום", "> - שלום"])
    func shownSyntaxHangsToTheRightOfRightToLeftText(block: String) async throws {
        let text = "x\n\n" + block
        let document = await openDocument(text, mode: .live)
        let found = block.firstIndex(where: \.isLetter)
        let first = try #require(found)
        let letter = 3 + block[..<first].utf16.count
        let hidden = try #require(document.position(ofCharacterAt: letter))
        document.placeCaret(at: text.utf16.count)
        document.renderNow()
        let shown = try #require(document.position(ofCharacterAt: letter))
        #expect(abs(shown.x - hidden.x) < 1)
        let syntax = try #require(document.position(ofCharacterAt: 3))
        #expect(syntax.x > shown.x)
    }

    @Test func codeStaysLeftToRight() async throws {
        let text = "```\nx\nשלום x\n```"
        let document = await openDocument(text)
        let first = try #require(document.textFrame(ofLineAt: offset(of: "x", in: text)))
        let second = try #require(document.textFrame(ofLineAt: offset(of: "ש", in: text)))
        #expect(first.minX == second.minX)
    }

    @Test func aRightToLeftTaskIsCheckedWhereItsBoxIsDrawn() async throws {
        let elsewhere = await openDocument("x\n\n- [ ] مهمة", mode: .live)
        let frame = try #require(elsewhere.checkboxFrames.first)
        elsewhere.click(at: CGPoint(x: frame.midX, y: frame.midY))
        #expect(elsewhere.controller.text == "x\n\n- [x] مهمة")
    }
}
