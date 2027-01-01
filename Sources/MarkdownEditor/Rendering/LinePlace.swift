import AppKit
import MarkdownCore

/// A line of the text and where it is among the blocks of the document.
struct LinePlace {
    let range: NSRange
    private let blocks: [Block]
    /// The first block that ends after the start of the line.
    private let index: Int

    init(range: NSRange, in document: ParsedDocument) {
        self.init(range: range, blocks: document.blocks, index: document.firstBlockIndex(endingAfter: range.location))
    }

    private init(range: NSRange, blocks: [Block], index: Int) {
        self.range = range
        self.blocks = blocks
        self.index = index
    }

    /// The place of a line further down.
    func moved(to later: NSRange) -> LinePlace {
        var index = index
        while index < blocks.count, blocks[index].range.upperBound <= later.location {
            index += 1
        }
        return LinePlace(range: later, blocks: blocks, index: index)
    }

    var block: Block? { isInBlock ? blocks[index] : nil }

    var beginsBlock: Bool { isInBlock && range.location <= blocks[index].range.location }
    var endsBlock: Bool { isInBlock && range.upperBound >= blocks[index].range.upperBound }

    private var isInBlock: Bool { index < blocks.count && blocks[index].range.location <= range.location }

    /// The bars beside the line of the quotes it is in or, if it is between blocks, that go on across it.
    func quoteBars(in theme: Theme, outset: CGFloat) -> [Decoration.BarPart] {
        if let block {
            guard block.quoteDepth > 0 else { return [] }
            let fromAbove = beginsBlock ? quotesShared(atStartOf: index) : .max
            let goingOn = endsBlock ? quotesShared(atStartOf: index + 1) : .max
            return Nesting(of: block, in: theme, outset: outset).quoteBars.enumerated().map { quote, x in
                Decoration.BarPart(x: x, isTop: quote >= fromAbove, isBottom: quote >= goingOn)
            }
        }
        let shared = quotesShared(atStartOf: index)
        guard shared > 0 else { return [] }
        return Nesting(of: blocks[index], in: theme, outset: outset).quoteBars.prefix(shared).map {
            Decoration.BarPart(x: $0, isTop: false, isBottom: false)
        }
    }

    private func quotesShared(atStartOf index: Int) -> Int {
        guard index > 0, index < blocks.count else { return 0 }
        return blocks[index].quotesShared(withPrevious: blocks[index - 1])
    }

    /// What to keep free above the line. It is only needed where no blank line keeps the blocks apart.
    func space(in theme: Theme) -> CGFloat {
        guard beginsBlock, index > 0, blocks[index - 1].range.upperBound == blocks[index].range.location else { return 0 }
        return gap(in: theme)
    }

    /// How to set the line if it is the one under the title: the second block of the document, with
    /// nothing but emphasised text in it, after a first-level heading.
    func metadata(in theme: Theme) -> MetadataStyle? {
        isInBlock && isUnderTitle(index) ? theme.metadata : nil
    }

    private func isUnderTitle(_ index: Int) -> Bool {
        guard index == 1, blocks.count > 1, blocks[1].isEmphasised, blocks[1].isOutermost else { return false }
        return blocks[0].kind == .heading(level: 1) && blocks[0].isOutermost
    }

    /// The distance between the block before the line and the one at or after it.
    private func gap(in theme: Theme) -> CGFloat {
        let underTitle: BlockSpacing.UnderTitle? = isUnderTitle(index) ? .next : isUnderTitle(index - 1) ? .previous : nil
        return theme.gap(after: blocks[index - 1], before: blocks[index], underTitle: underTitle)
    }

    /// The height of the line if it is a blank one: the first after a block makes up the whole
    /// distance to the next.
    func blankHeight(in theme: Theme) -> CGFloat {
        guard index > 0, index < blocks.count, blocks[index - 1].range.upperBound == range.location else {
            return theme.paragraphGap
        }
        return gap(in: theme)
    }
}

extension ParsedDocument {
    /// `range` and the lines around it whose height depends on the blocks in it.
    func rangeWithSpacing(around range: NSRange) -> NSRange {
        var start = range.location
        var end = range.upperBound
        let first = LinePlace(range: NSRange(location: start, length: 0), in: self)
        if let previousEnd = first.endOfPreviousBlock {
            start = min(start, previousEnd)
        }
        let last = LinePlace(range: NSRange(location: end, length: 0), in: self)
        if last.beginsBlock, last.endOfPreviousBlock == end {
            end += 1
        }
        // What is before a block near the start decides whether it is the line under the title.
        for block in blocks.prefix(4) where block.isEmphasised && block.range.upperBound >= start {
            end = max(end, block.range.upperBound + 1)
        }
        return NSRange(location: start, length: end - start)
    }
}

extension Block {
    fileprivate var isOutermost: Bool { quoteDepth == 0 && !isInList }
}

extension LinePlace {
    fileprivate var endOfPreviousBlock: Int? { index > 0 ? blocks[index - 1].range.upperBound : nil }
}
