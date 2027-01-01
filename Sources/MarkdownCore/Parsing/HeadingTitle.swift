/// Finds where the title of a heading stands. The title is what that holds apart from the ranges
/// the heading hides.
struct HeadingTitle {
    private let lines: LineIndex

    init(lines: LineIndex) {
        self.lines = lines
    }

    /// From where the title starts to the end of the heading's lines; empty when there is none.
    /// `textStart` is where the heading's `#` marker or its own text is, and `hidden` is what the
    /// heading hides, in any order.
    func utf8Range(from textStart: Int, on lineRange: ClosedRange<Int>, hidden: [Range<Int>]) -> Range<Int> {
        let end = lines.utf8Range(ofLine: lineRange.upperBound).upperBound
        let level = lines.bytes.runLength(of: UInt8(ascii: "#"), from: textStart, to: end)
        guard 1...6 ~= level, isBlankOrEnd(textStart + level, before: end) else { return textStart..<end }
        // The marker is hidden along with the space after it, unless the heading is empty.
        guard hidden.contains(where: { !$0.isEmpty && $0.lowerBound == textStart }) else { return textStart..<textStart }
        return (textStart + level)..<end
    }

    private func isBlankOrEnd(_ index: Int, before end: Int) -> Bool {
        index >= end || lines.bytes[index].isBlank || lines.bytes[index].isLineEnd
    }
}
