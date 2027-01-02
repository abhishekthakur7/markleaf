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
            let edges = contentEdges(in: heading, positions)
            if let outer = extents.utf8Range(of: heading, in: containers), let inner = contentRange(of: heading, edges),
               outer.contains(inner) {
                // Lines before the title's own hold link definitions, which stay visible.
                if lines.line(containingUTF8: outer.lowerBound) == lines.line(containingUTF8: inner.lowerBound) {
                    leaf.hidden.append(outer.lowerBound..<inner.lowerBound)
                }
                leaf.hidden.append(inner.upperBound..<max(outer.upperBound, closingSequenceEnd(after: inner.upperBound)))
            }
            readInlines(of: heading, edges, positions, into: &leaf)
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
            readInlines(of: paragraph, contentEdges(in: paragraph, positions), positions, into: &leaf)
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
        for (node, isEntering) in cell.events where isEntering {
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
            default: break
            }
        }
        return text.finished
    }

    /// As to a browser, only the name counts: attributes change nothing, and `</br>` is a break too.
    private func isLineBreakTag(_ html: String) -> Bool {
        html.prefixMatch(of: /<\/?br[\s\/>]/.ignoresCase()) != nil
    }

    private func alternativeText(of node: SyntaxNode) -> String {
        var text = ""
        for (child, isEntering) in node.events {
            switch child.kind {
            case .strikethrough: text += "~"
            case .text, .inlineHTML: text += isEntering ? child.literal : ""
            case .code: text += isEntering ? "`\(child.literal)`" : ""
            case .softBreak: text += isEntering ? " " : ""
            case .lineBreak: text += isEntering ? "\n" : ""
            default: break
            }
        }
        return text
    }

    // MARK: Inline syntax

    private func readInlines(
        of block: SyntaxNode, _ edges: [Int: ContentEdges], _ positions: InlinePositions, into leaf: inout Leaf
    ) {
        var literal: [Range<Int>] = []
        for (node, isEntering) in block.events where isEntering {
            switch node.kind {
            case .emphasis:
                addDelimited(node, style: .emphasis, edges, positions, to: &leaf)
            case .strong:
                addDelimited(node, style: .strong, edges, positions, to: &leaf)
            case .strikethrough:
                addDelimited(node, style: .strikethrough, edges, positions, to: &leaf)
            case .link, .image:
                addDelimited(node, style: .link(destination: node.destination), edges, positions, to: &leaf)
                if let range = positions.range(of: node), lines.bytes[range].first == UInt8(ascii: "<") {
                    literal.append(range)
                }
            case .code:
                if let range = positions.range(of: node) {
                    literal.append(range)
                    addCode(on: range, to: &leaf)
                }
            case .inlineHTML:
                positions.range(of: node).map { literal.append($0) }
            default:
                break
            }
        }
        // `literal` is where a backslash is a character like any other.
        readEscapesAndReferences(in: positions, outside: leaf.hidden + literal, into: &leaf)
        leaf.hidden += positions.breakingBackslashes.map { $0..<($0 + 1) }
    }

    private func addDelimited(
        _ node: SyntaxNode, style: InlineSpan.Style, _ edges: [Int: ContentEdges], _ positions: InlinePositions,
        to leaf: inout Leaf
    ) {
        guard let reported = positions.range(of: node) else { return }
        // A link or image with no text has nothing to show.
        guard node.hasChildren else {
            leaf.hidden.append(reported)
            return
        }
        guard let inner = contentRange(of: node, edges) else { return }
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

    private typealias ContentEdges = (start: Int?, end: Int?)

    private func contentRange(of node: SyntaxNode, _ edges: [Int: ContentEdges]) -> Range<Int>? {
        guard let start = edges[node.id]?.start, let end = edges[node.id]?.end, start <= end else { return nil }
        return start..<end
    }

    /// Where the content of `block` and of each node under it starts and ends, by the node's `id`.
    /// They are worked out from the innermost out, as emphasis at an edge of a node reaches only as
    /// far as its own marks go beyond its content, whatever cmark says.
    private func contentEdges(in block: SyntaxNode, _ positions: InlinePositions) -> [Int: ContentEdges] {
        var edges: [Int: ContentEdges] = [:]
        func read(_ node: SyntaxNode) {
            var start = contentEdge(of: node, node.children, \.lowerBound, outward: -1, edges, positions)
            var end = contentEdge(of: node, node.childrenBackwards, \.upperBound, outward: 1, edges, positions)
            // A line break has no position, so one at an edge of a link's text is found by the brackets.
            if node.kind == .link || node.kind == .image, let opening = positions.range(of: node)?.lowerBound {
                let textStart = opening + (node.kind == .image ? 2 : 1)
                if node.children.first(where: { _ in true })?.isLineBreak == true {
                    start = textStart
                }
                if node.childrenBackwards.first(where: { _ in true })?.isLineBreak == true {
                    end = lines.bytes[(end ?? textStart)...].firstIndex(of: UInt8(ascii: "]"))
                }
            }
            edges[node.id] = (start, end)
        }
        for (node, isEntering) in block.events where !isEntering && node.hasChildren {
            read(node)
        }
        read(block)
        return edges
    }

    /// `children` are those of `node`, from the edge asked for.
    private func contentEdge(
        of node: SyntaxNode,
        _ children: some Sequence<SyntaxNode>,
        _ bound: KeyPath<Range<Int>, Int>,
        outward: Int,
        _ edges: [Int: ContentEdges],
        _ positions: InlinePositions
    ) -> Int? {
        for child in children {
            if let range = positions.range(of: child) {
                guard let count = child.kind.markCount else { return range[keyPath: bound] }
                let inner = outward < 0 ? edges[child.id]?.start : edges[child.id]?.end
                return inner.map { $0 + outward * count }
            }
            // A hard break has no position either, but the backslash that makes one at the start
            // of emphasis does.
            if child.kind == .lineBreak, outward < 0, let start = positions.range(of: node)?.lowerBound,
               let backslash = positions.breakingBackslashes.first(where: { $0 >= start }) {
                return backslash
            }
        }
        return nil
    }

    private func pathExtension(of source: String) -> String {
        let path = URLComponents(string: source)?.path ?? source
        return (path as NSString).pathExtension.lowercased()
    }

    private static let videoExtensions: Set<String> = ["mp4", "mov", "m4v"]
}

private extension SyntaxNode {
    var isLineBreak: Bool { kind == .softBreak || kind == .lineBreak }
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
