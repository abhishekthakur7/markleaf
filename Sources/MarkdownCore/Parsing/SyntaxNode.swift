import cmark_gfm
import cmark_gfm_extensions
import Foundation

/// A node of the syntax tree cmark builds, read in place.
///
/// Nodes live only as long as the call that hands them out.
struct SyntaxNode {
    enum Kind {
        case document, quote, list, listItem
        case paragraph, heading, codeBlock, htmlBlock, thematicBreak
        case table, tableRow, tableCell
        case text, code, inlineHTML, softBreak, lineBreak
        case emphasis, strong, strikethrough, link, image
        case other
    }

    /// One-based, with the column counted in UTF-8 bytes. Inline nodes are often misplaced; see
    /// `InlinePositions`.
    struct Location: Comparable {
        var line: Int
        var column: Int

        static func < (first: Location, second: Location) -> Bool {
            (first.line, first.column) < (second.line, second.column)
        }
    }

    let kind: Kind
    fileprivate let node: UnsafeMutablePointer<cmark_node>

    init(_ node: UnsafeMutablePointer<cmark_node>) {
        self.node = node
        kind = Kind(of: node)
    }

    var parent: SyntaxNode? { node.pointee.parent.map(SyntaxNode.init) }

    var children: some Sequence<SyntaxNode> {
        sequence(state: node.pointee.first_child) { next in
            defer { next = next?.pointee.next }
            return next.map(SyntaxNode.init)
        }
    }

    var hasChildren: Bool { node.pointee.first_child != nil }

    var childrenBackwards: some Sequence<SyntaxNode> {
        sequence(state: node.pointee.last_child) { next in
            defer { next = next?.pointee.prev }
            return next.map(SyntaxNode.init)
        }
    }

    /// Every node under this one in document order, twice each: on the way in and on the way out.
    /// Inline content can nest as deep as a line is long, which is too deep to walk by recursion.
    var events: some Sequence<(node: SyntaxNode, isEntering: Bool)> {
        let root = node
        return sequence(state: node.pointee.first_child.map { (node: $0, isEntering: true) }) { next in
            guard let (current, isEntering) = next else { return nil }
            if isEntering {
                next = current.pointee.first_child.map { ($0, true) } ?? (current, false)
            } else if let sibling = current.pointee.next {
                next = (sibling, true)
            } else {
                next = current.pointee.parent.flatMap { $0 == root ? nil : ($0, false) }
            }
            return (SyntaxNode(current), isEntering)
        }
    }

    var id: Int { Int(bitPattern: node) }

    var onlyChild: SyntaxNode? {
        guard let child = node.pointee.first_child, child == node.pointee.last_child else { return nil }
        return SyntaxNode(child)
    }

    /// `nil` when cmark gives none or one that makes no sense.
    var range: Range<Location>? {
        let node = node.pointee
        guard node.start_line > 0, node.start_column > 0, endLine > 0, node.end_column >= 0 else { return nil }
        // A code span is placed without its backticks.
        let start = Location(line: Int(node.start_line), column: Int(node.start_column - node.backtick_count))
        let end = Location(line: Int(endLine), column: Int(node.end_column + 1 + node.backtick_count))
        return start <= end ? start..<end : nil
    }

    /// Strikethrough is given the column its closer ends in, but stays on the line it opened on.
    /// The closer is on the line where the last thing inside ends.
    private var endLine: Int32 {
        var innermost = node
        while Kind(of: innermost) == .strikethrough, let last = innermost.pointee.last_child {
            innermost = last
        }
        return innermost.pointee.end_line
    }

    /// Whether this is a paragraph split off the top of the table after it. No other paragraph can
    /// have a table on the very next line.
    var isSplitFromTable: Bool {
        guard kind == .paragraph, let next = node.pointee.next, Kind(of: next) == .table else { return false }
        return next.pointee.start_line == node.pointee.end_line + 1
    }

    // MARK: What only some kinds have

    /// The content of text, a code span or inline HTML.
    var literal: String { String(node.pointee.as.literal) }

    /// How many lines the content of a code or HTML block runs over. For code, neither fence counts,
    /// nor do the blank lines that trail an indented block.
    var literalLineCount: Int {
        let literal = kind == .codeBlock ? node.pointee.as.code.literal : node.pointee.as.literal
        let bytes = UnsafeBufferPointer(start: literal.data, count: Int(literal.len))
        return bytes.indices.count { bytes[$0].endsLine(before: $0 + 1 < bytes.count ? bytes[$0 + 1] : nil) }
    }

    /// Where a link or image points.
    var destination: String { String(node.pointee.as.link.url) }

    /// Whether a code block is set off by fences rather than indentation.
    var isFenced: Bool { node.pointee.as.code.fenced != 0 }

    /// What follows the opening fence of a code block.
    var fenceInfo: String { String(node.pointee.as.code.info) }

    var headingLevel: Int { Int(node.pointee.as.heading.level) }

    var isBulletList: Bool { node.pointee.as.list.list_type == CMARK_BULLET_LIST }

    /// The number of an ordered list's first item.
    var firstNumber: Int { Int(node.pointee.as.list.start) }

    var isTightList: Bool { node.pointee.as.list.tight }

    var columnAlignments: [TableContent.Alignment] {
        let alignments = UnsafeBufferPointer(
            start: cmark_gfm_extensions_get_table_alignments(node),
            count: Int(cmark_gfm_extensions_get_table_columns(node))
        )
        return alignments.map { alignment in
            switch alignment {
            case UInt8(ascii: "c"): .center
            case UInt8(ascii: "r"): .trailing
            default: .leading
            }
        }
    }
}

extension SyntaxNode.Kind {
    init(of node: UnsafeMutablePointer<cmark_node>) {
        self = switch cmark_node_type(UInt32(node.pointee.type)) {
        case CMARK_NODE_TEXT: .text
        case CMARK_NODE_SOFTBREAK: .softBreak
        case CMARK_NODE_LINEBREAK: .lineBreak
        case CMARK_NODE_CODE: .code
        case CMARK_NODE_HTML_INLINE: .inlineHTML
        case CMARK_NODE_EMPH: .emphasis
        case CMARK_NODE_STRONG: .strong
        case CMARK_NODE_LINK: .link
        case CMARK_NODE_IMAGE: .image
        case CMARK_NODE_PARAGRAPH: .paragraph
        case CMARK_NODE_HEADING: .heading
        case CMARK_NODE_LIST: .list
        case CMARK_NODE_ITEM: .listItem
        case CMARK_NODE_BLOCK_QUOTE: .quote
        case CMARK_NODE_CODE_BLOCK: .codeBlock
        case CMARK_NODE_HTML_BLOCK: .htmlBlock
        case CMARK_NODE_THEMATIC_BREAK: .thematicBreak
        case CMARK_NODE_DOCUMENT: .document
        default: Self(ofExtensionNode: node)
        }
    }

    /// Extensions get their node types only when they are registered.
    private init(ofExtensionNode node: UnsafeMutablePointer<cmark_node>) {
        self = switch String(cString: cmark_node_get_type_string(node)) {
        case "table": .table
        case "table_header", "table_row": .tableRow
        case "table_cell": .tableCell
        case "strikethrough": .strikethrough
        default: .other
        }
    }
}

extension String {
    fileprivate init(_ chunk: cmark_chunk) {
        self = LineIndex.string(fromParser: UnsafeBufferPointer(start: chunk.data, count: Int(chunk.len)))
    }
}
