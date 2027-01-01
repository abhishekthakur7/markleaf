import Foundation

extension NSRange {
    func moved(by delta: Int) -> NSRange {
        NSRange(location: location + delta, length: length)
    }
}

extension [Range<Int>] {
    /// Appends `range` unless it is empty, as part of the last one when it goes on from there.
    mutating func appendJoining(_ range: Range<Int>) {
        guard !range.isEmpty else { return }
        if let last, last.upperBound == range.lowerBound {
            self[count - 1] = last.lowerBound..<range.upperBound
        } else {
            append(range)
        }
    }
}
