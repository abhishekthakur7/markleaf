import Foundation
import MarkdownCore
@testable import MarkdownEditor
import Testing

@Suite struct LineHeightsTests {
    private func height(ofLineOfLength length: Int) -> CGFloat {
        CGFloat(10 + length % 7)
    }

    private func lines(of text: NSString, in range: NSRange) -> [LineHeights.Line] {
        text.lines(in: range).map { LineHeights.Line(length: $0.length, height: height(ofLineOfLength: $0.length)) }
    }

    @MainActor
    @Test(arguments: [EditorMode.read, .source])
    func aLineWithTabsIsEstimatedAsTallAsWithTheSpacesTheyStandFor(mode: EditorMode) {
        let styler = LineStyler(style: DocumentStyle(design: .native), isDark: false, youTube: .live)
        func estimate(_ line: String) -> [CGFloat] {
            let text = "```\n\(String(repeating: line, count: 60))\n```"
            return styler.estimatedLines(
                in: NSRange(location: 0, length: text.utf16.count), of: text as NSString,
                parsedAs: MarkdownParser.parse(text), mode: mode, width: 600
            ).map(\.height)
        }
        #expect(estimate("ab\t") == estimate("ab  "))
    }

    /// Their characters are about twice as wide as the average Latin one.
    @MainActor
    @Test func textInFullWidthCharactersIsEstimatedAboutAsTallAsItIsLaidOut() async throws {
        let paragraph = String(repeating: "気象観測所は長い尾を引く小さなプロジェクトです。", count: 5)
        let text = Array(repeating: paragraph, count: 20).joined(separator: "\n\n")
        let document = await openDocument(text)
        let styler = LineStyler(style: document.controller.style, isDark: false, youTube: .live)
        let estimated = styler.estimatedLines(
            in: NSRange(location: 0, length: text.utf16.count), of: text as NSString,
            parsedAs: MarkdownParser.parse(text), mode: .read, width: try #require(document.textWidth)
        ).reduce(0) { $0 + $1.height }

        #expect(abs(estimated / document.layoutEntireDocument() - 1) < 0.1)
    }

    @Test(arguments: 1...20)
    func linesAreFoundWhereTheyAreAfterEdits(seed: UInt64) {
        var generator = SeededGenerator(state: seed)
        let pieces = ["a", "word ", "\n", "\r\n", "\n\n", "\u{2029}", "", String(repeating: "line\n", count: 300)]
        let text = NSMutableString(string: String(repeating: "Some text.\n", count: seed.isMultiple(of: 2) ? 0 : 700))
        var heights = LineHeights()

        func expectLinesWhereTheyAre() {
            var lineStarts = [0]
            while lineStarts.last! < text.length {
                let end = text.paragraphRange(for: NSRange(location: lineStarts.last!, length: 0)).upperBound
                if end == text.length, ![0x0A, 0x0D, 0x2029].contains(text.character(at: end - 1)) { break }
                lineStarts.append(end)
            }
            let tall = zip(lineStarts, lineStarts.dropFirst() + [text.length]).map { height(ofLineOfLength: $1 - $0) }
            #expect(heights.total == tall.reduce(0, +))
            let index = lineStarts.indices.randomElement(using: &generator)!
            let top = tall[..<index].reduce(0, +)
            #expect(heights.top(ofLineAt: lineStarts[index]) == top)
            #expect(heights.line(at: top + 5).offset == lineStarts[index])
        }

        // Estimated first and then measured one line at a time.
        let whole = NSRange(location: 0, length: text.length)
        heights.replaceLines(touching: NSRange(location: 0, length: 0)) { _ in
            text.lines(in: whole).map { LineHeights.Line(length: $0.length, height: 10) }
        }
        for line in text.lines(in: whole) {
            heights.setHeight(height(ofLineOfLength: line.length), ofLineAt: line.location)
        }
        expectLinesWhereTheyAre()

        for _ in 0..<60 {
            let location = Int.random(in: 0...text.length, using: &generator)
            let length = min(Int.random(in: 0...30, using: &generator), text.length - location)
            let piece = pieces.randomElement(using: &generator)!
            text.replaceCharacters(in: NSRange(location: location, length: length), with: piece)
            heights.replaceLines(touching: NSRange(location: location, length: length)) { replaced in
                lines(of: text, in: NSRange(
                    location: replaced.location,
                    length: replaced.length + piece.utf16.count - length
                ))
            }
            // A line that was only typed in keeps its height until it is measured or estimated again.
            let start = max(location - 1, 0)
            let edited = NSRange(location: start, length: min(location + piece.utf16.count, text.length) - start)
            heights.estimateAgain(edited) { lines(of: text, in: $0) }
            expectLinesWhereTheyAre()
        }
    }
}
