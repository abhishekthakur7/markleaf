import AppKit
import MarkdownEditor
import Testing
@testable import MarkLeaf

@MainActor
struct EditorialFilesTests {
    @Test(arguments: [
        // Both fit.
        (upper: 100.0, lower: 200.0, gets: (100.0, 200.0)),
        // What one leaves of its share the other has.
        (upper: 100.0, lower: 900.0, gets: (100.0, 300.0)),
        (upper: 900.0, lower: 100.0, gets: (300.0, 100.0)),
        (upper: 900.0, lower: 900.0, gets: (220.0, 180.0)),
    ])
    func theListsInTheMarginShareItsHeight(_ sizes: (upper: Double, lower: Double, gets: (Double, Double))) {
        let heights = MarginSplit.heights(upper: sizes.upper, lower: sizes.lower, room: 400, split: 0.55)
        #expect(abs(heights.upper - sizes.gets.0) < 0.001)
        #expect(abs(heights.lower - sizes.gets.1) < 0.001)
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
