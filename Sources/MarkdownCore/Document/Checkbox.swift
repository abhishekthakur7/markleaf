import Foundation

public struct Checkbox: Sendable, Equatable {
    /// How far into the `[ ]` or `[x]` the tick goes, in UTF-8 as in UTF-16.
    static let tickOffset = 1

    /// The `[ ]` or `[x]`.
    public var range: NSRange
    public let isChecked: Bool
    public var tickLocation: Int { range.location + Self.tickOffset }

    public init(range: NSRange, isChecked: Bool) {
        self.range = range
        self.isChecked = isChecked
    }
}
