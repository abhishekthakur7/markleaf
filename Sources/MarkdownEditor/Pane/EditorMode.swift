enum EditorMode: Equatable {
    /// Rendered and not editable.
    case read
    /// Rendered and editable; syntax shows only in the block being edited.
    case live
    /// Plain markdown source.
    case source
    /// A text that is not markdown, as it is written.
    case plain(isEditable: Bool)

    var isRendered: Bool { self == .read || self == .live }

    var isEditable: Bool { self != .read && self != .plain(isEditable: false) }

    var kind: DocumentKind {
        if case .plain = self { .plainText } else { .markdown }
    }
}
