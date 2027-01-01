import Foundation
import MarkdownEditor

/// The small picture beside a name in a list of files. Both designs draw the same ones, each in its
/// own colours.
enum FileGlyph {
    case folder
    case markdown
    case plainText

    init(_ entry: FolderTree.Entry) {
        self = entry.isFolder ? .folder : Self(fileAt: entry.url)
    }

    init(fileAt url: URL) {
        self = DocumentKind(fileAt: url) == .markdown ? .markdown : .plainText
    }

    /// `isKept`: the file has a tab that stays. Its sheet is filled in, lightly, and a folder's never is.
    func symbolName(isKept: Bool = false) -> String {
        switch self {
        case .folder: "folder"
        case .markdown: isKept ? "doc.text.fill" : "doc.text"
        case .plainText: isKept ? "doc.fill" : "doc"
        }
    }
}
