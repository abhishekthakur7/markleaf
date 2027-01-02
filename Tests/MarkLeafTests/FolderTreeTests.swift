import Foundation
import Testing
@testable import MarkLeaf

@MainActor
struct FolderTreeTests {
    private final class Folder {
        let url = URL(filePath: NSTemporaryDirectory()).appending(component: "Tree-\(UUID().uuidString)", directoryHint: .isDirectory)

        /// A path ending in a slash makes a folder, any other an empty file.
        init(_ paths: String...) throws {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try paths.forEach(add)
        }

        deinit { try? FileManager.default.removeItem(at: url) }

        func add(_ path: String) throws {
            let item = url.appending(path: path)
            let isFolder = path.hasSuffix("/")
            try FileManager.default.createDirectory(
                at: isFolder ? item : item.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !isFolder { try Data().write(to: item) }
        }
    }

    /// Each row's name indented by its depth, folders marked with a slash, unfolded ones with a minus.
    private func listed(_ tree: FolderTree) -> [String] {
        tree.rows.map { row in
            String(repeating: "  ", count: row.depth) + (row.isExpanded ? "-" : "")
                + row.entry.name + (row.entry.isFolder ? "/" : "")
        }
    }

    private func toggle(_ name: String, in tree: FolderTree) throws {
        tree.toggle(try #require(tree.rows.first { $0.entry.name == name }).entry)
    }

    @Test func showsFoldersFirstInTheFindersOrderWithoutWhatIsHidden() throws {
        let folder = try Folder("note 10.md", "Note 2.md", "zoo/", "Art.app/Contents/", ".hidden", ".git/", "secret.md")
        var secret = folder.url.appending(path: "secret.md")
        var values = URLResourceValues()
        values.isHidden = true
        try secret.setResourceValues(values)
        try FileManager.default.createSymbolicLink(
            atPath: folder.url.appending(path: "link").path, withDestinationPath: "zoo")

        #expect(listed(FolderTree(root: folder.url)) == ["link/", "zoo/", "Art.app", "Note 2.md", "note 10.md"])
    }

    @Test func foldingKeepsWhatWasUnfoldedInside() throws {
        let folder = try Folder("a/b/c.md")
        let tree = FolderTree(root: folder.url)
        try toggle("a", in: tree)
        try toggle("b", in: tree)
        let unfolded = ["-a/", "  -b/", "    c.md"]
        #expect(listed(tree) == unfolded)

        try toggle("a", in: tree)
        #expect(listed(tree) == ["a/"])

        try toggle("a", in: tree)
        #expect(listed(tree) == unfolded)
    }

    /// `link` leads out of the folder and `shortcut` leads into it from outside.
    @Test(arguments: [
        ("tree/sub/../a/b.md", ["-a/", "  b.md", "link/", "sub/"]),
        ("shortcut/b.md", ["-a/", "  b.md", "link/", "sub/"]),
        ("tree/link/c.md", ["a/", "-link/", "  c.md", "sub/"]),
        ("elsewhere/c.md", ["a/", "link/", "sub/"]),
    ])
    func revealsAFileHoweverItsPathIsWritten(path: String, rows: [String]) throws {
        let folder = try Folder("tree/a/b.md", "tree/sub/", "elsewhere/c.md")
        for (link, destination) in [("tree/link", "../elsewhere"), ("shortcut", "tree/a")] {
            try FileManager.default.createSymbolicLink(
                atPath: folder.url.appending(path: link).path, withDestinationPath: destination)
        }
        let tree = FolderTree(root: folder.url.appending(component: "tree"))
        tree.reveal(folder.url.appending(path: path))

        #expect(listed(tree) == rows)
    }

    @Test func aFolderThatCannotBeListedIsToldFromAnEmptyOne() throws {
        let folder = try Folder("tree/empty/", "tree/locked/a.md")
        let root = folder.url.appending(component: "tree")
        let locked = root.appending(component: "locked").path
        #expect(chmod(locked, 0) == 0)
        defer { _ = chmod(locked, 0o755) }
        let tree = FolderTree(root: root)
        try toggle("empty", in: tree)
        try toggle("locked", in: tree)
        #expect(tree.rows.map { $0.problem != nil } == [false, true])
        #expect(tree.problem == nil)

        _ = chmod(locked, 0o755)
        try FileManager.default.removeItem(at: root)
        tree.refresh()
        #expect(tree.rows.isEmpty)
        #expect(tree.problem != nil)
    }

    @Test func whatIsUnfoldedSurvivesARefreshThatCannotListTheFolder() throws {
        let folder = try Folder("tree/a/b.md")
        let root = folder.url.appending(component: "tree")
        let tree = FolderTree(root: root)
        try toggle("a", in: tree)

        #expect(chmod(root.path, 0) == 0)
        defer { _ = chmod(root.path, 0o755) }
        tree.refresh()
        #expect(tree.rows.isEmpty)

        _ = chmod(root.path, 0o755)
        tree.refresh()
        #expect(listed(tree) == ["-a/", "  b.md"])
    }

    @Test func refreshFollowsTheDiskAndKeepsWhatIsUnfolded() throws {
        let folder = try Folder("a/old.md", "gone/x.md")
        let tree = FolderTree(root: folder.url)
        try toggle("a", in: tree)
        try toggle("gone", in: tree)

        try FileManager.default.removeItem(at: folder.url.appending(path: "gone"))
        try folder.add("a/new.md")
        tree.refresh()
        #expect(listed(tree) == ["-a/", "  new.md", "  old.md"])

        try folder.add("gone/")
        tree.refresh()
        #expect(listed(tree) == ["-a/", "  new.md", "  old.md", "gone/"])
    }
}
