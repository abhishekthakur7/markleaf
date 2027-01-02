import AppKit
import MarkdownCore
import Testing
@testable import MarkdownEditor

@MainActor
@Test(arguments: [
    "| a | b |\n|---|---|\n| | |\n| x | |\n| | |",
    "| |\n|---|\n| x |",
    "| h |\n|---|\n| <br> |",
    "| a<br>b |\n|---|\n| c<br><br> |",
    "| h |\n|---|\n| a&#xB;b |",
])
func estimatesTheHeightATableIsLaidOutAt(source: String) throws {
    guard case .table(let content) = try #require(MarkdownParser.parse(source).blocks.first).kind else {
        Issue.record("not a table")
        return
    }
    for design in DocumentStyle.Design.allCases {
        let style = Theme(DocumentStyle(design: design)).table
        let measured = TableLayout(content: content, style: style).measure(fitting: 700)
        #expect(style.height(of: content) == measured.size.height, "\(design), rows \(measured.rowHeights)")
    }
}

/// Neither header-only tables nor cells with nothing in them have any text to be seen by.
@MainActor
@Test(arguments: [
    "| |\n|---|\n| <br> |",
    "| | |\n|---|---|",
])
func aTableWithNothingInItCanStillBeSeen(source: String) async throws {
    let document = await openDocument(source + "\n")
    let textView = document.controller.primary.textView
    var found: TableView?
    #expect(await waitUntil {
        document.renderNow()
        found = firstView(TableView.self, in: textView)
        return found != nil
    })
    let table = try #require(found)
    #expect(table.frame.width > (document.textWidth ?? 0) / 2)
    let drawing = try #require(table.bitmapImageRepForCachingDisplay(in: table.bounds))
    table.cacheDisplay(in: table.bounds, to: drawing)
    #expect((0..<drawing.pixelsHigh).contains { y in
        (drawing.colorAt(x: drawing.pixelsWide / 2, y: y)?.alphaComponent ?? 0) > 0
    })
}

@MainActor
@Test(arguments: [
    // Words that do not all fit: a web address is one of them.
    (
        "| a | b | c | d | Count |\n|---|---|---|---|---|\n"
            + String(repeating: "| https://example.com/reports/2027/quarterly/summary.csv ", count: 4) + "| 12 |",
        700.0
    ),
    // Words that all fit, beside text that does not.
    ("| Notes | Row count |\n|---|---|\n| " + String(repeating: "word ", count: 40) + "| 12 rows |", 300.0),
])
func aNarrowColumnIsNotSqueezedByWideOnes(source: String, page: CGFloat) throws {
    guard case .table(let content) = try #require(MarkdownParser.parse(source).blocks.first).kind else {
        Issue.record("not a table")
        return
    }
    let style = Theme(DocumentStyle(design: .native)).table
    let layout = TableLayout(content: content, style: style)
    let widths = layout.measure(fitting: page).columnWidths
    let needed = layout.rows.compactMap { $0.last?.size().width }.max() ?? 0
    #expect(try #require(widths.last) - style.columnGap >= needed, "\(widths)")
    #expect(abs(widths.reduce(0, +) - page) < 0.01)
}

/// Apart from the test, as the compiler takes too long over them as its arguments.
private let crowdedTables: [(source: String, page: CGFloat)] = {
    // Too many columns for the page with the usual gaps between them.
    let manyColumns: String = String(repeating: "| 2027 ", count: 18) + "|\n" + String(repeating: "|---", count: 18) + "|"
    // Short words, beside words so long that the room is nearly all theirs.
    let address: String = String(repeating: "| https://example.com/reports/2027/quarterly/summary.csv ", count: 2)
    let longWords: String = "| a | b | c |\n|---|---|---|\n" + address + "| a b c d e f g h |"
    return [(manyColumns, 680), (longWords, 600)]
}()

@MainActor
@Test(arguments: crowdedTables)
func noColumnOfATableIsTooNarrowToRead(source: String, page: CGFloat) throws {
    guard case .table(let content) = try #require(MarkdownParser.parse(source).blocks.first).kind else {
        Issue.record("not a table")
        return
    }
    let style = Theme(DocumentStyle(design: .native)).table
    let measurement = TableLayout(content: content, style: style).measure(fitting: page)
    let narrowest = measurement.columnWidths.enumerated().map { $1 - measurement.gap(before: $0) }.min() ?? 0
    #expect(narrowest >= 2 * style.cell.font.pointSize, "\(measurement.columnWidths)")
    #expect(abs(measurement.size.width - page) < 0.01)
}

/// Only the rows in sight are drawn again, which must come out as they do when all are.
@MainActor
@Test func partOfATableIsDrawnAsItIsWithTheWholeOfIt() throws {
    let source = "| n | text |\n|---|---|\n" + (1...40).map { "| \($0) | row<br>\($0) |" }.joined(separator: "\n")
    guard case .table(let content) = try #require(MarkdownParser.parse(source).blocks.first).kind else {
        Issue.record("not a table")
        return
    }
    let layout = TableLayout(content: content, style: Theme(DocumentStyle(design: .editorial)).table)
    let view = TableView(layout: layout)
    view.frame = CGRect(origin: .zero, size: layout.measure(fitting: 300).size)

    func drawing(of rect: CGRect) throws -> NSBitmapImageRep {
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        return bitmap
    }
    let whole = try drawing(of: view.bounds)
    let scale = whole.pixelsWide / Int(view.bounds.width)
    // The top of the table, some rows of its middle and its end.
    for top in [0, (view.bounds.height / 2).rounded(), view.bounds.height - 90] {
        let part = try drawing(of: CGRect(x: 0, y: top, width: view.bounds.width, height: 90))
        let differing = (0..<part.pixelsHigh).filter { y in
            (0..<part.pixelsWide).contains { x in part.colorAt(x: x, y: y) != whole.colorAt(x: x, y: Int(top) * scale + y) }
        }
        #expect(differing == [], "from \(top)")
    }
}
