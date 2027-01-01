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
    private let utf16Length: Int
    private let utf8Starts: [Int]
    private let utf16Starts: [Int]
    private let isASCII: [Bool]

    init(_ text: String) {
        var bytes = Array(text.utf8)
        var utf8Starts = [0]
        var utf16Starts = [0]
        var isASCII: [Bool] = []
        var utf16 = 0
        var lineIsASCII = true
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte < 0x80 {
                utf16 += 1
                if byte == 0 {
                    bytes[index] = Self.nulStandIn
                }
            } else {
                lineIsASCII = false
                if byte & 0xC0 != 0x80 {
                    utf16 += byte >= 0xF0 ? 2 : 1
                }
            }
            index += 1
            if byte.endsLine(before: index < bytes.count ? bytes[index] : nil) {
                utf8Starts.append(index)
                utf16Starts.append(utf16)
                isASCII.append(lineIsASCII)
                lineIsASCII = true
            }
        }
        isASCII.append(lineIsASCII)
        self.bytes = bytes
        markLength = bytes.starts(with: "\u{FEFF}".utf8) ? 3 : 0
        self.utf16Length = utf16
        self.utf8Starts = utf8Starts
        self.utf16Starts = utf16Starts
        self.isASCII = isASCII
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
        let start = utf16Starts[lines.lowerBound]
        let end = lines.upperBound + 1 < lineCount ? utf16Starts[lines.upperBound + 1] : utf16Length
        return NSRange(location: start, length: end - start)
    }

    func line(containingUTF8 offset: Int) -> Int {
        utf8Starts.partitioningIndex { $0 > offset } - 1
    }

    /// Looks among `lines` first, which saves searching all of a long text.
    private func line(containingUTF8 offset: Int, likelyIn lines: ClosedRange<Int>) -> Int {
        guard offset >= utf8Starts[lines.lowerBound], offset < utf8Range(ofLine: lines.upperBound).upperBound else {
            return line(containingUTF8: offset)
        }
        return utf8Starts[lines].partitioningIndex { $0 > offset } - 1
    }

    /// `lines` is where `offset` is expected to be.
    private func utf16Offset(utf8 offset: Int, likelyIn lines: ClosedRange<Int>) -> Int {
        let line = line(containingUTF8: offset, likelyIn: lines)
        let start = utf8Starts[line]
        if isASCII[line] {
            return utf16Starts[line] + offset - start
        }
        var units = utf16Starts[line]
        for index in start..<offset {
            let byte = bytes[index]
            if byte & 0xC0 != 0x80 {
                units += byte >= 0xF0 ? 2 : 1
            }
        }
        return units
    }

    func utf16Range(utf8 range: Range<Int>, likelyIn lines: ClosedRange<Int>) -> NSRange {
        let start = utf16Offset(utf8: range.lowerBound, likelyIn: lines)
        return NSRange(location: start, length: utf16Offset(utf8: range.upperBound, likelyIn: lines) - start)
    }
}
