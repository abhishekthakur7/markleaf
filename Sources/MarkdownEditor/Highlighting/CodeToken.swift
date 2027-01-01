import Foundation

/// A part of a line of code that is drawn in a colour of its own.
struct CodeToken {
    enum Kind {
        case comment, keyword, type, function, literal
    }

    /// Counted from the start of the line.
    let range: NSRange
    let kind: Kind
}
