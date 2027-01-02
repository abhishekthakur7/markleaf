import Foundation

/// A leaf block under construction, still in the parser's UTF-8 offsets.
struct Leaf {
    var kind: BlockKind
    var hidden: [Range<Int>] = []
    var spans: [(range: Range<Int>, style: InlineSpan.Style)] = []
    var isEmphasised = false
    var title: Range<Int>?
    /// Where the block starts when that is past the first line of its node.
    var firstLine: Int?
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
            if let outer = extents.utf8Range(of: heading, in: containers), let inner = contentRange(of: heading, positions),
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
        let positions = inlinePositions(in: paragraph, in: containers)
        if let image = paragraph.onlyChild, image.kind == .image, case let source = image.destination, !source.isEmpty {
            let kind: MediaReference.Kind = Self.videoExtensions.contains(pathExtension(of: source)) ? .video : .image
            var leaf = Leaf(kind: .media(MediaReference(kind: kind, source: source, alternativeText: alternativeText(of: image))))
            // Link definitions above the image are not part of it.
            leaf.firstLine = positions.map { lines.line(containingUTF8: $0.textStart) }
            return leaf
        }
        var leaf = Leaf(kind: .paragraph)
        leaf.isEmphasised = paragraph.onlyChild?.kind == .emphasis
        if let positions {
            readInlines(of: paragraph, positions, into: &leaf)
        }
        return leaf
    }

    private func inlinePositions(in block: SyntaxNode, in containers: BlockContainers) -> InlinePositions? {
        extents.lineRange(of: block, in: containers).flatMap {
            InlinePositions(of: block, lines: lines, blockLines: $0, containers: containers)
        }
    }

    func codeLeaf(_ code: SyntaxNode, on lineRange: ClosedRange<Int>, in containers: BlockContainers) -> Leaf {
        var firstContentLine = lineRange.lowerBound
        var lastContentLine = lineRange.upperBound
        var hidden: [Range<Int>] = []
        if code.isFenced, let start = extents.utf8Range(of: code, in: containers)?.lowerBound {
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
        guard let reported = positions.range(of: node) else { return }
        // A link or image with no text has nothing to show.
        guard node.hasChildren else {
            leaf.hidden.append(reported)
            return
        }
        guard let inner = contentRange(of: node, positions) else { return }
        // cmark gives emphasis all of the runs of marks it opens and closes with, though it may use
        // only the marks next to its content and leave the others as text.
        let outer = node.kind.markCount.map { (inner.lowerBound - $0)..<(inner.upperBound + $0) } ?? reported
        guard reported.contains(outer), outer.contains(inner) else { return }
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
        guard let start = contentEdge(of: node, { $0.children }, \.lowerBound, outward: -1, positions),
              let end = contentEdge(of: node, { $0.childrenBackwards }, \.upperBound, outward: 1, positions),
              start <= end
        else { return nil }
        return start..<end
    }

    /// Where the content of `node` starts or ends. Emphasis at that edge reaches only as far as its
    /// own marks go beyond its content, whatever cmark says. The strikethrough extension gives a
    /// lone `~` no position, so text without one is counted by its length.
    private func contentEdge<Children: Sequence<SyntaxNode>>(
        of node: SyntaxNode,
        _ children: (SyntaxNode) -> Children,
        _ bound: KeyPath<Range<Int>, Int>,
        outward: Int,
        _ positions: InlinePositions
    ) -> Int? {
        var container = node
        var beyond = 0
        while true {
            let first = children(container).firstNonNil { child -> (node: SyntaxNode, range: Range<Int>)? in
                if let range = positions.range(of: child) { return (child, range) }
                // A hard break has no position either, but the backslash that makes one at the start
                // of emphasis does.
                if child.kind == .lineBreak, outward < 0, let start = positions.range(of: container)?.lowerBound,
                   let backslash = positions.breakingBackslashes.first(where: { $0 >= start }) {
                    return (child, backslash..<(backslash + 1))
                }
                if child.kind == .text { beyond += child.literal.utf8.count }
                return nil
            }
            guard let first else { return nil }
            guard let count = first.node.kind.markCount else { return first.range[keyPath: bound] + outward * beyond }
            beyond += count
            container = first.node
        }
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

private extension SyntaxNode.Kind {
    /// How many marks emphasis takes on each side.
    var markCount: Int? {
        switch self {
        case .emphasis: 1
        case .strong: 2
        default: nil
        }
    }
}

private extension Range<Int> {
    func contains(_ other: Range<Int>) -> Bool {
        lowerBound <= other.lowerBound && other.upperBound <= upperBound
    }
}
