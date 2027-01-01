import Foundation

/// Finds where the title of a heading stands. The title is what that holds apart from the ranges
/// the heading hides.
struct HeadingTitle {
    private let lines: LineIndex

    init(lines: LineIndex) {
        self.lines = lines
    }

    /// From where the title starts to the end of the heading's lines; empty when there is none.
    /// `hidden` is what the heading hides, in any order.
    func utf8Range(on lineRange: ClosedRange<Int>, hidden: [Range<Int>]) -> Range<Int> {
        let block = lines.utf8Range(ofLine: lineRange.lowerBound).lowerBound
            ..< lines.utf8Range(ofLine: lineRange.upperBound).upperBound
        var start = index(afterContainerMarkersFrom: block.lowerBound, to: block.upperBound)
        // An underlined heading takes in link definitions that come right before it.
        if start < block.upperBound, lines.bytes[start] == UInt8(ascii: "[") {
            start = index(afterContainerMarkersFrom: endOfLinkDefinitions(in: block), to: block.upperBound)
        }
        let level = lines.bytes.runLength(of: UInt8(ascii: "#"), from: start, to: block.upperBound)
        guard 1...6 ~= level, isBlankOrEnd(start + level, before: block.upperBound) else {
            return start..<block.upperBound
        }
        // The marker is hidden along with the space after it, unless the heading is empty.
        guard hidden.contains(where: { !$0.isEmpty && $0.lowerBound == start }) else { return start..<start }
        return (start + level)..<block.upperBound
    }

    /// Where the title's first line starts: after the most lines that read as nothing on their own,
    /// leaving at least one for the title and one for its underline. Lines are `NSString`'s here,
    /// which also end at U+2028 and the like.
    private func endOfLinkDefinitions(in block: Range<Int>) -> Int {
        let text = String(decoding: lines.bytes[block], as: UTF8.self) as NSString
        var lineStarts: [Int] = []
        var position = 0
        while position < text.length {
            lineStarts.append(position)
            position = text.lineRange(for: NSRange(location: position, length: 0)).upperBound
        }
        for lineStart in lineStarts.dropFirst().dropLast().reversed() {
            let before = text.substring(to: lineStart)
            if MarkdownParser.parse(before).blocks.isEmpty {
                return block.lowerBound + before.utf8.count
            }
        }
        return block.lowerBound
    }

    /// Skips the quote and list markers, and the blanks around them, that a line starts with.
    private func index(afterContainerMarkersFrom start: Int, to end: Int) -> Int {
        var position = start
        while true {
            let marker = lines.bytes.runEnd(from: position, to: end, while: \.isBlank)
            guard marker < end else { return marker }
            var after = marker + 1
            switch lines.bytes[marker] {
            case UInt8(ascii: ">"):
                position = after
                continue
            case UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "+"):
                break
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                after = lines.bytes.runEnd(from: after, to: end, while: \.isDigit)
                guard after < end, lines.bytes[after] == UInt8(ascii: ".") || lines.bytes[after] == UInt8(ascii: ")")
                else { return marker }
                after += 1
            default:
                return marker
            }
            guard isBlankOrEnd(after, before: end) else { return marker }
            position = after
        }
    }

    private func isBlankOrEnd(_ index: Int, before end: Int) -> Bool {
        index >= end || lines.bytes[index].isBlank || lines.bytes[index].isLineEnd
    }
}
