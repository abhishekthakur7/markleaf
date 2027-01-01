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
