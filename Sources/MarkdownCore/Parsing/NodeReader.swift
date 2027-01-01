import Foundation

/// A leaf block under construction, still in the parser's UTF-8 offsets.
struct Leaf {
    var kind: BlockKind
    var hidden: [Range<Int>] = []
    var spans: [(range: Range<Int>, style: InlineSpan.Style)] = []
    var isEmphasised = false
    var title: Range<Int>?
}

/// Reads what a leaf block holds off its node and the source.
struct NodeReader {
    private let lines: LineIndex
    private let extents: BlockExtents

    init(lines: LineIndex) {
        self.lines = lines
        extents = BlockExtents(lines: lines)
    }

    // MARK: Leaves

    func headingLeaf(_ heading: SyntaxNode, on lineRange: ClosedRange<Int>, in containers: BlockContainers) -> Leaf {
        var leaf = Leaf(kind: .heading(level: heading.headingLevel))
        if let positions = inlinePositions(in: heading, in: containers) {
            if let outer = extents.utf8Range(of: heading), let inner = contentRange(of: heading, positions),
               outer.contains(inner) {
                // Lines before the title's own hold link definitions, which stay visible.
                if lines.line(containingUTF8: outer.lowerBound) == lines.line(containingUTF8: inner.lowerBound) {
                    leaf.hidden.append(outer.lowerBound..<inner.lowerBound)
                }
                leaf.hidden.append(inner.upperBound..<max(outer.upperBound, closingSequenceEnd(after: inner.upperBound)))
            }
            readInlines(of: heading, positions, into: &leaf)
            leaf.title = HeadingTitle(lines: lines).utf8Range(from: positions.textStart, on: lineRange, hidden: leaf.hidden)
        }
        return leaf
    }

    func paragraphLeaf(_ paragraph: SyntaxNode, in containers: BlockContainers) -> Leaf {
        if let image = paragraph.onlyChild, image.kind == .image, case let source = image.destination, !source.isEmpty {
            let kind: MediaReference.Kind = Self.videoExtensions.contains(pathExtension(of: source)) ? .video : .image
            return Leaf(kind: .media(MediaReference(kind: kind, source: source, alternativeText: alternativeText(of: image))))
        }
        var leaf = Leaf(kind: .paragraph)
        leaf.isEmphasised = paragraph.onlyChild?.kind == .emphasis
        if let positions = inlinePositions(in: paragraph, in: containers) {
            readInlines(of: paragraph, positions, into: &leaf)
        }
        return leaf
    }

    private func inlinePositions(in block: SyntaxNode, in containers: BlockContainers) -> InlinePositions? {
        extents.lineRange(of: block).flatMap {
            InlinePositions(of: block, lines: lines, blockLines: $0, containers: containers)
        }
    }

    func codeLeaf(_ code: SyntaxNode, on lineRange: ClosedRange<Int>, in containers: BlockContainers) -> Leaf {
        var firstContentLine = lineRange.lowerBound
        var lastContentLine = lineRange.upperBound
        var hidden: [Range<Int>] = []
        if code.isFenced, let start = extents.utf8Range(of: code)?.lowerBound {
            let openingLine = lines.utf8Range(ofLine: lineRange.lowerBound)
            // A list marker in front of the fence stays visible.
            hidden.append(containers.opensItem(lineRange.lowerBound) ? start..<openingLine.upperBound : openingLine)
            firstContentLine += 1
            // A line that is neither the opening fence nor content is the closing one.
            if lineRange.count > code.literalLineCount + 1 {
                hidden.append(lines.utf8Range(ofLine: lineRange.upperBound))
                lastContentLine -= 1
            }
        }
        let contentRange = firstContentLine <= lastContentLine
            ? lines.utf16Range(ofLines: firstContentLine...lastContentLine)
            : NSRange(location: lines.utf16Range(ofLines: lineRange.lowerBound...lineRange.lowerBound).upperBound, length: 0)
        let language = code.fenceInfo
            .split(whereSeparator: \.isWhitespace).first
            .map { $0.lowercased() }
        return Leaf(kind: .codeBlock(CodeContent(language: language, contentRange: contentRange)), hidden: hidden)
    }

    func tableContent(of table: SyntaxNode) -> TableContent {
        let rows = table.children.map { $0.children.map(text(ofCell:)) }
        return TableContent(
            header: rows.first ?? [],
            rows: Array(rows.dropFirst()),
            alignments: table.columnAlignments
        )
    }

    private func text(ofCell cell: SyntaxNode) -> String {
        var text = CellText()
        append(cell, to: &text)
        return text.finished
    }

    private func append(_ node: SyntaxNode, to text: inout CellText) {
        switch node.kind {
        case .text: text.append(node.literal)
        case .code: text.appendVerbatim(node.literal)
        case .inlineHTML:
            let html = node.literal
            if isLineBreakTag(html) {
                text.breakLine()
            } else if !html.hasPrefix("<!--") {
                text.appendVerbatim(html)
            }
        case .softBreak, .lineBreak: text.append(" ")
        default:
            for child in node.children {
                append(child, to: &text)
            }
        }
    }

    /// As to a browser, only the name counts: attributes change nothing, and `</br>` is a break too.
    private func isLineBreakTag(_ html: String) -> Bool {
        html.prefixMatch(of: /<\/?br[\s\/>]/.ignoresCase()) != nil
    }

    private func alternativeText(of node: SyntaxNode) -> String {
        let content = node.children.map { child in
            switch child.kind {
            case .text, .inlineHTML: child.literal
            case .code: "`\(child.literal)`"
            case .softBreak: " "
            case .lineBreak: "\n"
            default: alternativeText(of: child)
            }
        }.joined()
        return node.kind == .strikethrough ? "~\(content)~" : content
    }

    // MARK: Inline syntax

    private func readInlines(of block: SyntaxNode, _ positions: InlinePositions, into leaf: inout Leaf) {
        var literal: [Range<Int>] = []
        collectInlines(in: block, positions, into: &leaf, literal: &literal)
        readEscapesAndReferences(in: positions, outside: leaf.hidden + literal, into: &leaf)
        leaf.hidden += positions.breakingBackslashes.map { $0..<($0 + 1) }
    }

    /// `literal` gathers where a backslash is a character like any other.
    private func collectInlines(
        in container: SyntaxNode, _ positions: InlinePositions, into leaf: inout Leaf, literal: inout [Range<Int>]
    ) {
        for child in container.children {
            switch child.kind {
            case .emphasis:
                addDelimited(child, style: .emphasis, positions, to: &leaf)
            case .strong:
                addDelimited(child, style: .strong, positions, to: &leaf)
            case .strikethrough:
                addDelimited(child, style: .strikethrough, positions, to: &leaf)
            case .link, .image:
                addDelimited(child, style: .link(destination: child.destination), positions, to: &leaf)
                if let range = positions.range(of: child), lines.bytes[range].first == UInt8(ascii: "<") {
                    literal.append(range)
                }
            case .code:
                if let range = positions.range(of: child) {
                    literal.append(range)
                    addCode(on: range, to: &leaf)
                }
            case .inlineHTML:
                positions.range(of: child).map { literal.append($0) }
            default:
                break
            }
            collectInlines(in: child, positions, into: &leaf, literal: &literal)
        }
    }

    private func addDelimited(
        _ node: SyntaxNode, style: InlineSpan.Style, _ positions: InlinePositions, to leaf: inout Leaf
    ) {
        guard let outer = positions.range(of: node), let inner = contentRange(of: node, positions),
              outer.contains(inner)
        else { return }
        leaf.hidden.append(outer.lowerBound..<inner.lowerBound)
        leaf.hidden.append(inner.upperBound..<outer.upperBound)
        leaf.spans.append((inner, style))
    }

    private func addCode(on range: Range<Int>, to leaf: inout Leaf) {
        let delimiterLength = lines.bytes.runLength(of: UInt8(ascii: "`"), from: range.lowerBound, to: range.upperBound)
        guard range.count > delimiterLength * 2 else { return }
        let inner = (range.lowerBound + delimiterLength)..<(range.upperBound - delimiterLength)
        leaf.hidden.append(range.lowerBound..<inner.lowerBound)
        leaf.hidden.append(inner.upperBound..<range.upperBound)
        leaf.spans.append((inner, .code))
    }

    /// cmark does not say where the escapes and character references were, so they are found in the
    /// text. `excluded` is what is literal or hidden already.
    private func readEscapesAndReferences(
        in positions: InlinePositions, outside excluded: [Range<Int>], into leaf: inout Leaf
    ) {
        let excluded = excluded.sorted { $0.lowerBound < $1.lowerBound }
        var passed = 0
        var excludedEnd = 0
        for line in positions.textLines {
            var index = line.startIndex
            while index + 1 < line.endIndex {
                let isEscape = line[index] == UInt8(ascii: "\\") && line[index + 1].isASCIIPunctuation
                guard isEscape || line[index] == UInt8(ascii: "&") else {
                    index += 1
                    continue
                }
                while passed < excluded.count, excluded[passed].lowerBound <= index {
                    excludedEnd = max(excludedEnd, excluded[passed].upperBound)
                    passed += 1
                }
                let isLiteral = index < excludedEnd
                if isEscape {
                    if !isLiteral {
                        leaf.hidden.append(index..<(index + 1))
                    }
                    index += 2
                } else if !isLiteral, let reference = CharacterReference(after: line[(index + 1)...]) {
                    let end = index + 1 + reference.length
                    leaf.spans.append((index..<end, .character(reference.character)))
                    index = end
                } else {
                    index += 1
                }
            }
        }
    }

    // MARK: Block syntax

    /// Where an ATX heading's optional closing `##` ends, or `start` when there is none.
    private func closingSequenceEnd(after start: Int) -> Int {
        let lineEnd = lines.utf8Range(ofLine: lines.line(containingUTF8: start)).upperBound
        let end = lines.bytes.runEnd(from: start, to: lineEnd) { $0.isBlank || $0 == UInt8(ascii: "#") }
        let reachesLineEnd = end == lineEnd || lines.bytes[end].isLineEnd
        return reachesLineEnd ? end : start
    }

    // MARK: Positions

    private func contentRange(of node: SyntaxNode, _ positions: InlinePositions) -> Range<Int>? {
        guard let first = node.children.firstNonNil(positions.range(of:)),
              let last = node.childrenBackwards.firstNonNil(positions.range(of:)),
              first.lowerBound <= last.upperBound
        else { return nil }
        return first.lowerBound..<last.upperBound
    }

    private func pathExtension(of source: String) -> String {
        let path = URLComponents(string: source)?.path ?? source
        return (path as NSString).pathExtension.lowercased()
    }

    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
}

private extension Sequence {
    func firstNonNil<Result>(_ transform: (Element) -> Result?) -> Result? {
        for element in self {
            if let result = transform(element) { return result }
        }
        return nil
    }
}

private extension Range<Int> {
    func contains(_ other: Range<Int>) -> Bool {
        lowerBound <= other.lowerBound && other.upperBound <= upperBound
    }
}
