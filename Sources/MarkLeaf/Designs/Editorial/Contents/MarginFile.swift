import Foundation

/// A row of the folder's tree as the margin shows it.
struct MarginFile: Equatable {
    let row: FolderTree.Row
    let marks: FileMarks

    var entry: FolderTree.Entry { row.entry }

    @MainActor
    static func rows(of folder: FolderTree, in workspace: Workspace) -> [MarginFile] {
        folder.rows.map { MarginFile(row: $0, marks: workspace.marks(of: $0.entry)) }
    }
}
