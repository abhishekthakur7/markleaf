import Foundation

extension NSString {
    /// The lines in `range`, which has to begin and end where lines do. Text that ends in a line end
    /// has one more, empty line after it.
    func lines(in range: NSRange) -> [NSRange] {
        var lines: [NSRange] = []
        var start = range.location
        var previous: unichar = 0
        withUnsafeTemporaryAllocation(of: unichar.self, capacity: 4096) { buffer in
            var position = range.location
            while position < range.upperBound {
                let count = min(buffer.count, range.upperBound - position)
                getCharacters(buffer.baseAddress!, range: NSRange(location: position, length: count))
                for (index, character) in buffer[..<count].enumerated() {
                    let isEndOfPair = previous == 0x0D && character == 0x0A
                    if isEndOfPair {
                        lines[lines.count - 1].length += 1
                        start += 1
                    } else if character.isLineEnd {
                        let end = position + index + 1
                        lines.append(NSRange(location: start, length: end - start))
                        start = end
                    }
                    previous = character
                }
                position += count
            }
        }
        if start < range.upperBound || start == length {
            lines.append(NSRange(location: start, length: range.upperBound - start))
        }
        return lines
    }
}

extension unichar {
    /// Where the text system ends a line, which `NSString.lines(in:)` goes by. U+2028 does not.
    var isLineEnd: Bool { self == 0x0A || self == 0x0D || self == 0x2029 }
}
