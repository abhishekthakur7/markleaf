import Foundation

/// One replacement in a text.
public struct TextChange: Sendable, Equatable {
    /// What was replaced, in the text as it was before.
    public let range: NSRange
    public let newLength: Int

    public init(range: NSRange, newLength: Int) {
        self.range = range
        self.newLength = newLength
    }

    public var lengthDelta: Int { newLength - range.length }

    /// Where `location` is after the change: from the end of `range` on it shifts, and within it goes to the start.
    public func newLocation(of location: Int) -> Int {
        if location >= range.upperBound { return location + lengthDelta }
        return min(location, range.location)
    }

    /// The single change that covers this one and then `next`, where `next` applies to the text
    /// this one produced.
    public func followed(by next: TextChange) -> TextChange {
        let start = min(range.location, next.range.location)
        let endBeforeNext = max(range.location + newLength, next.range.upperBound)
        let oldEnd = range.upperBound + endBeforeNext - (range.location + newLength)
        return TextChange(
            range: NSRange(location: start, length: oldEnd - start),
            newLength: endBeforeNext + next.lengthDelta - start
        )
    }
}
