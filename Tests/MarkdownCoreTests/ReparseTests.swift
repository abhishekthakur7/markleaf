import Foundation
@testable import MarkdownCore
import Testing

private let sample = "# Title\n\nfirst paragraph\n\nsecond paragraph\n"

private let article = """
# Title

Opening paragraph with a [reference][ref] and **bold** text.

## Section

- first item
- second item
  continued

    indented code

> quoted
> text

```swift
let value = 1
```

| a | b |
|---|---|
| 1 | 2 |

Closing paragraph, see [ref].

[ref]: https://example.com

"""

private let checklist = """
Before the list.

1. first
2. second
   - [ ] nested task
   - [x] done task

     its second paragraph
3. third
   > quoted
   > - deep

After the list.

- far away

  > quote

"""

private let ledTable = """
Before.

Results:
2. a | b
---|---
| 1 | 2 |

After.

"""

/// The smallest replacement that turns `old` into `new`.
private func change(from old: String, to new: String) -> TextChange {
    let before = Array(old.utf16)
    let after = Array(new.utf16)
    var prefix = 0
    while prefix < min(before.count, after.count), before[prefix] == after[prefix] {
        prefix += 1
    }
    var suffix = 0
    while suffix < min(before.count, after.count) - prefix,
          before[before.count - 1 - suffix] == after[after.count - 1 - suffix] {
        suffix += 1
    }
    return TextChange(
        range: NSRange(location: prefix, length: before.count - prefix - suffix),
        newLength: after.count - prefix - suffix
    )
}

private func reparse(from old: String, to new: String) -> Reparse {
    MarkdownParser.reparse(MarkdownParser.parse(old), after: change(from: old, to: new), in: new as NSString)
}

private func replacing(_ target: String, with replacement: String, in source: String = article) -> String {
    precondition(source.contains(target))
    return source.replacingOccurrences(of: target, with: replacement)
}

@Test(arguments: [
    ("typing at the very start", article, "x" + article),
    ("typing at the very end", article, article + "more"),
    ("typing inside a list", article, replacing("second item", with: "second **item**")),
    ("opening a fence above everything", article, replacing("Opening", with: "```\nOpening")),
    ("removing a closing fence", article, replacing("let value = 1\n```", with: "let value = 1\n")),
    ("opening an HTML comment", article, replacing("## Section", with: "<!-- ## Section")),
    ("joining two paragraphs", sample, replacing("paragraph\n\nsecond", with: "paragraph\nsecond", in: sample)),
    ("continuing a paragraph into the heading below it", "para\n# Heading\n\nrest\n", "para\nx# Heading\n\nrest\n"),
    ("a paragraph becoming a list takes in the code below it", "para\n\n    code\n\nend\n", "- para\n\n    code\n\nend\n"),
    ("underlining a paragraph into a heading", sample, replacing("first paragraph\n", with: "first paragraph\n===\n", in: sample)),
    ("a link resolved by a definition elsewhere", article, replacing("**bold** text", with: "**bold** text, [ref]")),
    ("adding a definition resolves links elsewhere", replacing("[ref]: https://example.com\n", with: ""), article),
    ("removing a definition unresolves links elsewhere", article, replacing("[ref]: https://example.com\n", with: "")),
    ("editing a definition", article, replacing("example.com", with: "example.org")),
    ("a definition directly above text", sample, replacing("first", with: "[a]: /a\nfirst [a]", in: sample)),
    ("removing a definition inside a task", "[q]\n\na\n\nb\n\n- [ ] [q]: /q\n", "[q]\n\na\n\nb\n\n- [ ] [q] /q\n"),
    (
        "a definition below one of attributes",
        "^[a]: x\n[r]: /u\ntext\n\none\n\ntwo\n\nthree\n\n[r]\n",
        "^[a]: x\n[r]: /u\ntext\n\none\n\ntwo\n\nthree\n\n[r] x\n"
    ),
    ("a definition inside a quote", article, replacing("> quoted", with: "> [q]: /q\n> quoted [q]")),
    (
        "a definition kept inside a paragraph by the line after it",
        "see [ref]\n\nmiddle\n\nmore\n\nlast\n\n[ref]: https://example.com\n- \nmarker\n",
        "see x [ref]\n\nmiddle\n\nmore\n\nlast\n\n[ref]: https://example.com\n- \nmarker\n"
    ),
    ("adding an item renumbers those after it", checklist, replacing("2. second", with: "2. new\n2. second", in: checklist)),
    ("removing an item", checklist, replacing("1. first\n", with: "", in: checklist)),
    ("changing the first number of a list", checklist, replacing("1. first", with: "7. first", in: checklist)),
    ("nesting an item deeper", checklist, replacing("3. third", with: "   3. third", in: checklist)),
    ("ticking a task", checklist, replacing("[ ]", with: "[x]", in: checklist)),
    ("turning a tight list loose", checklist, replacing("1. first\n", with: "1. first\n\n", in: checklist)),
    ("emptying an item", checklist, replacing("1. first", with: "1. ", in: checklist)),
    ("emptying the text", article, ""),
    ("starting from nothing", "", article),
    ("typing in a sentence above a table", ledTable, replacing("Results", with: "Results *so far*", in: ledTable)),
    ("typing in a cell of a table below a sentence", ledTable, replacing("| 1 |", with: "| 10 |", in: ledTable)),
    ("joining a sentence to the table below it", ledTable, replacing("Results:\n", with: "Results:", in: ledTable)),
    ("typing after a table whose header would start a list on its own", ledTable, replacing("After", with: "After that", in: ledTable)),
    ("a byte order mark where the parse restarts", "# A\n\n\u{FEFF}# B\n\ntext\n", "# A\n\n\u{FEFF}# B\n\ntexts\n"),
    (
        "a byte order mark at the start, with a definition past the window",
        "\u{FEFF}# A\n\ntext\n\none\n\ntwo\n\nthree\n\n[r]: /u\n",
        "\u{FEFF}# A\n\ntexts\n\none\n\ntwo\n\nthree\n\n[r]: /u\n"
    ),
    (
        "a byte order mark ahead of a definition at the start",
        "\u{FEFF}[r]: /u\ntext\n\none\n\ntwo\n\nthree\n\n[r]\n",
        "\u{FEFF}[r]: /u\ntext\n\none\n\ntwo\n\nthree\n\n[r] x\n"
    ),
    ("text outside ASCII", "héllo 🌍\n\n漢字 text\n\nend\n", "héllo 🌍\n\n漢字 *text*\n\nend\n"),
])
func reparsingGivesWhatParsingAfreshGives(_: String, old: String, new: String) {
    #expect(reparse(from: old, to: new).document == MarkdownParser.parse(new))
}

@Test(arguments: ["", "<!-- a\nb -->\n\n"])
func aSmallEditToALongTextParsesOnlyAroundIt(opening: String) {
    let old = opening + (1...500).map { "paragraph \($0)\n" }.joined(separator: "\n")
    let new = replacing("paragraph 250\n", with: "paragraph *250*\n", in: old)
    let result = MarkdownParser.reparse(
        MarkdownParser.parse(old), after: change(from: old, to: new), in: new as NSString, parsingAtMost: 200
    )
    #expect(!result.document.isProvisional)
    let touched = result.changedRange.map { Array(result.document.blocks(overlapping: $0)) }
    #expect(touched == [result.document.blocks[result.document.blocks.count - 251]])
}

// MARK: - Provisional documents

@Test(arguments: [
    ("typing below a block", "one\n\ntwo\n", "one\nx\ntwo\n", ["one\n", "two\n"]),
    ("typing at the end of a last line", "one\n\ntwo", "one\n\ntwox", ["one\n"]),
    ("completing a line end", "one\r", "one\r\n", []),
    ("joining the next line on", "# one\ntwo\n", "# onetwo\n", []),
    ("typing at the start of a block", "one\n\ntwo\n", "one\n\nxtwo\n", ["one\n"]),
    ("adding a line above a block", "one\n\ntwo\n", "one\n\n\ntwo\n", ["one\n", "two\n"]),
    ("removing the line above a block", "one\n\n# two\n", "# two\n", ["# two\n"]),
])
func aProvisionalDocumentLeavesOutTheBlocksWhoseLinesChanged(_: String, old: String, new: String, kept: [String]) {
    let result = MarkdownParser.reparse(
        MarkdownParser.parse(old), after: change(from: old, to: new), in: new as NSString, parsingAtMost: 0
    )
    #expect(result.document.isProvisional)
    #expect(result.document.blocks.map { (new as NSString).substring(with: $0.range) } == kept)
}

// MARK: - Random edits

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var value = state
        value = (value ^ (value >> 30)) &* 0xBF58_476D_1CE4_E5B9
        value = (value ^ (value >> 27)) &* 0x94D0_49BB_1331_11EB
        return value ^ (value >> 31)
    }
}

private let fragments = [
    "word ", "**bold** ", "*soft* ", "`code` ", "[link](https://example.com) ", "[ref] ", "[text][ref] ",
    "\n", "\n", "\n\n", "\n\n", "# ", "## ", "- ", "  - ", "1. ", "- [ ] ", "[x] ", "+\n", "> ", "    ", "\t",
    "```\n", "```swift\n", "~~~\n", "---\n", "===\n", "| a | b |\n|---|---|\n| 1 | 2 |\n",
    "[ref]: https://example.com\n", "[other]: /url \"title\"\n", "[^1]: a footnote in words\n",
    "<!-- ", " -->", "~~", "<div>\n", "</div>\n", "![alt](pic.png)\n", "é漢 ", "\\", "\\\n", "  \n", "[", "]", ":", "\r\n",
]

private func blocksOutsideChangedRangeOnlyMoved(_ reparse: Reparse, old: ParsedDocument, change: TextChange) -> Bool {
    let oldBlocks = Dictionary(uniqueKeysWithValues: old.blocks.map { ($0.range.location, $0) })
    return reparse.document.blocks.allSatisfy { block in
        if let changed = reparse.changedRange, NSIntersectionRange(changed, block.range).length > 0 {
            return true
        }
        let oldLocation = block.range.location < change.range.location
            ? block.range.location
            : block.range.location - change.lengthDelta
        return oldBlocks[oldLocation].map { $0.moved(by: block.range.location - $0.range.location) == block } ?? false
    }
}

private func agree(_ first: ParsedDocument, _ second: ParsedDocument, outside range: NSRange?) -> Bool {
    func clear(_ document: ParsedDocument) -> [Block] {
        document.blocks.filter { block in range.map { NSIntersectionRange($0, block.range).length == 0 } ?? true }
    }
    return clear(first) == clear(second)
}

/// With a limit, a reparse may come out provisional instead of exact. Either way it has to say
/// truthfully what it changed, and the full parse that replaces a provisional one has to as well.
@Test(arguments: Array(1...16) as [UInt64], [Int.max, 150])
func reparsingHoldsUpThroughRandomEdits(seed: UInt64, limit: Int) throws {
    var generator = SeededGenerator(state: seed)
    var text = article + article
    var document = MarkdownParser.parse(text)
    var provisionalResults = 0
    for step in 0..<400 {
        let current = text as NSString
        let location = Int.random(in: 0...current.length, using: &generator)
        let removes = Int.random(in: 0..<10, using: &generator) < 4
        let length = removes ? min(Int.random(in: 1...40, using: &generator), current.length - location) : 0
        let inserted = removes && Bool.random(using: &generator) ? "" : fragments.randomElement(using: &generator)!
        let range = NSRange(location: location, length: length)
        let edit = TextChange(range: range, newLength: (inserted as NSString).length)
        let next = current.replacingCharacters(in: range, with: inserted)

        let reparse = MarkdownParser.reparse(document, after: edit, in: next as NSString, parsingAtMost: limit)
        let fresh = MarkdownParser.parse(next)
        let comment: Comment = "step \(step): \(text.debugDescription) with \(range) replaced by \(inserted.debugDescription)"
        try #require(blocksOutsideChangedRangeOnlyMoved(reparse, old: document, change: edit), comment)
        text = next
        if reparse.document.isProvisional {
            provisionalResults += 1
            let correction = Reparse(replacing: reparse.document, with: fresh)
            try #require(correction.document == fresh, comment)
            try #require(agree(reparse.document, fresh, outside: correction.changedRange), comment)
            // The full parse can land at once or after more edits.
            document = Bool.random(using: &generator) ? fresh : reparse.document
        } else {
            try #require(reparse.document == fresh, comment)
            document = reparse.document
        }
    }
    #expect((provisionalResults > 0) == (limit < .max))
}
