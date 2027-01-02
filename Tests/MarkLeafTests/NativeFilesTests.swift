import AppKit
import SwiftUI
import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

/// The Native sidebar's files list in a window that is never shown, clicked and typed in as a reader would.
@MainActor
private struct ShownFiles {
    let desk: Desk
    private let window: ClickWindow
    private let table: NSTableView

    /// A folder holding `sub/c.md`, `a.md` and `b.txt`.
    init() async throws {
        desk = try Desk()
        _ = try desk.file("sub/c.md", "# C\n")
        _ = try desk.file("a.md", "# A\n")
        _ = try desk.file("b.txt", "b\n")
        await desk.workspace.open([desk.folder])
        let host = NSHostingView(rootView: FileList(workspace: desk.workspace).frame(width: 240, height: 400))
        host.frame = NSRect(x: 0, y: 0, width: 240, height: 400)
        window = ClickWindow(holding: host)
        func tables(in view: NSView) -> [NSTableView] {
            (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap(tables)
        }
        var found: NSTableView?
        try await wait {
            host.layoutSubtreeIfNeeded()
            found = tables(in: host).first
            return found?.numberOfRows == 3
        }
        table = try #require(found)
    }

    var rows: Int { table.numberOfRows }
    var selected: String? { name(atRow: table.selectedRow) }
    var front: String? { desk.workspace.front.fileURL?.lastPathComponent }
    var previewed: String? { desk.workspace.preview?.fileURL?.lastPathComponent }

    private func name(atRow row: Int) -> String? {
        (table.view(atColumn: 0, row: row, makeIfNecessary: true) as? NSTableCellView)?.textField?.stringValue
    }

    func toolTip(of name: String) -> String? {
        (0..<rows).first { self.name(atRow: $0) == name }
            .flatMap { table.view(atColumn: 0, row: $0, makeIfNecessary: true)?.toolTip }
    }

    func click(_ name: String, times: Int = 1) throws {
        let row = try #require((0..<rows).first { self.name(atRow: $0) == name })
        for count in 1...times {
            try window.click(row: row, of: table, count: count)
        }
    }

    func press(_ key: NSEvent.SpecialKey) throws {
        try window.press(key, in: table)
    }
}

@MainActor
struct NativeFilesTests {
    @Test(.timeLimit(.minutes(5)))
    func oneClickPreviewsTwoKeepAndAFolderUnfolds() async throws {
        let files = try await ShownFiles()
        try files.click("a.md")
        try await wait { files.previewed == "a.md" }
        try files.click("b.txt")
        try await wait { files.previewed == "b.txt" }
        try files.click("b.txt", times: 2)
        try await wait { files.desk.workspace.preview == nil }
        #expect(files.front == "b.txt")
        try files.click("sub")
        try await wait { files.rows == 4 }
        #expect(files.selected == "b.txt")
    }

    @Test(.timeLimit(.minutes(5)))
    func theKeyboardWalksTheTreeAndKeeps() async throws {
        let files = try await ShownFiles()
        try files.click("a.md")
        try await wait { files.previewed == "a.md" }
        try files.press(.upArrow)
        #expect(files.selected == "sub")
        try files.press(.rightArrow)
        try await wait { files.rows == 4 }
        try files.press(.rightArrow)
        try await wait { files.front == "c.md" }
        try files.press(.leftArrow)
        #expect(files.selected == "sub")
        try files.press(.leftArrow)
        try await wait { files.rows == 3 }
        try files.press(.downArrow)
        try await wait { files.front == "a.md" }
        try files.press(.carriageReturn)
        try await wait { files.desk.workspace.preview == nil }
        #expect(files.front == "a.md")
    }

    @Test(.timeLimit(.minutes(5)))
    func aFolderThatCannotBeListedSaysWhyOnItsRow() async throws {
        let files = try await ShownFiles()
        let sub = files.desk.folder.appendingPathComponent("sub")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: sub.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: sub.path) }
        try files.click("sub")
        try await wait { files.toolTip(of: "sub") != "sub" }
        #expect(files.toolTip(of: "sub") == files.desk.workspace.folder?.rows.first?.problem)
    }

    /// With room to spare, with some to share, with some tabs in the menu, and with less than one needs.
    @Test(arguments: [(room: 1200.0, width: 180.0), (660, 110), (360, 316.0 / 3), (120, 76)] as [(Double, Double)])
    func theShownTabsShareTheRoomBesideTheMenu(_ tabs: (room: Double, width: Double)) {
        let fit = TabWidths(least: Array(repeating: 100, count: 6), front: 5, first: 0, room: tabs.room)
        #expect(!fit.widths.isEmpty && fit.widths.count == fit.shown.count)
        #expect(fit.widths.allSatisfy { abs($0 - tabs.width) < 0.001 })
    }

    @Test func collapsedSectionsStayForTheNextListOfTheTab() throws {
        let folds = OutlineFolds()
        func table() throws -> (list: OutlineList, table: NSTableView) {
            let list = OutlineList(style: .panel, folds: folds, undoTarget: NSObject()) { _ in }
            list.show([.init(id: 0, level: 1, title: "Guide", location: 0), .init(id: 1, level: 2, title: "Usage", location: 9),
                       .init(id: 2, level: 3, title: "Flags", location: 19)])
            list.belong(to: URL(filePath: "/guide.md"))
            return (list, try #require(list.scrollView.documentView as? NSTableView))
        }
        let first = try table()
        let usage = try #require(first.table.view(atColumn: 0, row: 1, makeIfNecessary: true))
        try #require(usage.subviews.compactMap { $0 as? NSButton }.first).performClick(nil)
        #expect(first.table.numberOfRows == 2)
        #expect(try table().table.numberOfRows == 2)
    }
}
