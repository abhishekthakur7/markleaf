import AppKit
import MarkdownEditor
import SwiftUI
import Testing
@testable import MarkLeaf

@MainActor
struct EditorialFilesTests {
    @Test(arguments: [
        // Both fit.
        (upper: 100.0, lower: 200.0, split: 0.55, gets: (100.0, 200.0)),
        // What one leaves of its share the other has.
        (upper: 100.0, lower: 900.0, split: 0.55, gets: (100.0, 300.0)),
        (upper: 900.0, lower: 100.0, split: 0.55, gets: (300.0, 100.0)),
        (upper: 900.0, lower: 900.0, split: 0.55, gets: (220.0, 180.0)),
        // A share dragged far in the sidebar, which goes by the same setting, still leaves three rows.
        (upper: 900.0, lower: 900.0, split: 0.9, gets: (322.0, 78.0)),
    ])
    func theListsInTheMarginShareItsHeight(_ sizes: (upper: Double, lower: Double, split: Double, gets: (Double, Double))) {
        let heights = MarginSplit.heights(upper: sizes.upper, lower: sizes.lower, room: 400, split: sizes.split)
        #expect(abs(heights.upper - sizes.gets.0) < 0.001)
        #expect(abs(heights.lower - sizes.gets.1) < 0.001)
    }

    /// The margin of an Editorial window on a folder of forty documents, in a window that is never seen.
    @MainActor
    private final class Margin {
        let desk: Desk
        let model = AppModel(settings: AppSettings(store: nil))
        private(set) var window: ClickWindow!
        private let host = NSHostingView(rootView: AnyView(EmptyView()))
        private var sections: MarginSections?

        init() throws {
            desk = try Desk()
            model.settings.design = .editorial
            model.workspace.style = model.settings.style
            let text = (1...20).map { "## Section \($0)\n\ntext\n\n" }.joined()
            for number in 10..<50 {
                _ = try desk.file("\(number).md", text)
            }
            host.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
            window = ClickWindow(holding: host)
        }

        func show(width: CGFloat, isPointerAtEdge: Bool = false) {
            sections = sections ?? MarginSections(model.workspace.front.documentController.outline)
            host.rootView = AnyView(
                MarginContents(
                    model: model, sections: sections, page: CGSize(width: width, height: 700),
                    isPointerAtEdge: isPointerAtEdge
                )
                .frame(width: 1200, height: 700, alignment: .topLeading)
            )
        }

        /// The list of the kind that is in the window, laid out as things now stand.
        func list() -> MarginFileTable? {
            first { _ in true }
        }

        /// The contents' list, which is the plain one of the two kinds.
        var contents: SectionTableView? {
            first { !($0 is MarginFileTable) }
        }

        private func first<Table: NSTableView>(where matches: @escaping (Table) -> Bool) -> Table? {
            host.layoutSubtreeIfNeeded()
            func find(in view: NSView) -> Table? {
                if let table = view as? Table, matches(table) { return table }
                return view.subviews.lazy.compactMap(find).first
            }
            return find(in: host)
        }

        func isInTheWindow(_ view: NSView) -> Bool {
            view.convert(view.bounds, to: nil).maxX > 0
        }
    }

    @Test(.timeLimit(.minutes(5)))
    func theFileListKeepsItsPlaceAndTheKeyboardWhenTheMarginNarrows() async throws {
        let margin = try Margin()
        let workspace = margin.model.workspace
        await workspace.open([margin.desk.folder, margin.desk.folder.appendingPathComponent("10.md")])
        margin.show(width: 1200)
        try await wait { margin.list() != nil && margin.contents != nil }
        let list = try #require(margin.list())
        let clip = try #require(list.enclosingScrollView?.contentView)
        try margin.window.click(row: 0, of: list)
        clip.scroll(to: NSPoint(x: 0, y: 300))
        margin.window.makeFirstResponder(list)

        margin.show(width: 600)
        try await wait { margin.list().map { !margin.isInTheWindow($0) } == true }
        #expect(margin.list() === list)
        #expect(margin.window.firstResponder === list)
        #expect(clip.bounds.minY == 300)
        try margin.window.press(.downArrow, in: list)
        try await wait { workspace.front.targetURL?.lastPathComponent == "11.md" }

        // Another folder's list is another list, which starts at its top.
        let other = try Margin()
        clip.scroll(to: NSPoint(x: 0, y: 300))
        margin.show(width: 1200)
        await workspace.open([other.desk.folder])
        try await wait { margin.list().map { $0 !== list } == true }
        #expect(margin.list()?.enclosingScrollView?.contentView.bounds.minY == 0)
    }

    @Test(.timeLimit(.minutes(5)))
    func aRowStaysUnderThePointerForASecondClickThoughItsFileBringsContents() async throws {
        let margin = try Margin()
        await margin.model.workspace.open([margin.desk.folder])
        margin.show(width: 1200)
        try await wait { margin.list() != nil }
        let list = try #require(margin.list())
        let height = { _ = margin.list(); return list.enclosingScrollView?.frame.height ?? 0 }
        let full = height()
        let clicked = ContinuousClock.now
        try margin.window.click(row: 5, of: list)
        // The contents arrive and take their share of the column, but not before a second click has had
        // its time.
        try await wait { height() < full }
        #expect(ContinuousClock.now - clicked >= .seconds(NSEvent.doubleClickInterval))
        #expect(margin.model.workspace.front.targetURL?.lastPathComponent == "15.md")
    }

    @Test(.timeLimit(.minutes(5)))
    func theCardFromTheWindowsEdgeClosesWhenASectionIsChosen() async throws {
        let margin = try Margin()
        await margin.model.workspace.open([margin.desk.folder, margin.desk.folder.appendingPathComponent("10.md")])
        margin.model.settings.showsSidebar = false
        margin.show(width: 1200, isPointerAtEdge: true)
        try await wait { margin.contents.map(margin.isInTheWindow) == true }
        let contents = try #require(margin.contents)
        try margin.window.click(row: 3, of: contents)
        try await wait { !margin.isInTheWindow(contents) }
    }

    @Test(.timeLimit(.minutes(5)))
    func theFileListLooksOnAClickAndKeepsOnASecondOneOrOnReturn() throws {
        _ = NSApplication.shared
        var asked: [String] = []
        let list = MarginFileList.Coordinator()
        list.actions = MarginFileList.Actions(
            preview: { asked.append("preview \($0.lastPathComponent)") },
            keep: { asked.append("keep \($0.lastPathComponent)") },
            toggle: { asked.append("toggle \($0.name)") }
        )
        let files = ["notes/", "a.md", "b.txt"].map { name in
            let entry = FolderTree.Entry(url: URL(filePath: "/folder/\(name)"), isFolder: name.hasSuffix("/"))
            return MarginFile(row: FolderTree.Row(entry: entry, depth: 0, isExpanded: false), marks: FileMarks())
        }
        let colors = PageColors(DocumentStyle(design: .editorial).palette)
        list.scrollView.frame = NSRect(x: 0, y: 0, width: 240, height: 200)
        let window = ClickWindow(holding: list.scrollView)
        list.show(files, front: nil, font: .system(.serif), colors: colors)
        let table = list.tableView
        func click(row: Int, count: Int = 1) throws {
            window.layoutIfNeeded()
            try window.click(row: row, of: table, count: count)
        }
        func press(_ key: NSEvent.SpecialKey) throws {
            try window.press(key, in: table)
        }
        func expect(_ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(asked == expected, sourceLocation: sourceLocation)
            asked = []
        }

        try click(row: 1)
        expect(["preview a.md"])
        // The second click keeps the file of the first, though the rows have moved under the pointer.
        list.show(Array(files.dropFirst()), front: nil, font: .system(.serif), colors: colors)
        try click(row: 1, count: 2)
        expect(["keep a.md"])

        list.show(files, front: nil, font: .system(.serif), colors: colors)
        try click(row: 0)
        expect(["toggle notes"])
        try press(.downArrow)
        try press(.downArrow)
        try press(.carriageReturn)
        expect(["preview a.md", "preview b.txt", "keep b.txt"])
        try press(.upArrow)
        try press(.upArrow)
        try press(.rightArrow)
        expect(["preview a.md", "toggle notes"])
    }
}
