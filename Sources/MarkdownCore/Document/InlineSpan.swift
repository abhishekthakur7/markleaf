import Foundation

public struct InlineSpan: Sendable, Equatable {
    public enum Style: Sendable, Equatable {
        case emphasis
        case strong
        case code
        case strikethrough
        case link(destination: String)
    }

    public internal(set) var range: NSRange
    public let style: Style

    public init(range: NSRange, style: Style) {
        self.range = range
        self.style = style
    }
}
