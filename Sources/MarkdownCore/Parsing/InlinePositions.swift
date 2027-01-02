import Foundation

/// Where the inline nodes of a paragraph or heading are in the source.
///
/// The parser reads a block's text with each line's markers and indentation taken off, and
/// reports inline positions against that: a column counts from where the line's text starts,
/// shifted by where the block's first line started. It also stops counting lines at a backslash
/// line break and inside a link's destination and title, running the columns on instead, and
/// counts from the first line even when link definitions came before the text. All of this is
/// undone here by following the text through the source the way the parser went through it.
///
/// A result depends on nothing but the text of the block and the containers around it, so a block
/// reads the same wherever it is parsed.
struct InlinePositions {
    private let lines: LineIndex
    private let firstLine: Int
    private let lastLine: Int
    private let reportedFirstLine: Int
    private let firstColumn: Int
    /// What the parser kept of each of the block's lines.
    private let contents: [BlockContainers.LineContent]
    /// The source line each line the parser counted begins in.
    private var countedLines: [Int]
    /// Where the backslashes that break lines are.
    private(set) var breakingBackslashes: [Int] = []

    /// `blockLines` are the zero-based lines `block` occupies.
    init?(of block: SyntaxNode, lines: LineIndex, blockLines: ClosedRange<Int>, containers: BlockContainers) {
        guard let start = block.range?.lowerBound else { return nil }
        self.lines = lines
        firstLine = blockLines.lowerBound
        lastLine = blockLines.upperBound
        reportedFirstLine = start.line
        firstColumn = start.column
        let firstStart = min(
            lines.utf8Offset(line: firstLine + 1, column: start.column), lines.utf8Range(ofLine: firstLine).upperBound
        )
        contents = [BlockContainers.LineContent(textStart: firstStart)]
            + blockLines.dropFirst().map(containers.content(ofLine:))
        countedLines = [firstLine]
        if firstLine < lastLine {
            countedLines = [firstLine + definitionLineCount(in: block)]
            follow(block)
        }
    }

    /// Where the block's own text starts, past any link definitions it opens with.
    var textStart: Int { textStart(ofLine: countedLines[0]) }

    /// The block's own text as it is in the source, line by line. The indices are byte offsets.
    var textLines: some Sequence<ArraySlice<UInt8>> { (countedLines[0]...lastLine).lazy.map(text(ofLine:)) }

    /// The bytes `node` occupies. A code span includes its backticks.
    func range(of node: SyntaxNode) -> Range<Int>? {
        guard let reported = node.range else { return nil }
        let start = offset(of: reported.lowerBound)
        if node.kind == .code {
            return codeSpan(startingAt: start)
        }
        var end = reported.upperBound
        if node.kind == .inlineHTML, end.line > reported.lowerBound.line {
            // A tag that runs over lines is reported as ending one character early, in a column
            // that leaves out the block's own.
            end.column += firstColumn
        }
        return start <= offset(of: end) ? start..<offset(of: end) : nil
    }

    private func offset(of location: SyntaxNode.Location) -> Int {
        let counted = min(max(location.line - reportedFirstLine, 0), countedLines.count - 1)
        var remaining = max(location.column - firstColumn, 0)
        for line in countedLines[counted]...lastLine {
            let content = contents[line - firstLine]
            let length = content.addedSpaces + text(ofLine: line).count + (endsWithLineEnd(line) ? 1 : 0)
            if remaining < length {
                return content.textStart + max(remaining - content.addedSpaces, 0)
            }
            remaining -= length
        }
        return lines.utf8Range(ofLine: lastLine).upperBound
    }

    /// The parser's end for a code span that runs over lines is unreliable, so the closing
    /// backticks are found the way the parser finds them.
    private func codeSpan(startingAt start: Int) -> Range<Int>? {
        let end = lines.utf8Range(ofLine: lastLine).upperBound
        let delimiterLength = lines.bytes.runLength(of: UInt8(ascii: "`"), from: start, to: end)
        guard delimiterLength > 0 else { return nil }
        var index = start + delimiterLength
        while index < end {
            let run = lines.bytes.runLength(of: UInt8(ascii: "`"), from: index, to: end)
            if run == delimiterLength {
                return start..<(index + run)
            }
            index += max(run, 1)
        }
        return nil
    }

    // MARK: Following the text

    /// Walks the inline nodes in order, noting the source line each line the parser counted is.
    private mutating func follow(_ block: SyntaxNode) {
        var reached = textStart(ofLine: countedLines[0])
        for (node, isEntering) in block.events {
            if node.kind == .softBreak || node.kind == .lineBreak {
                if isEntering {
                    enterLine(after: node, reached: &reached)
                }
                continue
            }
            guard let reported = node.range else { continue }
            let linesCounted = reported.upperBound.line - reported.lowerBound.line
            if !node.hasChildren, linesCounted > 0 {
                guard isEntering else { continue }
                let line = lines.line(containingUTF8: offset(of: reported.lowerBound))
                for step in 1...linesCounted {
                    countedLines.append(min(line + step, lastLine))
                }
                reached = max(reached, textStart(ofLine: min(line + linesCounted, lastLine)))
            } else if !isEntering {
                reached = max(reached, offset(of: reported.upperBound))
            }
        }
    }

    private mutating func enterLine(after lineBreak: SyntaxNode, reached: inout Int) {
        let line = min(max(lines.line(containingUTF8: reached), firstLine), lastLine)
        guard line < lastLine else { return }
        let text = text(ofLine: line)
        if lineBreak.kind == .lineBreak, text.last == UInt8(ascii: "\\") {
            breakingBackslashes.append(text.endIndex - 1)
        } else {
            countedLines.append(line + 1)
        }
        reached = textStart(ofLine: line + 1)
    }

    /// How many of the block's lines hold link definitions rather than its text.
    private func definitionLineCount(in block: SyntaxNode) -> Int {
        // cmark never completes a paragraph split off a table, so what looks like a definition there
        // stays text.
        guard !block.isSplitFromTable,
              let first = text(ofLine: firstLine).first, first == UInt8(ascii: "[") || first == UInt8(ascii: "^")
        else { return 0 }
        // A heading over several lines ends with its underline.
        let textLines = firstLine...(block.kind == .heading ? lastLine - 1 : lastLine)
        let count = LeadingLinkDefinitions.lineCount(
            in: Array(textLines.map(text(ofLine:)).joined(separator: [UInt8(ascii: "\n")]))
        )
        return min(count, lastLine - firstLine)
    }

    // MARK: Lines

    private func textStart(ofLine line: Int) -> Int {
        contents[line - firstLine].textStart
    }

    /// The line's text as it is in the source, without the line ending.
    private func text(ofLine line: Int) -> ArraySlice<UInt8> {
        let start = textStart(ofLine: line)
        var end = lines.utf8Range(ofLine: line).upperBound
        while end > start, lines.bytes[end - 1].isLineEnd {
            end -= 1
        }
        return lines.bytes[start..<end]
    }

    /// The parser keeps every line ending as a single character.
    private func endsWithLineEnd(_ line: Int) -> Bool {
        lines.utf8Range(ofLine: line).last.map { lines.bytes[$0].isLineEnd } ?? false
    }
}
