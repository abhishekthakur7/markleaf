import Foundation
import MarkdownCore
import Testing

private func substring(_ source: String, _ range: NSRange) -> String {
    (source as NSString).substring(with: range)
}

/// What is left of `range` without the `hidden` ranges, which may overlap.
private func text(of source: String, in range: NSRange, without hidden: [NSRange]) -> String {
    var visible = IndexSet(integersIn: range.lowerBound..<range.upperBound)
    for range in hidden {
        visible.remove(integersIn: range.lowerBound..<range.upperBound)
    }
    return visible.rangeView.map { substring(source, NSRange($0)) }.joined()
}

private func visibleText(_ source: String) -> String {
    text(
        of: source,
        in: NSRange(location: 0, length: source.utf16.count),
        without: MarkdownParser.parse(source).blocks.flatMap(\.hiddenRanges)
    )
}

@Test(arguments: [
    ("***both***", "both"),
    ("~~gone~~", "gone"),
    ("~~gone\nhere~~ x", "gone\nhere x"),
    ("``a`b``", "a`b"),
    ("[site](https://example.com)", "site"),
    ("![alt](pic.png) trailing", "alt trailing"),
    ("## Title", "Title"),
    ("## Title ##", "Title"),
    ("> > deep", "deep"),
    ("- > nested", "- nested"),
    ("- item with **bold**\n  - child `code`", "- item with bold\n  - child code"),
    ("~~~\nfenced\n~~~\n", "fenced\n"),
    ("```\nunclosed", "unclosed"),
    ("````\ncode\n```", "code\n```"),
    ("```\n    ```", "    ```"),
    ("```\n> ```", "> ```"),
    ("a\0b **c** d", "a\0b c d"),
    ("\u{FEFF}> a", "\u{FEFF}a"),
    (
        "\u{FEFF}1. woré漢 d===\n o<!é漢 \r===\n\u{FEFF}`[link](https://example.com) \n\u{FEFF}\n",
        "\u{FEFF}1. woré漢 d===\n o<!é漢 \r===\n\u{FEFF}`link \n\u{FEFF}\n"
    ),
    ("    indented code", "    indented code"),
    ("héllo 🌍 **bold** 漢字 `x`", "héllo 🌍 bold 漢字 x"),
    ("  indented\n**flush** more", "  indented\nflush more"),
    ("windows\r\n  **indented**\r\n", "windows\r\n  indented\r\n"),
    ("one\\\r\n  **two**\r\n", "one\r\n  two\r\n"),
    ("end\\\n\nnext\\", "end\\\n\nnext\\"),
    ("- item\n      deep **bold** x", "- item\n      deep bold x"),
    ("1. item\n   - child\n  lazy `code` x", "1. item\n   - child\n  lazy code x"),
    ("> quote\n  lazy *soft*", "quote\n  lazy soft"),
    ("> - item\n> lazy **bold**", "- item\nlazy bold"),
    ("Title *one*\n  and **two**\n===", "Title one\n  and two"),
    ("- Title\n  ---\n  text", "- Title  text"),
    ("- **x <a\n  href='y'>** z", "- x <a\n  href='y'> z"),
    ("*soft\n  wrap* after **bold**", "soft\n  wrap after bold"),
    ("one\\\n  **two**\\\n    *three* `four`", "one\n  two\n    three four"),
    ("- one\\\n lazy **two**\n three *four*", "- one\n lazy two\n three four"),
    ("one  \n  **two** `three`", "one  \n  two three"),
    ("a `x\n  y\n  z` then **bold**\n  and *soft*", "a x\n  y\n  z then bold\n  and soft"),
    ("- a ``co`de\n more`` then **bold**", "- a co`de\n more then bold"),
    ("- a\n  `code\n  span` then *soft*", "- a\n  code\n  span then soft"),
    ("[site](/url\n  'title') then **bold**\n  and *soft*", "site then bold\n  and soft"),
    ("[one\n  two](/url) then **bold**", "one\n  two then bold"),
    ("x <a\n  href='y'> then **bold**", "x <a\n  href='y'> then bold"),
    ("> a `code\n> span` then **bold**", "a code\nspan then bold"),
    ("> <a\n   href='y'> [site](/url\n   'title') then **bold**", "<a\n   href='y'> site then bold"),
    ("[a]: /b\n'c'\ntext **bold**\n\n[d]: /e\nTitle *soft*\n===", "[a]: /b\n'c'\ntext bold\n\n[d]: /e\nTitle soft"),
    ("> quote\n    > lazy **bold**", "quote\n    > lazy bold"),
    ("[a]: /b\ntext **bold**\nmore\n| h |\n|---|", "[a]: /b\ntext bold\nmore\n| h |\n|---|"),
    ("5 \\* 3, snake\\_case, \\\\*x*", "5 * 3, snake_case, \\x"),
    ("`a\\*` <i t='\\*'> <http://x.y/\\*> \\.", "a\\* <i t='\\*'> http://x.y/\\* ."),
    ("[a]: /b\\_c\nd\\.", "[a]: /b\\_c\nd."),
    ("**Note:*", "*Note:"),
    ("*required**", "required*"),
    ("*f(x, **kw)*", "*f(x, *kw)"),
    ("***y* z*", "*y z"),
    ("**~`4ms`**", "~4ms"),
    ("x *\\\na* y", "x \na y"),
    ("a [![](badge.svg)](https://x) b [](/c&amp;d) e", "a  b  e"),
    ("*a~*", "a~"),
    ("x[\na](u)", "x\na"),
    ("> [a\n> ](u)b", "a\nb"),
    ("[\n](u)", "\n"),
])
func hidesOnlySyntax(source: String, visible: String) {
    #expect(visibleText(source) == visible)
}

/// The app parses in the background, on a thread with a stack this small.
@Test(arguments: ["#a\nb#", "|h|\n|-|\n|#a#|", "![#a#](a.png)"])
func readsInlineSyntaxNestedTooDeepToRecurse(shape: String) async {
    let source = shape.replacing("#", with: String(repeating: "*", count: 5_000))
    let blocks = await withCheckedContinuation { continuation in
        let thread = Thread { continuation.resume(returning: MarkdownParser.parse(source).blocks.count) }
        thread.stackSize = 512 * 1024
        thread.start()
    }
    #expect(blocks == 1)
}

@Test func placesRangesAtACostThatDoesNotGrowAlongALine() {
    let source = String(repeating: ">", count: 50_000) + "é"
    var blocks: [Block] = []
    let time = ContinuousClock().measure { blocks = MarkdownParser.parse(source).blocks }
    #expect(blocks.first?.hiddenRanges.last == NSRange(location: 49_999, length: 1))
    // Far above what one pass over the line takes, and far below one pass for each range.
    #expect(time < .seconds(30))
}

@Test(arguments: [
    ("# One\n\n###### Six", [BlockKind.heading(level: 1), .heading(level: 6)]),
    ("Title\n-----", [.heading(level: 2)]),
    ("---", [.thematicBreak]),
    ("<div>\nraw\n</div>", [.html]),
    ("> # Quoted heading\n> body", [.heading(level: 1), .paragraph]),
    ("![clip](media/clip.MP4?start=2)", [.media(MediaReference(kind: .video, source: "media/clip.MP4?start=2", alternativeText: "clip"))]),
    ("![shot](https://example.com/a.PNG?size=2)", [.media(MediaReference(kind: .image, source: "https://example.com/a.PNG?size=2", alternativeText: "shot"))]),
    ("![*soft* `code` ~~gone~~](a.png)", [.media(MediaReference(kind: .image, source: "a.png", alternativeText: "soft `code` ~gone~"))]),
    ("text ![inline](a.png)", [.paragraph]),
])
func classifiesBlocks(source: String, kinds: [BlockKind]) {
    #expect(MarkdownParser.parse(source).blocks.map(\.kind) == kinds)
}

@Test(arguments: [
    ("<!--\nnote\n-->\n\ntext\n", ["<!--\nnote\n-->\n", "text\n"]),
    ("> <!-- a\n> b\n-->", ["> <!-- a\n> b\n", "-->"]),
    ("    code\n\n\n\ntext", ["    code\n", "text"]),
    ("```\ncode\n\n", ["```\ncode\n\n"]),
    ("- ```\n  code\n\n\ntext", ["- ```\n  code\n\n\n", "text"]),
    ("Title\n    ===\n---", ["Title\n    ===\n---"]),
    ("> Title\n===\n> ---", ["> Title\n===\n> ---"]),
    ("[a]: /u\n![x](y.png)", ["![x](y.png)"]),
])
func coversTheLinesOfEachBlock(source: String, blocks: [String]) {
    #expect(MarkdownParser.parse(source).blocks.map { substring(source, $0.range) } == blocks)
}

@Test func extractsTableContent() throws {
    let source = """
    | Name | Count | Note |
    |:-----|:-----:|-----:|
    | **a** | 1 | `x` |
    | b<br>c<BR />d | <kbd>K</kbd> | |
    """
    let block = try #require(MarkdownParser.parse(source).blocks.first)
    #expect(block.kind == .table(TableContent(
        header: ["Name", "Count", "Note"],
        rows: [["a", "1", "x"], ["b\nc\nd", "<kbd>K</kbd>", ""]],
        alignments: [.leading, .center, .trailing]
    )))
    #expect(block.range == NSRange(location: 0, length: (source as NSString).length))
}

@Test(arguments: [
    ("**Bold** and [a link](https://example.com):\n", "| a |\n|---|\n| 1 |"),
    ("one *two*\n  `three\n  four` **five**\\\nsix [seven](/url\n'eight'):\n", "| a |\n|---|\n| 1 |"),
    ("  one \\| two **three**\r\n    four \\| `five`\r\n", "| a |\r\n|---|\r\n| 1 |"),
    ("- Results **here**\n  and *there*:\n", "  | a |\n  |---|\n  | 1 |"),
    ("> Results **here**\n> and `there\n> too`:\n", "> | a |\n> |---|\n> | 1 |"),
])
func keepsAParagraphAboveATableAsItIsOnItsOwn(above: String, table: String) throws {
    let blocks = MarkdownParser.parse(above + table).blocks
    try #require(blocks.count == 2)
    #expect(blocks[0] == MarkdownParser.parse(above).blocks.first)
    #expect(blocks[1].kind == .table(TableContent(header: ["a"], rows: [["1"]], alignments: [.leading])))
    #expect(blocks[1].range == NSRange(location: above.utf16.count, length: table.utf16.count))
}

/// Tests run on threads with stacks as small as those of the parse in the background.
@Test func parsesQuotesNestedAsDeepAsALineIsLong() {
    let blocks = MarkdownParser.parse(String(repeating: ">", count: 100_000) + "a").blocks
    #expect(blocks.map(\.quoteDepth) == [100_000])
}

@Test(arguments: [
    ("- [a]: /b\n  ", "Title\n", 1, "  ===\n"),
    ("[a]: /b\n", "[12:00:01] message\n", 3000, "---\n"),
])
func titlesAHeadingBelowADefinitionQuickly(definition: String, line: String, count: Int, underline: String) {
    let source = definition + String(repeating: line, count: count) + underline
    var blocks: [Block] = []
    let time = ContinuousClock().measure { blocks = MarkdownParser.parse(source).blocks }
    let start = definition.utf16.count
    #expect(blocks.first?.titleRange == NSRange(location: start, length: source.utf16.count - start))
    // Far above what one pass over the lines takes, and below what a parse for each of them does.
    #expect(time < .seconds(5))
}

@Test(arguments: [
    ("a<br>", "a"),
    ("a<br><br>", "a\n"),
    ("a<br>&#32;", "a"),
    ("a<br>&nbsp;", "a\n\u{A0}"),
    ("<br>a", "\na"),
    ("<br>", "\u{200B}"),
    ("a <br> b", "a\nb"),
    ("a <!-- note --> b", "a b"),
    ("<!-- note --> b", "b"),
    ("a <!-- note -->", "a"),
    ("<!-- note -->", ""),
    ("`a  b`", "a  b"),
    ("^", "^"),
    ("a<br class=\"x\">b", "a\nb"),
    ("a</br>b", "a\nb"),
    ("a<brx>b", "a<brx>b"),
    ("a\0b", "a\u{FFFD}b"),
])
func readsCellAsABrowserShowsIt(source: String, text: String) throws {
    let block = try #require(MarkdownParser.parse("| h |\n|---|\n| \(source) |").blocks.first)
    #expect(block.kind == .table(TableContent(header: ["h"], rows: [[text]], alignments: [.leading])))
}

/// One line for each block in a list: its level, `loose` if it is, its markers as
/// `level:kind(source)` and its text without what a rendered view hides.
private func outline(_ source: String) -> [String] {
    MarkdownParser.parse(source).blocks.compactMap { block in
        guard let list = block.list else { return nil }
        let markers = list.markers.map { marker in
            let kind = switch marker.kind {
            case .bullet: "•"
            case .number(let number): "\(number)"
            }
            let task = marker.checkbox.map { "\($0.isChecked ? "done" : "open")\(substring(source, $0.range))" } ?? ""
            return "\(marker.level):\(kind)\(task)(\(substring(source, marker.range)))"
        }
        let hidden = list.markers.map(\.range) + list.indentation + block.hiddenRanges
        let visible = text(of: source, in: block.range, without: hidden)
        return (["\(list.level)"] + (list.isTight ? [] : ["loose"]) + markers + [visible.trimmingCharacters(in: .newlines)])
            .joined(separator: " ")
    }
}

@Test(arguments: [
    ("- a\n* b\n+ c", ["1 1:•(- ) a", "1 1:•(* ) b", "1 1:•(+ ) c"]),
    ("9. a\n9. b\n\n12) c", ["1 1:9(9. ) a", "1 1:10(9. ) b", "1 1:12(12) ) c"]),
    ("- a\n  1. b\n     - c\n- d", ["1 1:•(- ) a", "2 2:1(1. ) b", "3 3:•(- ) c", "1 1:•(- ) d"]),
    ("- 1. a", ["2 1:•(- ) 2:1(1. ) a"]),
    ("- a\n\n- b\n  - c", ["1 loose 1:•(- ) a", "1 loose 1:•(- ) b", "2 2:•(- ) c"]),
    ("- [ ] a\n- [x] b\n1. [X]  c", ["1 1:•open[ ](- [ ] ) a", "1 1:•done[x](- [x] ) b", "1 1:1done[X](1. [X]  ) c"]),
    ("- [ ] not [x]\n- [ ]\n- [x](/url)\n- [ ]a", ["1 1:•open[ ](- [ ] ) not [x]", "1 1:•open[ ](- [ ]) ", "1 1:•(- ) x", "1 1:•(- ) [ ]a"]),
    ("- [ ] a **b**\n  c `d`", ["1 1:•open[ ](- [ ] ) a b\nc d"]),
    ("> - [x] a\n>   b\n> 1. - [ ] c", ["1 1:•done[x](- [x] ) a\nb", "2 1:1(1. ) 2:•open[ ](- [ ] ) c"]),
    ("- a\n  b\nlazy\n   far", ["1 1:•(- ) a\nb\nlazy\nfar"]),
    ("- a\n\n  b\n\n      code\n        more", ["1 loose 1:•(- ) a", "1 loose b", "1 loose     code\n      more"]),
    ("- ```\n  x\n    y\n  ```\n- # h", ["1 1:•(- ) x\n  y", "1 1:•(- ) h"]),
    ("-     code", ["1 1:•(- )     code"]),
    ("1. a\n   > b\n   > c", ["1 1:1(1. ) a", "1 b\nc"]),
    ("-\ta\n\n\tb\n\t- c", ["1 loose 1:•(-\t) a", "1 loose b", "2 2:•(- ) c"]),
    ("  -   a\n\n      b\n   - c", ["1 loose 1:•(-   ) a", "1 loose b", "1 loose 1:•(- ) c"]),
    ("- \n- - \n-\n  a\n- b", ["1 1:•(- ) ", "2 1:•(- ) 2:•(- ) ", "1 1:•(-) ", "1 a", "1 1:•(- ) b"]),
    ("> -\n> - é🌍 [ ]\r\n", ["1 1:•(-) ", "1 1:•(- ) é🌍 [ ]"]),
    ("para\n\n> quote", []),
    ("\u{FEFF}- a", ["1 1:•(- ) \u{FEFF}a"]),
])
func describesLists(source: String, expected: [String]) {
    #expect(outline(source) == expected)
}

@Test func describesInlineStyles() throws {
    let source = "a **b** *c* `d` ~~e~~ [f](https://g.h)"
    let block = try #require(MarkdownParser.parse(source).blocks.first)
    #expect(block.spans.map { substring(source, $0.range) } == ["b", "c", "d", "e", "f"])
    #expect(block.spans.map(\.style) == [.strong, .emphasis, .code, .strikethrough, .link(destination: "https://g.h")])
}

@Test(arguments: [
    (
        "AT&amp;T &copy; &#169; &#x1F600; &nbsp;",
        ["&amp; &", "&copy; ©", "&#169; ©", "&#x1F600; 😀", "&nbsp; \u{A0}"]
    ),
    ("> [a]: /&amp;\n> *&lt;*\n> `x` &gt;", ["&lt; <", "&gt; >"]),
    ("`&amp;` <i t='&amp;'> <http://x.y/?&amp;> [a](/&amp;) \\&amp; &amp &nosuch;\n\n    &amp;", []),
])
func reportsWhatCharacterReferencesStandFor(source: String, references: [String]) {
    let spans = MarkdownParser.parse(source).blocks.flatMap(\.spans)
    #expect(spans.compactMap { span in
        guard case .character(let character) = span.style else { return nil }
        return "\(substring(source, span.range)) \(character)"
    } == references)
}
