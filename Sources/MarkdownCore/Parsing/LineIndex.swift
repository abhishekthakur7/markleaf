import Foundation

/// Maps the parser's positions (line plus UTF-8 column) onto UTF-16 offsets.
struct LineIndex {
    /// cmark reads a NUL as the three bytes of U+FFFD, which moves every column after it. DEL means
    /// the same to it in one: no space, no punctuation, fine in a link.
    private static let nulStandIn: UInt8 = 0x7F

    /// The text in UTF-8, as the parser is to read it.
    let bytes: [UInt8]
    /// How long a byte order mark that opens the text is. The parser skips it, though the columns it
    /// reports still count it.
    private let markLength: Int
    private let utf8Starts: [Int]
    /// How many UTF-16 units come before every `stride`th byte, so that converting an offset costs the
    /// same however far into its line it is.
    private let utf16Checkpoints: [Int]
    private static let stride = 64

    init(_ text: String) {
        var bytes = Array(text.utf8)
        var utf8Starts = [0]
        var checkpoints: [Int] = []
        checkpoints.reserveCapacity(bytes.count / Self.stride + 1)
        var utf16 = 0
        var index = 0
        while index < bytes.count {
            if index % Self.stride == 0 {
                checkpoints.append(utf16)
            }
            let byte = bytes[index]
            utf16 += Self.utf16Units(startingWith: byte)
            if byte == 0 {
                bytes[index] = Self.nulStandIn
            }
            index += 1
            if byte.endsLine(before: index < bytes.count ? bytes[index] : nil) {
                utf8Starts.append(index)
            }
        }
        if index % Self.stride == 0 {
            checkpoints.append(utf16)
        }
        self.bytes = bytes
        markLength = bytes.starts(with: "\u{FEFF}".utf8) ? 3 : 0
        self.utf8Starts = utf8Starts
        utf16Checkpoints = checkpoints
    }

    /// What the parser made of some of `bytes`, with U+FFFD again where a NUL was.
    static func string(fromParser bytes: UnsafeBufferPointer<UInt8>) -> String {
        let string = String(decoding: bytes, as: UTF8.self)
        guard bytes.contains(nulStandIn) else { return string }
        return string.replacing(String(UnicodeScalar(nulStandIn)), with: "\u{FFFD}")
    }

    var lineCount: Int { utf8Starts.count }

    /// `line` and `column` are one-based, as the parser reports them.
    func utf8Offset(line: Int, column: Int) -> Int {
        let lineIndex = min(max(line, 1), lineCount) - 1
        return min(utf8Starts[lineIndex] + max(column - 1, 0), bytes.count)
    }

    /// What of a line the parser reads: all but a byte order mark that opens the text.
    func utf8Range(ofLine line: Int) -> Range<Int> {
        let start = line == 0 ? markLength : utf8Starts[line]
        return start..<(line + 1 < lineCount ? utf8Starts[line + 1] : bytes.count)
    }

    func utf16Range(ofLines lines: ClosedRange<Int>) -> NSRange {
        let end = lines.upperBound + 1 < lineCount ? utf8Starts[lines.upperBound + 1] : bytes.count
        return utf16Range(utf8: utf8Starts[lines.lowerBound]..<end)
    }

    func line(containingUTF8 offset: Int) -> Int {
        utf8Starts.partitioningIndex { $0 > offset } - 1
    }

    func utf16Range(utf8 range: Range<Int>) -> NSRange {
        let start = utf16Offset(utf8: range.lowerBound)
        return NSRange(location: start, length: utf16Offset(utf8: range.upperBound) - start)
    }

    private func utf16Offset(utf8 offset: Int) -> Int {
        let checkpoint = offset / Self.stride
        return bytes[(checkpoint * Self.stride)..<offset].reduce(utf16Checkpoints[checkpoint]) {
            $0 + Self.utf16Units(startingWith: $1)
        }
    }

    /// Nothing for a byte that does not start a character. A NUL's stand-in counts like the NUL.
    private static func utf16Units(startingWith byte: UInt8) -> Int {
        if byte & 0xC0 == 0x80 { return 0 }
        return byte >= 0xF0 ? 2 : 1
    }
}
