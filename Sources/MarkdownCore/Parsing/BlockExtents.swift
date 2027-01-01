/// Where a block node stands in the source. What the parser reports is not always right.
struct BlockExtents {
    private let lines: LineIndex

    init(lines: LineIndex) {
        self.lines = lines
    }

    /// Zero-based lines the block occupies.
    func lineRange(of node: SyntaxNode) -> ClosedRange<Int>? {
        guard let range = node.range else { return nil }
        let first = min(max(range.lowerBound.line, 1), lines.lineCount) - 1
        // An HTML block that its end marker closes on a later line is reported as stopping short of
        // that line, and indented code as reaching into the blank lines after it. Their literals hold
        // exactly the lines they have.
        if node.kind == .htmlBlock || (node.kind == .codeBlock && !node.isFenced) {
            return first...min(first + max(node.literalLineCount, 1), lines.lineCount) - 1
        }
        var last = min(max(range.upperBound.line, 1), lines.lineCount) - 1
        // An underlined heading that another line follows is reported as reaching into that line.
        if node.kind == .heading, last - 1 > first, isUnderline(line: last - 1) {
            last -= 1
        } else if range.upperBound.column <= 1, last > first {
            last -= 1
        }
        // A fenced block that its container ends, rather than a closing fence, is reported as
        // reaching one line past it.
        if node.kind == .codeBlock, let parent = node.parent, parent.kind != .document,
           let container = lineRange(of: parent) {
            last = min(last, container.upperBound)
        }
        // An unclosed fence that ends on blank lines is reported as stopping short of the last of them.
        if node.kind == .codeBlock, node.isFenced {
            last = max(last, min(first + node.literalLineCount, lines.lineCount - 1))
        }
        return first...max(first, last)
    }

    /// The bytes a block occupies. Inline nodes go through `InlinePositions` instead.
    func utf8Range(of block: SyntaxNode) -> Range<Int>? {
        guard let range = block.range else { return nil }
        let start = offset(range.lowerBound)
        let end = offset(range.upperBound)
        guard start <= end else { return nil }
        // The reported end of a heading with an underline is unreliable; the underline's line is not.
        guard block.kind == .heading, let lineRange = lineRange(of: block), lineRange.count > 1 else {
            return start..<end
        }
        return start..<lines.utf8Range(ofLine: lineRange.upperBound).upperBound
    }

    private func offset(_ location: SyntaxNode.Location) -> Int {
        lines.utf8Offset(line: location.line, column: location.column)
    }

    private func isUnderline(line: Int) -> Bool {
        let bounds = lines.utf8Range(ofLine: line)
        var index = lines.bytes.indexAfterQuoteMarkers(in: bounds)
        guard index < bounds.upperBound,
              lines.bytes[index] == UInt8(ascii: "=") || lines.bytes[index] == UInt8(ascii: "-")
        else { return false }
        index += lines.bytes.runLength(of: lines.bytes[index], from: index, to: bounds.upperBound)
        index = lines.bytes.runEnd(from: index, to: bounds.upperBound, while: \.isBlank)
        return index == bounds.upperBound || lines.bytes[index].isLineEnd
    }
}
