import Foundation

/// A list item no block has been built for yet.
private struct Item {
    var marker: BlockContainers.Marker
    var kind: ListMarker.Kind
    var containers: BlockContainers
}

/// What is left to do in walking a top-level node. Containers can nest as deep as a line is long,
/// which is too deep to walk by recursion.
private enum Step {
    case visit(SyntaxNode, BlockContainers)
    case enter(item: SyntaxNode, ListMarker.Kind, isTight: Bool, BlockContainers)
    case leaveItem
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
        let containers = BlockContainers(lines: lines)
        let lineRange = extents.lineRange(of: node, in: containers)
        // The parser read the header of a table split off a paragraph as more of that paragraph,
        // and could read it as something else afresh, as with `2. a | b`.
        topLevelLine = lineRange?.lowerBound == splitTableLine ? nil : lineRange?.lowerBound
        splitTableLine = node.isSplitFromTable ? lineRange.map { $0.upperBound + 1 } : nil
        var steps = [Step.visit(node, containers)]
        while let step = steps.popLast() {
            take(step, then: &steps)
        }
    }

    /// `steps` is a stack, so what `step` leads to goes on it last first.
    private mutating func take(_ step: Step, then steps: inout [Step]) {
        switch step {
        case .visit(let node, let containers):
            visit(node, in: containers, then: &steps)
        case .enter(let item, let kind, let isTight, let containers):
            guard let (inner, marker) = containers.entering(item: item, isTight: isTight) else { return }
            pendingItems.append(Item(marker: marker, kind: kind, containers: inner))
            steps.append(.leaveItem)
            steps += item.childrenBackwards.map { .visit($0, inner) }
        case .leaveItem:
            appendPendingItems(before: .max)
        }
    }

    private mutating func visit(_ node: SyntaxNode, in containers: BlockContainers, then steps: inout [Step]) {
        switch node.kind {
        case .quote:
            let inner = containers.enteringQuote()
            steps += node.childrenBackwards.map { .visit($0, inner) }
        case .list:
            steps += node.children.enumerated().reversed().map { index, item in
                let kind: ListMarker.Kind = node.isBulletList ? .bullet : .number(node.firstNumber + index)
                return .enter(item: item, kind, isTight: node.isTightList, containers)
            }
        case .heading:
            guard let lineRange = extents.lineRange(of: node, in: containers) else { return }
            append(reader.headingLeaf(node, on: lineRange, in: containers), for: node, in: containers)
        case .paragraph:
            append(reader.paragraphLeaf(node, in: containers), for: node, in: containers)
        case .codeBlock:
            guard let lineRange = extents.lineRange(of: node, in: containers) else { return }
            append(reader.codeLeaf(node, on: lineRange, in: containers), for: node, in: containers)
        case .table:
            append(Leaf(kind: .table(reader.tableContent(of: node))), for: node, in: containers)
        case .thematicBreak:
            append(Leaf(kind: .thematicBreak), for: node, in: containers)
        case .htmlBlock:
            append(Leaf(kind: .html), for: node, in: containers)
        default:
            steps += node.childrenBackwards.map { .visit($0, containers) }
        }
    }

    private mutating func append(_ leaf: Leaf, for node: SyntaxNode, in containers: BlockContainers) {
        guard let lineRange = extents.lineRange(of: node, in: containers) else { return }
        let blockLines = (leaf.firstLine ?? lineRange.lowerBound)...lineRange.upperBound
        appendPendingItems(before: blockLines.lowerBound)
        append(leaf, on: blockLines, in: containers)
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
