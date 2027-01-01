import Foundation

public struct InlineSpan: Sendable, Equatable {
    public enum Style: Sendable, Equatable {
        case emphasis
        case strong
        case code
        case strikethrough
        case link(destination: String)
        /// A character reference such as `&amp;`, with what it stands for, which a rendered view
        /// shows in its place. No longer than the reference in UTF-16.
        case character(String)
    }

    public internal(set) var range: NSRange
    public let style: Style

    public init(range: NSRange, style: Style) {
        self.range = range
        self.style = style
    }
}
