import Foundation

/// What opens a list item in the source.
public struct ListMarker: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case bullet
        /// The number the item shows, counted from the list's first whatever the source says.
        case number(Int)
    }

    /// The marker and its checkbox, if any, with the blanks after them.
    public internal(set) var range: NSRange
    public let kind: Kind
    /// The level of the item, 1 for one that is not nested.
    public let level: Int
    /// Makes the item a task.
    public internal(set) var checkbox: Checkbox?

    public init(range: NSRange, kind: Kind, level: Int, checkbox: Checkbox? = nil) {
        self.range = range
        self.kind = kind
        self.level = level
        self.checkbox = checkbox
    }
}
