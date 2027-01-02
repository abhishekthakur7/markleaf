import Foundation

/// What one folder held when it was last read: what is not hidden, folders first, in the Finder's order.
struct FolderListing {
    private struct Item: Hashable {
        let name: String
        let isFolder: Bool
    }

    let entries: [FolderTree.Entry]
    /// Why the folder could not be listed, in the system's words. There are no entries then.
    let problem: String?
    private let items: Set<Item>

    private static let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]

    /// A link is what it leads to, and a file package is no folder.
    static func isFolder(_ url: URL) -> Bool {
        var values = try? url.resourceValues(forKeys: keys)
        if values?.isSymbolicLink == true {
            values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: keys)
        }
        return values?.isDirectory == true && values?.isPackage != true
    }

    /// `previous` is handed back if the folder still holds the same, which spares putting it in order.
    init(reading folder: URL, after previous: FolderListing? = nil) {
        // A link to a folder cannot be listed itself.
        let listed = Result {
            try FileManager.default.contentsOfDirectory(
                at: folder.resolvingSymlinksInPath(),
                includingPropertiesForKeys: Array(Self.keys),
                options: .skipsHiddenFiles
            )
        }
        let found: [URL]
        switch listed {
        case .success(let urls):
            (found, problem) = (urls, nil)
        case .failure(let error):
            (found, problem) = ([], error.localizedDescription)
        }
        let items = Set(found.map { Item(name: $0.lastPathComponent, isFolder: Self.isFolder($0)) })
        self.items = items

        if let previous, previous.items == items {
            entries = previous.entries
            return
        }
        entries = items
            .sorted { first, second in
                first.isFolder == second.isFolder
                    ? first.name.localizedStandardCompare(second.name) == .orderedAscending
                    : first.isFolder
            }
            .map { item in
                FolderTree.Entry(
                    url: folder.appending(component: item.name, directoryHint: item.isFolder ? .isDirectory : .notDirectory),
                    isFolder: item.isFolder
                )
            }
    }
}
