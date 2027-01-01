import Foundation

public struct Block: Sendable, Equatable {
    public internal(set) var kind: BlockKind
    public internal(set) var range: NSRange
    public let quoteDepth: Int
    /// Syntax that a rendered view hides: emphasis delimiters, heading markers, fences, link targets,
    /// backslashes that escape or break a line.
    public internal(set) var hiddenRanges: [NSRange]
    private var listFromStart: ListFromBlockStart?
    public internal(set) var spans: [InlineSpan]
    /// From where a heading's title starts, past markers and link definitions, to the end of the
    /// block: what of it is not hidden is the title. Empty when the heading has none, and `nil` for
    /// other blocks.
    public internal(set) var titleRange: NSRange?
    /// Whether this is a paragraph with all of its text inside one pair of emphasis marks.
    public internal(set) var isEmphasised = false
    /// Whether this block opens a node at the top level of the document, on that node's first line.
    /// Parsing can start afresh at such a block.
    var beginsTopLevelNode = false

    init(
        kind: BlockKind,
        range: NSRange,
        quoteDepth: Int,
        hiddenRanges: [NSRange],
        list: ListPlacement?,
        spans: [InlineSpan]
    ) {
        self.kind = kind
        self.range = range
        self.quoteDepth = quoteDepth
        self.hiddenRanges = hiddenRanges
        self.spans = spans
        self.list = list
    }

    /// How the block sits in the lists around it; `nil` outside of any. Reading it makes a copy;
    /// `isInList` does not.
    public internal(set) var list: ListPlacement? {
        get { listFromStart?.placement.moved(by: range.location) }
        set { listFromStart = newValue.map { ListFromBlockStart(placement: $0.moved(by: -range.location)) } }
    }

    public var isInList: Bool { listFromStart != nil }

    /// For each quote around the block, outermost first, the level of the list item the quote is in,
    /// or 0 outside of lists.
    public var quoteLevels: [Int] {
        let inLists = listFromStart?.placement.quoteLevels ?? []
        return Array(repeating: 0, count: quoteDepth - inLists.count) + inLists
    }
}

/// A placement with its positions measured from the start of the block. It stays the same when the
/// block moves, and all of a long document's blocks move on a keystroke.
private final class ListFromBlockStart: Sendable, Equatable {
    let placement: ListPlacement

    init(placement: ListPlacement) {
        self.placement = placement
    }

    static func == (first: ListFromBlockStart, second: ListFromBlockStart) -> Bool {
        first === second || first.placement == second.placement
    }
}

extension Block {
    /// Where a rendered view does not show the source as it is, with what it shows there: nothing
    /// for the hidden ranges, and the character of each reference. Sorted by where they start.
    public var replacements: [(range: NSRange, text: String)] {
        let references: [(range: NSRange, text: String)] = spans.compactMap { span in
            guard case .character(let character) = span.style else { return nil }
            return (span.range, character)
        }
        return (hiddenRanges.map { ($0, "") } + references).sorted { $0.range.location < $1.range.location }
    }

    func matches(_ other: Block, movedBy delta: Int) -> Bool {
        guard range == other.range.moved(by: delta),
              quoteDepth == other.quoteDepth,
              titleRange == other.titleRange?.moved(by: delta),
              beginsTopLevelNode == other.beginsTopLevelNode,
              isEmphasised == other.isEmphasised,
              hiddenRanges.count == other.hiddenRanges.count,
              spans.count == other.spans.count,
              listFromStart == other.listFromStart,
              kind.matches(other.kind, movedBy: delta)
        else { return false }
        for index in hiddenRanges.indices
        where hiddenRanges[index] != other.hiddenRanges[index].moved(by: delta) {
            return false
        }
        for index in spans.indices
        where spans[index].style != other.spans[index].style
            || spans[index].range != other.spans[index].range.moved(by: delta) {
            return false
        }
        return true
    }

    func moved(by delta: Int) -> Block {
        guard delta != 0 else { return self }
        var block = self
        block.range.location += delta
        block.titleRange?.location += delta
        if case .codeBlock(var code) = kind {
            code.contentRange.location += delta
            block.kind = .codeBlock(code)
        }
        for index in block.hiddenRanges.indices {
            block.hiddenRanges[index].location += delta
        }
        for index in block.spans.indices {
            block.spans[index].range.location += delta
        }
        return block
    }
}

private extension ListPlacement {
    func moved(by delta: Int) -> ListPlacement {
        var list = self
        for index in list.markers.indices {
            list.markers[index].range.location += delta
            list.markers[index].checkbox?.range.location += delta
        }
        for index in list.indentation.indices {
            list.indentation[index].location += delta
        }
        return list
    }
}

private extension BlockKind {
    func matches(_ other: BlockKind, movedBy delta: Int) -> Bool {
        if case .codeBlock(let mine) = self, case .codeBlock(let theirs) = other {
            return mine.language == theirs.language && mine.contentRange == theirs.contentRange.moved(by: delta)
                && mine.splitTabColumns == theirs.splitTabColumns
        }
        return self == other
    }
}
