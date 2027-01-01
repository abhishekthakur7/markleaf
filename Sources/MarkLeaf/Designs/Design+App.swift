import MarkdownEditor

/// What the app around a document needs to know about each design. Its window is laid out in
/// `DocumentWindowView`.
extension DocumentStyle.Design {
    var name: String {
        switch self {
        case .native: "Native"
        case .editorial: "Editorial"
        }
    }

    var hasSidebar: Bool {
        switch self {
        case .native: true
        case .editorial: false
        }
    }
}
