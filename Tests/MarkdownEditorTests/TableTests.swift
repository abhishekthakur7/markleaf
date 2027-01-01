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
