import Foundation

/// What both designs' lists of files ask of the tree's rows.
extension RandomAccessCollection<FolderTree.Row> where Index == Int {
    /// Where the front file's row is among `candidates`: the row of that very path, if there is one,
    /// before one that only leads to the same file.
    func indexOfFront(_ front: URL, among candidates: some Sequence<Int>, isFront: (Int) -> Bool) -> Int? {
        let files = candidates.filter { !self[$0].entry.isFolder }
        return files.first { self[$0].entry.url.path == front.path } ?? files.first(where: isFront)
    }

    /// Where the first row inside the folder at `index` is, or nil if it shows none.
    func indexOfFirstInside(_ index: Int) -> Int? {
        let next = index + 1
        return next < endIndex && self[next].depth > self[index].depth ? next : nil
    }
}
