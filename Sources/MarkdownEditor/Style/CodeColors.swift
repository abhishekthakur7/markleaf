import AppKit

struct CodeColors {
    let comment: Shade
    let keyword: Shade
    let type: Shade
    let function: Shade
    let literal: Shade

    subscript(kind: CodeToken.Kind) -> NSColor {
        switch kind {
        case .comment: comment.color
        case .keyword: keyword.color
        case .type: type.color
        case .function: function.color
        case .literal: literal.color
        }
    }
}
