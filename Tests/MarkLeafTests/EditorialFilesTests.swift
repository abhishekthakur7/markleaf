import AppKit
import SwiftUI
import Testing
@testable import MarkdownEditor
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
        private(set) var sections: MarginSections?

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
        func list() -> MarginTable? {
            first { $0.delegate is MarginFileList.Coordinator }
        }

        var contents: MarginTable? {
            first { $0.delegate is MarginList.Coordinator }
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
        let document = margin.model.workspace.front.documentController
        margin.window.contentView?.addSubview(document.view)
        try margin.window.click(row: 3, of: contents)
        try await wait { !margin.isInTheWindow(contents) }
        // Not with the list, which would go on taking the arrows out of sight.
        #expect(margin.window.firstResponder === document.primary.textView)
    }

    @Test(.timeLimit(.minutes(5)))
    func theArrowsWalkTheContentsFromAClickedSection() async throws {
        let margin = try Margin()
        await margin.model.workspace.open([margin.desk.folder, margin.desk.folder.appendingPathComponent("10.md")])
        margin.show(width: 1200)
        try await wait { (margin.contents?.numberOfRows ?? 0) == 20 }
        let contents = try #require(margin.contents)
        try margin.window.click(row: 3, of: contents)
        // The list follows the section, which follows the click.
        try await wait { margin.sections?.current == 3 && contents.selectedRow == 3 }
        try margin.window.press(.downArrow, in: contents)
        try await wait { margin.sections?.current == 4 }
        try margin.window.press(.upArrow, in: contents)
        try margin.window.press(.upArrow, in: contents)
        try await wait { margin.sections?.current == 2 }
    }

    /// The margin's files list alone, showing a folder that is only described, and what it asks for.
    @MainActor
    private final class Listed {
        let list = MarginFileList.Coordinator()
        private var asked: [String] = []
        private let window: ClickWindow

        init() {
            _ = NSApplication.shared
            list.scrollView.frame = NSRect(x: 0, y: 0, width: 240, height: 200)
            window = ClickWindow(holding: list.scrollView)
            list.actions = MarginFileList.Actions(
                preview: { [unowned self] in asked.append("preview \($0.lastPathComponent)") },
                keep: { [unowned self] in asked.append("keep \($0.lastPathComponent)") },
                toggle: { [unowned self] in asked.append("toggle \($0.name)") }
            )
        }

        /// A name ending in a slash is a folder, unfolded if what follows lies in it. `front` names the
        /// front tab's file, and `linked` others that lead to the same one.
        func show(_ names: [String], front: String? = nil, linked: [String] = [], problem: String? = nil) {
            let url = { (name: String) in URL(filePath: "/folder/\(name)") }
            let files = names.map { name in
                let entry = FolderTree.Entry(url: url(name), isFolder: name.hasSuffix("/"))
                let isExpanded = entry.isFolder && names.contains { $0 != name && $0.hasPrefix(name) }
                let row = FolderTree.Row(
                    entry: entry, depth: name.split(separator: "/").count - 1, isExpanded: isExpanded, problem: problem
                )
                var marks = FileMarks()
                marks.isFront = name == front || linked.contains(name)
                return MarginFile(row: row, marks: marks)
            }
            list.show(
                files, front: front.map(url), font: .system(.serif),
                colors: PageColors(DocumentStyle(design: .editorial).palette)
            )
        }

        /// Whether all of the row shows, and none of it in a fade.
        func isClear(row: Int) -> Bool {
            window.layoutIfNeeded()
            let view = list.scrollView
            let shown = view.convert(list.tableView.rect(ofRow: row), from: list.tableView)
            var (top, bottom) = (0.0, view.bounds.height)
            if let fade = view.layer?.mask as? CAGradientLayer, let colors = fade.colors as? [CGColor],
               let stops = fade.locations?.map({ $0.doubleValue * view.bounds.height }) {
                if colors[0].alpha == 0 { top = stops[1] }
                if colors[3].alpha == 0 { bottom = stops[2] }
            }
            return shown.minY > top - 0.5 && shown.maxY < bottom + 0.5
        }

        func click(row: Int, count: Int = 1) throws {
            window.layoutIfNeeded()
            try window.click(row: row, of: list.tableView, count: count)
        }

        func press(_ key: NSEvent.SpecialKey) throws {
            try window.press(key, in: list.tableView)
        }

        func type(_ character: String) throws {
            list.tableView.keyDown(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: character, isARepeat: false, keyCode: 0
            )))
        }

        func expect(_ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) {
            #expect(asked == expected, sourceLocation: sourceLocation)
            asked = []
        }
    }

    @Test(.timeLimit(.minutes(5)))
    func theFileListLooksOnAClickAndKeepsOnASecondOneOrOnReturn() async throws {
        let listed = Listed()
        let names = ["notes/", "a.md", "b.txt"]
        listed.show(names)

        try listed.click(row: 1)
        listed.expect(["preview a.md"])
        // The second click keeps the file of the first, though the rows have moved under the pointer.
        listed.show(Array(names.dropFirst()))
        try listed.click(row: 1, count: 2)
        listed.expect(["keep a.md"])
        // One whose first click went elsewhere keeps nothing, whatever was clicked here before.
        try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval) + .milliseconds(50))
        try listed.click(row: 1, count: 2)
        listed.expect([])

        listed.show(names)
        try listed.click(row: 1)
        // A folder folds or unfolds, and the arrows go on from where they were.
        try listed.click(row: 0)
        listed.expect(["preview a.md", "toggle notes"])
        try listed.press(.downArrow)
        try listed.press(.carriageReturn)
        listed.expect(["preview b.txt", "keep b.txt"])
        try listed.press(.upArrow)
        try listed.press(.upArrow)
        try listed.press(.rightArrow)
        listed.expect(["preview a.md", "toggle notes"])
    }

    @Test(.timeLimit(.minutes(5)))
    func theArrowsGoIntoAnUnfoldedFolderAndANameTypedGoesToItsRow() throws {
        let listed = Listed()
        listed.show(["notes/", "notes/c.md", "a.md", "b.txt"])
        // A click selects, and the arrows go up from it to the folder.
        try listed.click(row: 1)
        try listed.press(.leftArrow)
        listed.expect(["preview c.md"])
        try listed.press(.rightArrow)
        listed.expect(["preview c.md"])
        try listed.type("b")
        listed.expect(["preview b.txt"])
    }

    /// A link and the file it leads to are both the front file, and only one was asked for.
    @Test(.timeLimit(.minutes(5)))
    func theArrowsStartFromTheRowOfThePathThatWasOpened() throws {
        let listed = Listed()
        listed.show(["a.md", "b.md", "link.md", "z.md"], front: "link.md", linked: ["a.md"])
        try listed.press(.downArrow)
        listed.expect(["preview z.md"])
    }

    @Test(.timeLimit(.minutes(5)))
    func aRowTheListBringsIntoViewIsClearOfTheFades() async throws {
        let listed = Listed()
        listed.show((10..<50).map { "\($0).md" }, front: "30.md")
        try await wait { listed.isClear(row: 20) }
        // On up, past where the view began.
        for row in stride(from: 19, through: 10, by: -1) {
            try listed.press(.upArrow)
            #expect(listed.isClear(row: row))
        }
    }

    @Test(.timeLimit(.minutes(5)))
    func aFolderThatCannotBeListedSaysWhyOnItsRow() throws {
        let listed = Listed()
        listed.show(["locked/"], problem: "No permission.")
        let row = try #require(listed.list.tableView.view(atColumn: 0, row: 0, makeIfNecessary: true))
        #expect(row.toolTip == "No permission.")
    }

    /// A window that says where the pointer is, which for a window that is never shown is nowhere.
    private final class PointedAt: NSWindow {
        var pointer = NSPoint(x: -1, y: -1)
        override var mouseLocationOutsideOfEventStream: NSPoint { pointer }
        override var isKeyWindow: Bool { true }
    }

    @Test(arguments: [true, false])
    func aRowIsUnderThePointerWhenItMovesThereOrAwayWithoutTheMouse(isFile: Bool) throws {
        _ = NSApplication.shared
        let colors = PageColors(DocumentStyle(design: .editorial).palette)
        let view: MarginRowView
        if isFile {
            let file = MarginFileView()
            let entry = FolderTree.Entry(url: URL(filePath: "/folder/a.md"), isFolder: false)
            let row = FolderTree.Row(entry: entry, depth: 0, isExpanded: false)
            file.show(MarginFile(row: row, marks: FileMarks()), font: .systemFont(ofSize: 13), colors: colors)
            view = file
        } else {
            let section = MarginEntryView()
            let item = DocumentOutline.Item(id: 0, level: 1, title: "Guide", location: 0)
            section.show(
                MarginSections.Entry(item: item, isSubsection: false), font: .systemFont(ofSize: 13), colors: colors
            )
            section.setCurrent(false, animated: false)
            view = section
        }
        view.frame = NSRect(x: 0, y: 100, width: 200, height: 26)
        let window = PointedAt(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 300), styleMask: .borderless, backing: .buffered,
            defer: false
        )
        window.contentView?.addSubview(view)
        let label = try #require(view.subviews.lazy.compactMap { $0 as? NSTextField }.first)
        let plain = label.textColor
        // As AppKit does when a scroll or a change of layout moves the view.
        func move(toY y: CGFloat) {
            view.frame.origin.y = y
            view.updateTrackingAreas()
        }
        window.pointer = NSPoint(x: 100, y: 110)
        move(toY: 100)
        #expect(label.textColor != plain)
        move(toY: 200)
        #expect(label.textColor == plain)
    }
}
