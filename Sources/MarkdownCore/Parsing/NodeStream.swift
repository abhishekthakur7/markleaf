import cmark_gfm
import cmark_gfm_extensions
import Foundation

extension SyntaxNode {
    /// Parses `text` and calls `body` with each top-level node in order.
    ///
    /// The tree of a whole text takes many times the memory of the text, so each node is taken off
    /// it and freed as soon as the parser is done with it. That takes the inline parsing, which
    /// cmark does at the very end, out of its hands. It needs all the link definitions of the text,
    /// so a text that may have any is first run through for those alone.
    static func parse(_ text: [UInt8], _ body: (SyntaxNode) -> Void) {
        text.withUnsafeBytes { text in
            let definitions = mayDefineLinks(text) ? NodeStream() : nil
            definitions?.readDefinitions(in: text)
            NodeStream().read(text, definitions: definitions, body)
        }
    }

    private static func mayDefineLinks(_ text: UnsafeRawBufferPointer) -> Bool {
        guard let start = text.baseAddress else { return false }
        return memmem(start, text.count, "]:", 2) != nil
    }
}

/// Runs a text through cmark and hands out the top-level nodes one by one.
///
/// This reaches into cmark's parser structure, which a new minor version is free to change.
private final class NodeStream {
    typealias Node = UnsafeMutablePointer<cmark_node>

    private static let batchSize = 65_536
    private static let extensions: Void = cmark_gfm_core_extensions_ensure_registered()

    private let parser: UnsafeMutablePointer<cmark_parser>

    init() {
        Self.extensions
        // With spans, a table cell that holds only `^` joins the one above and reads as empty.
        parser = cmark_parser_new(CMARK_OPT_TABLE_SPANS | CMARK_OPT_SOURCEPOS)
        // `tasklist` is only there to take `[ ]` off the text of an item; whether the box is
        // ticked is read from the source.
        for name in ["table", "strikethrough", "tasklist"] {
            cmark_parser_attach_syntax_extension(parser, cmark_find_syntax_extension(name))
        }
        // `cmark_parser_finish` sets up the extensions' characters only for the inline parsing it
        // does itself, and most of that happens by hand here.
        cmark_manage_extensions_special_characters(parser, 1)
    }

    deinit {
        cmark_parser_free(parser)
    }

    /// Reads `text` for nothing but the link definitions in it.
    func readDefinitions(in text: UnsafeRawBufferPointer) {
        readBlocks(of: text) { _ in }
        // Completes a paragraph at the end, with the definitions it holds.
        Array("\n\n".utf8).withUnsafeBytes { readBlocks(of: $0) { _ in } }
    }

    /// `definitions` has read the definitions in `text`; without it there are none.
    func read(_ text: UnsafeRawBufferPointer, definitions: NodeStream?, _ body: (SyntaxNode) -> Void) {
        let references = definitions?.parser.pointee.refmap
        // What cmark allows references to add to a text.
        references?.pointee.max_ref_size = max(text.count, 100_000)
        readBlocks(of: text) { node in
            parseInlines(in: node, references: references)
            body(SyntaxNode(node))
        }
        // By now this parser has seen every definition too, and it does the rest by itself.
        parser.pointee.refmap.pointee.ref_size = references?.pointee.ref_size ?? 0
        let document = cmark_parser_finish(parser)
        var next = document?.pointee.first_child
        while let node = next {
            body(SyntaxNode(node))
            next = node.pointee.next
        }
        cmark_node_free(document)
    }

    /// Calls `body` with each node that is complete, before its inline content is parsed.
    private func readBlocks(of text: UnsafeRawBufferPointer, _ body: (Node) -> Void) {
        for start in stride(from: 0, to: text.count, by: Self.batchSize) {
            let batch = UnsafeRawBufferPointer(rebasing: text[start..<min(start + Self.batchSize, text.count)])
            cmark_parser_feed(parser, batch.baseAddress, batch.count)
            // Later lines can still add to the last node, but not to any before it.
            while let node = parser.pointee.root.pointee.first_child, node != parser.pointee.root.pointee.last_child {
                body(node)
                cmark_node_free(node)
            }
        }
    }

    private func parseInlines(in node: Node, references: UnsafeMutablePointer<cmark_map>?) {
        let iterator = cmark_iter_new(node)
        while case let event = cmark_iter_next(iterator), event != CMARK_EVENT_DONE {
            if event == CMARK_EVENT_ENTER, let current = cmark_iter_get_node(iterator), containsInlines(current) {
                cmark_parse_inlines(parser, current, references, parser.pointee.options)
            }
        }
        cmark_iter_free(iterator)
        cmark_consolidate_text_nodes(node)
    }

    private func containsInlines(_ node: Node) -> Bool {
        switch SyntaxNode.Kind(of: node) {
        case .paragraph, .heading, .tableCell: true
        default: false
        }
    }
}
