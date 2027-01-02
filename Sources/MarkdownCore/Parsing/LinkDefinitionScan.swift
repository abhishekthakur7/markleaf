import Foundation

/// Finds where a text defines link references.
///
/// The parser consumes definitions without reporting them, so they are found as what it leaves
/// behind: lines that look like a definition and that no block accounts for.
struct LinkDefinitionScan {
    private let lines: LineIndex
    /// Lines that blocks account for. Within `doubtful`, a line that looks like a link definition
    /// might be one after all.
    private var coveredLines: [(lines: ClosedRange<Int>, doubtful: ClosedRange<Int>?)] = []
    private var hasUntrackableDefinition = false

    init(lines: LineIndex) {
        self.lines = lines
    }

    /// Takes note of a leaf block. Blocks have to come in document order.
    mutating func account(for block: SyntaxNode, on blockLines: ClosedRange<Int>) {
        let doubtful: ClosedRange<Int>?
        switch block.kind {
        case .paragraph:
            if beginsWithDefinitions(block, firstLine: blockLines.lowerBound) {
                hasUntrackableDefinition = true
            }
            doubtful = nil
        case .codeBlock, .htmlBlock:
            // Literal text cannot define anything, but where such a block ends is the part of its
            // reported extent most likely to be off.
            doubtful = blockLines.upperBound...blockLines.upperBound
        default:
            doubtful = blockLines
        }
        coveredLines.append((blockLines, doubtful))
    }

    /// Takes note of a line whose list items have no block beginning on it.
    mutating func account(forItemsAloneOnLine line: Int) {
        coveredLines.append((line...line, line...line))
    }

    /// `nil` when the definitions cannot be told reliably.
    func definitions() -> [NSRange]? {
        guard !hasUntrackableDefinition else { return nil }
        var definitions: [NSRange] = []
        var firstLine: Int?
        var covered = 0
        func endDefinition(before line: Int) {
            if let first = firstLine {
                definitions.append(lines.utf16Range(ofLines: first...(line - 1)))
                firstLine = nil
            }
        }
        for line in 0..<lines.lineCount {
            while covered < coveredLines.count, coveredLines[covered].lines.upperBound < line {
                covered += 1
            }
            if covered < coveredLines.count, coveredLines[covered].lines.contains(line) {
                endDefinition(before: line)
                if coveredLines[covered].doubtful?.contains(line) == true, shape(ofLine: line).looksLikeDefinition {
                    return nil
                }
                continue
            }
            switch shape(ofLine: line) {
            case .blank:
                endDefinition(before: line)
            case .definition:
                firstLine = firstLine ?? line
            case .markers:
                break
            case .nestedDefinition, .other:
                if firstLine == nil { return nil }
            }
        }
        endDefinition(before: lines.lineCount)
        return definitions
    }

    private enum LineShape {
        case blank
        /// Nothing but list and quote markers, as an empty item or quote has.
        case markers
        case definition
        /// Looks like a definition, but sits inside a list or quote or is indented like code.
        case nestedDefinition
        case other

        var looksLikeDefinition: Bool { self == .definition || self == .nestedDefinition }
    }

    private func shape(ofLine line: Int) -> LineShape {
        let bounds = lines.utf8Range(ofLine: line)
        var index = bounds.lowerBound
        var indent = 0
        var isBlankSoFar = true
        while index < bounds.upperBound {
            let byte = lines.bytes[index]
            if byte == UInt8(ascii: " ") {
                indent += 1
            } else if byte == UInt8(ascii: "\t") {
                indent += 4
            } else if byte == UInt8(ascii: ">") || byte.mayBeInListMarker {
                isBlankSoFar = false
            } else {
                break
            }
            index += 1
        }
        if !isBlankSoFar, let checkbox = lines.bytes.checkbox(at: index, before: bounds.upperBound) {
            index = lines.bytes.runEnd(from: checkbox.upperBound, to: bounds.upperBound, while: \.isBlank)
        }
        guard index < bounds.upperBound, !lines.bytes[index].isLineEnd else {
            return isBlankSoFar ? .blank : .markers
        }
        guard lines.bytes[index] == UInt8(ascii: "["), labelMayDefine(from: index + 1, in: bounds) else {
            return .other
        }
        return isBlankSoFar && indent <= 3 ? .definition : .nestedDefinition
    }

    /// Whether the label opened before `start` closes with `]:`, or runs on past the line, where it
    /// still could.
    private func labelMayDefine(from start: Int, in bounds: Range<Int>) -> Bool {
        var index = start
        while index < bounds.upperBound {
            switch lines.bytes[index] {
            case UInt8(ascii: "\\"):
                index += 1
            case UInt8(ascii: "["):
                return false
            case UInt8(ascii: "]"):
                return index + 1 < bounds.upperBound && lines.bytes[index + 1] == UInt8(ascii: ":")
            default:
                break
            }
            index += 1
        }
        return true
    }

    /// A paragraph that starts with link definitions keeps their lines but reports its text as if
    /// they were not there, which shows as text that ends before the paragraph does or that has no
    /// position at all. Other things misplace text too, so the paragraph also has to open with `[`,
    /// or the `^[` of a definition of attributes.
    private func beginsWithDefinitions(_ paragraph: SyntaxNode, firstLine: Int) -> Bool {
        guard let range = paragraph.range,
              let opening = firstByteAfterMarkers(inLine: firstLine),
              opening == UInt8(ascii: "[") || opening == UInt8(ascii: "^")
        else { return false }
        var lastLine: Int?
        for child in paragraph.children where child.kind != .softBreak && child.kind != .lineBreak {
            guard let childRange = child.range else { return true }
            lastLine = childRange.upperBound.line
        }
        return lastLine.map { $0 < range.upperBound.line } ?? false
    }

    private func firstByteAfterMarkers(inLine line: Int) -> UInt8? {
        lines.bytes[lines.utf8Range(ofLine: line)].first { byte in
            !(byte.isBlank || byte == UInt8(ascii: ">") || byte.mayBeInListMarker)
        }
    }
}
