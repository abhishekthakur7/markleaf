public enum BlockKind: Sendable, Equatable {
    case paragraph
    case heading(level: Int)
    case codeBlock(CodeContent)
    case table(TableContent)
    case media(MediaReference)
    case thematicBreak
    case html
}
