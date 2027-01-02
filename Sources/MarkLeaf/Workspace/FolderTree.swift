import Foundation
import Observation

extension RandomAccessCollection<FolderTree.Row> where Index == Int {
    /// Where the row of the folder around the one at `index` is, or nil for a row directly in the open
    /// folder.
    func indexOfFolder(around index: Int) -> Int? {
        self[..<index].lastIndex { $0.depth < self[index].depth }
    }
}

/// The folder a window has open: what is in it, and which of its folders are unfolded.
///
/// Only for finding files. Nothing here creates, renames, moves or deletes.
@MainActor
@Observable
final class FolderTree {
    struct Entry: Identifiable, Hashable {
        let url: URL
        let isFolder: Bool
        var id: URL { url }
        var name: String { url.lastPathComponent }
    }

    /// An entry as the list shows it. `depth` is 0 for what lies directly in the folder.
    struct Row: Identifiable, Hashable {
        let entry: Entry
        let depth: Int
        /// Always false for a file.
        let isExpanded: Bool
        /// Why an unfolded folder could not be listed. Nil for one that could, empty or not.
        var problem: String? = nil
        var id: URL { entry.url }
    }

    let root: URL
    var name: String { root.lastPathComponent }

    /// What has been read, since the last refresh or by it.
    @ObservationIgnored private var listings: [URL: FolderListing] = [:]
    @ObservationIgnored private var expanded: Set<URL> = []

    init(root: URL) {
        self.root = root
        showRows()
    }

    /// What the list shows from top to bottom: the folder's entries, each unfolded folder followed by
    /// its own. Folders come before files, and each group is in the Finder's order of names.
    private(set) var rows: [Row] = []

    /// Why the open folder itself could not be listed, or nil if it could.
    private(set) var problem: String?

    func toggle(_ folder: Entry) {
        guard folder.isFolder else { return }
        if expanded.remove(folder.url) == nil {
            expanded.insert(folder.url)
        }
        showRows()
    }

    /// Unfolds the folders above `file` so that it has a row. Does nothing for a file outside the folder.
    func reveal(_ file: URL) {
        guard let names = names(leadingTo: file), let last = names.last else { return }
        var folder = root
        var above: [URL] = []
        for name in names.dropLast() {
            guard let next = entry(named: name, in: folder), next.isFolder else { return }
            folder = next.url
            above.append(folder)
        }
        guard entry(named: last, in: folder) != nil else { return }
        expanded.formUnion(above)
        showRows()
    }

    /// Reads again from disk what the list shows, keeping what is unfolded. What is folded away is
    /// read again when it is next needed.
    func refresh() {
        var read: [URL: FolderListing] = [:]
        func reread(_ folder: URL) {
            let listing = FolderListing(reading: folder, after: listings[folder])
            read[folder] = listing
            // What is gone is not to come back unfolded. A folder that cannot be listed does not say
            // what is gone.
            if listing.problem == nil {
                let present = Set(listing.entries.map(\.url))
                expanded = expanded.filter { $0.deletingLastPathComponent().path != folder.path || present.contains($0) }
            }
            for entry in listing.entries where expanded.contains(entry.url) {
                reread(entry.url)
            }
        }
        reread(root)
        listings = read
        showRows()
    }

    private func listing(of folder: URL) -> FolderListing {
        if let listing = listings[folder] { return listing }
        let listing = FolderListing(reading: folder)
        listings[folder] = listing
        return listing
    }

    private func entry(named name: String, in folder: URL) -> Entry? {
        listing(of: folder).entries.first { $0.name == name }
    }

    /// The names on the way from the folder down to `file`, or nil for a file outside it.
    private func names(leadingTo file: URL) -> [String]? {
        guard let top = resolvedComponents(of: root) else { return nil }

        // The path as written comes first: where it goes through a link in the folder, the row meant
        // is the one behind that link, even if the link leads out of the folder or elsewhere in it.
        var above = file
        var names: [String] = []
        while above.pathComponents.count > 1, ![".", ".."].contains(above.lastPathComponent) {
            names.insert(above.lastPathComponent, at: 0)
            above.deleteLastPathComponent()
            if resolvedComponents(of: above) == top { return names }
        }

        guard let whole = resolvedComponents(of: file), whole.starts(with: top) else { return nil }
        return Array(whole.dropFirst(top.count))
    }

    /// Where the path really leads: links followed, `..` applied, and each name in its case on disk.
    private func resolvedComponents(of url: URL) -> [String]? {
        url.withUnsafeFileSystemRepresentation { path in
            guard let path, let real = realpath(path, nil) else { return nil }
            defer { free(real) }
            return (String(cString: real) as NSString).pathComponents
        }
    }

    private func showRows() {
        var shown: [Row] = []
        func show(_ folder: URL, depth: Int) {
            for entry in listing(of: folder).entries {
                let isExpanded = expanded.contains(entry.url)
                let problem = isExpanded ? listing(of: entry.url).problem : nil
                shown.append(Row(entry: entry, depth: depth, isExpanded: isExpanded, problem: problem))
                if isExpanded {
                    show(entry.url, depth: depth + 1)
                }
            }
        }
        show(root, depth: 0)
        if shown != rows {
            rows = shown
        }
        let rootProblem = listing(of: root).problem
        if rootProblem != problem {
            problem = rootProblem
        }
    }
}
