import Foundation
import MarkdownEditor

extension DocumentKind {
    private static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd"]

    /// A file's name alone says what it is.
    init(fileAt url: URL) {
        self = Self.markdownExtensions.contains(url.pathExtension.lowercased()) ? .markdown : .plainText
    }
}
