/// How the text of a file is shown.
public enum DocumentKind: Sendable {
    /// Rendered, with an outline of its headings.
    case markdown
    /// As it is written: one face, one size, one colour, and no outline.
    case plainText
}
