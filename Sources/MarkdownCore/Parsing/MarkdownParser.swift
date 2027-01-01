import Foundation

public enum MarkdownParser {
    public static func parse(_ text: String) -> ParsedDocument {
        let lines = LineIndex(text)
        var builder = BlockBuilder(lines: lines)
        SyntaxNode.parse(lines.bytes) { builder.visitTopLevel($0) }
        return ParsedDocument(blocks: builder.blocks, linkDefinitions: builder.linkDefinitions)
    }

    /// How many lines the parser reads `text` as, counting an empty one after a final line end.
    public static func lineCount(of text: String) -> Int {
        var count = 1
        var previous: UInt8 = 0
        for byte in text.utf8 {
            if previous.endsLine(before: byte) {
                count += 1
            }
            previous = byte
        }
        return previous.endsLine(before: nil) ? count + 1 : count
    }
}
