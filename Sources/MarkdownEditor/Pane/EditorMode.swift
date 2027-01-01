enum EditorMode {
    /// Rendered and not editable.
    case read
    /// Rendered and editable; syntax shows only in the block being edited.
    case live
    /// Plain markdown source.
    case source
}
