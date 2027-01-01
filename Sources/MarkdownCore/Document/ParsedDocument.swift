import Foundation

/// A markdown document flattened into leaf blocks, in document order.
///
/// Every range is in UTF-16 code units so it can be used directly with `NSString` and TextKit.
/// Block ranges cover whole lines and never overlap.
public struct ParsedDocument: Sendable, Equatable {
    public internal(set) var blocks: [Block]
    /// Where the text defines link references. They decide how links anywhere in the text resolve,
    /// so a reparse of part of the text has to carry them along. `nil` when they cannot be tracked,
    /// which leaves only a full parse.
    var linkDefinitions: [NSRange]?
    /// Whether this stands in for a parse that a change called for and that was not allowed to
    /// run. It holds the blocks from before the change, moved along with the text, without those
    /// the change touched; what the change did to the rest only a full parse will tell.
    public internal(set) var isProvisional = false

    public init(blocks: [Block] = []) {
        self.blocks = blocks
    }

    init(blocks: [Block], linkDefinitions: [NSRange]?) {
        self.blocks = blocks
        self.linkDefinitions = linkDefinitions
    }
}

extension ParsedDocument {
    public func blocks(overlapping range: NSRange) -> ArraySlice<Block> {
        let first = firstBlockIndex(endingAfter: range.location)
        var end = first
        while end < blocks.count, blocks[end].range.location < range.upperBound {
            end += 1
        }
        return blocks[first..<end]
    }

    /// The union of every block that `range` touches, or `nil` when it touches none.
    public func rangeOfBlocks(intersecting range: NSRange) -> NSRange? {
        var index = firstBlockIndex(endingAfter: range.location)
        var union: NSRange?
        while index < blocks.count {
            let candidate = blocks[index].range
            let startsWithinSelection = candidate.location < range.upperBound
            let holdsCaret = range.length == 0 && candidate.location <= range.location
            guard startsWithinSelection || holdsCaret else { break }
            union = union.map { NSUnionRange($0, candidate) } ?? candidate
            index += 1
        }
        return union
    }

    package func firstBlockIndex(endingAfter location: Int) -> Int {
        blocks.partitioningIndex { $0.range.upperBound > location }
    }
}

extension ParsedDocument {
    /// The block that the empty line at the end of `text` is inside of, so that what is typed there
    /// becomes part of it, as with a code fence that was never closed. `text` is what this document
    /// describes, and ends with a line end.
    public func blockOpen(atEndOf text: NSString) -> Block? {
        guard let last = blocks.last,
              let start = blocks.last(where: \.beginsTopLevelNode)?.range.location
        else { return nil }
        // No other kind goes on past a blank line, which spares parsing to find that out.
        switch last.kind {
        case .codeBlock, .html: break
        default: return nil
        }
        // A blank line and then text: what only goes on until a blank line, as a paragraph or a
        // table does, does not get as far as the text.
        let probe = text.substring(from: start) + "\rx"
        guard let reached = MarkdownParser.parse(probe).blocks.last,
              reached.range.location == last.range.location - start,
              reached.range.upperBound == probe.utf16.count
        else { return nil }
        return last
    }
}
