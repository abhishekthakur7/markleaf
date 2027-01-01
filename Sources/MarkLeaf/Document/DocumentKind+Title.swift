import MarkdownEditor

extension DocumentKind {
    var title: String {
        switch self {
        case .markdown: "Markdown"
        case .plainText: "Plain Text"
        }
    }
}
