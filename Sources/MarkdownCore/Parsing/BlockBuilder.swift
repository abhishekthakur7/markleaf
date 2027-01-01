import Foundation

/// A list item no block has been built for yet.
private struct Item {
    var marker: BlockContainers.Marker
    var kind: ListMarker.Kind
    var containers: BlockContainers
}

/// Assembles the blocks of a document from its top-level nodes, taken one at a time.
struct BlockBuilder {
    private let lines: LineIndex
    private let extents: BlockExtents
    private let reader: NodeReader
    private(set) var blocks: [Block] = []
    private var pendingItems: [Item] = []
    private var topLevelLine: Int?
    private var splitTableLine: Int?
    private var definitionScan: LinkDefinitionScan

    init(lines: LineIndex) {
        self.lines = lines
        extents = BlockExtents(lines: lines)
        reader = NodeReader(lines: lines)
        definitionScan = LinkDefinitionScan(lines: lines)
    }

    /// `nil` when they cannot be told reliably. Complete once every node has been visited.
    var linkDefinitions: [NSRange]? { definitionScan.definitions() }

    mutating func visitTopLevel(_ node: SyntaxNode) {
        let lineRange = extents.lineRange(of: node)
        // The parser read the header of a table split off a paragraph as more of that paragraph,
        // and could read it as something else afresh, as with `2. a | b`.
        topLevelLine = lineRange?.lowerBound == splitTableLine ? nil : lineRange?.lowerBound
        splitTableLine = node.isSplitFromTable ? lineRange.map { $0.upperBound + 1 } : nil
        visit(node, in: BlockContainers(lines: lines))
    }

    private mutating func visit(_ node: SyntaxNode, in containers: BlockContainers) {
        switch node.kind {
        case .quote:
            let inner = containers.enteringQuote()
            for child in node.children {
                visit(child, in: inner)
            }
        case .list:
            for (index, item) in node.children.enumerated() {
                visit(item, as: node.isBulletList ? .bullet : .number(node.firstNumber + index), of: node, in: containers)
            }
        case .heading:
            guard let lineRange = extents.lineRange(of: node) else { return }
            append(reader.headingLeaf(node, on: lineRange, in: containers), for: node, in: containers)
        case .paragraph:
            append(reader.paragraphLeaf(node, in: containers), for: node, in: containers)
        case .codeBlock:
            guard let lineRange = extents.lineRange(of: node) else { return }
            append(reader.codeLeaf(node, on: lineRange, in: containers), for: node, in: containers)
        case .table:
            append(Leaf(kind: .table(reader.tableContent(of: node))), for: node, in: containers)
        case .thematicBreak:
            append(Leaf(kind: .thematicBreak), for: node, in: containers)
        case .htmlBlock:
            append(Leaf(kind: .html), for: node, in: containers)
        default:
            for child in node.children {
                visit(child, in: containers)
            }
        }
    }

    private mutating func visit(
        _ item: SyntaxNode, as kind: ListMarker.Kind, of list: SyntaxNode, in containers: BlockContainers
    ) {
        guard let (inner, marker) = containers.entering(item: item, isTight: list.isTightList) else { return }
        pendingItems.append(Item(marker: marker, kind: kind, containers: inner))
        for child in item.children {
            visit(child, in: inner)
        }
        appendPendingItems(before: .max)
    }

    private mutating func append(_ leaf: Leaf, for node: SyntaxNode, in containers: BlockContainers) {
        guard let lineRange = extents.lineRange(of: node) else { return }
        appendPendingItems(before: lineRange.lowerBound)
        append(leaf, on: lineRange, in: containers)
        definitionScan.account(for: node, on: lineRange)
    }

    /// Gives items whose content does not start on the line of their marker a block for that line.
    private mutating func appendPendingItems(before line: Int) {
        while let first = pendingItems.first?.marker.line, first < line,
              let innermost = pendingItems.last(where: { $0.marker.line == first }) {
            append(Leaf(kind: .paragraph), on: first...first, in: innermost.containers)
            definitionScan.account(forItemsAloneOnLine: first)
        }
    }

    private mutating func append(_ leaf: Leaf, on lineRange: ClosedRange<Int>, in containers: BlockContainers) {
        let quoteDepth = containers.quoteDepth
        var list = containers.listPlacement
        var hidden = leaf.hidden
        var indentation: [Range<Int>] = []
        var splitTabs: [(line: Int, columns: Int)] = []
        if quoteDepth > 0 || list != nil {
            for line in lineRange {
                let content = containers.content(ofLine: line)
                hidden += content.quoteMarkers
                if content.columnsLeftOfTab > 0 {
                    splitTabs.append((line, content.columnsLeftOfTab))
                }
                guard list != nil else { continue }
                content.indentation.forEach { indentation.appendJoining($0) }
                if !leaf.kind.keepsIndentation {
                    indentation.appendJoining(content.ownIndentation)
                }
            }
        }
        if list != nil {
            list?.indentation = indentation.map { lines.utf16Range(utf8: $0, likelyIn: lineRange) }
            list?.markers = takeMarkers(on: lineRange)
        }
        hidden.removeAll { $0.isEmpty }
        hidden.sort { $0.lowerBound < $1.lowerBound }
        let range = lines.utf16Range(ofLines: lineRange)
        var kind = leaf.kind
        if case .codeBlock(var code) = kind {
            for (line, columns) in splitTabs {
                code.splitTabColumns[lines.utf16Range(ofLines: line...line).location - range.location] = columns
            }
            kind = .codeBlock(code)
        }
        var block = Block(
            kind: kind,
            range: range,
            quoteDepth: quoteDepth,
            hiddenRanges: hidden.map { lines.utf16Range(utf8: $0, likelyIn: lineRange) },
            list: list,
            spans: leaf.spans.map { InlineSpan(range: lines.utf16Range(utf8: $0.range, likelyIn: lineRange), style: $0.style) }
        )
        block.isEmphasised = leaf.isEmphasised
        block.titleRange = leaf.title.map { lines.utf16Range(utf8: $0, likelyIn: lineRange) }
        block.beginsTopLevelNode = topLevelLine == lineRange.lowerBound
        topLevelLine = nil
        blocks.append(block)
    }

    private mutating func takeMarkers(on lineRange: ClosedRange<Int>) -> [ListMarker] {
        guard !pendingItems.isEmpty else { return [] }
        let markers = pendingItems.prefix { $0.marker.line <= lineRange.upperBound }.map { item in
            ListMarker(
                range: lines.utf16Range(utf8: item.marker.range, likelyIn: lineRange),
                kind: item.kind,
                level: item.containers.listLevel,
                checkbox: item.marker.checkbox.map { checkbox in
                    Checkbox(
                        range: lines.utf16Range(utf8: checkbox, likelyIn: lineRange),
                        isChecked: lines.bytes[checkbox.lowerBound + Checkbox.tickOffset].isCheck
                    )
                }
            )
        }
        pendingItems.removeFirst(markers.count)
        return markers
    }
}

private extension BlockKind {
    /// Whether blanks at the start of a line are part of the text.
    var keepsIndentation: Bool {
        switch self {
        case .codeBlock, .html: true
        default: false
        }
    }
}
