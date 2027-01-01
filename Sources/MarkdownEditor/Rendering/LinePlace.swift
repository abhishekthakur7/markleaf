import AppKit
import MarkdownCore

/// A line of the text and where it is among the blocks of the document.
///
/// A line outside of every block that starts with `>` is an empty line of a quote, or one that defines
/// a link inside it.
struct LinePlace {
    let range: NSRange
    private let text: NSString
    private let blocks: [Block]
    /// The first block that ends after the start of the line.
    private let index: Int

    init(range: NSRange, of text: NSString, parsedAs document: ParsedDocument) {
        self.init(range: range, text: text, blocks: document.blocks, index: document.firstBlockIndex(endingAfter: range.location))
    }

    private init(range: NSRange, text: NSString, blocks: [Block], index: Int) {
        self.range = range
        self.text = text
        self.blocks = blocks
        self.index = index
    }

    /// The place of a line further down.
    func moved(to later: NSRange) -> LinePlace {
        var index = index
        while index < blocks.count, blocks[index].range.upperBound <= later.location {
            index += 1
        }
        return LinePlace(range: later, text: text, blocks: blocks, index: index)
    }

    var block: Block? { isInBlock ? blocks[index] : nil }

    var beginsBlock: Bool { isInBlock && range.location <= blocks[index].range.location }
    var endsBlock: Bool { isInBlock && range.upperBound >= blocks[index].range.upperBound }

    private var isInBlock: Bool { index < blocks.count && blocks[index].range.location <= range.location }

    /// Whether a rendered view has nothing to show on the line, which is one of a heading's past its first,
    /// such as the underline of a setext heading. Such a line takes no height there.
    var isHiddenHeadingLine: Bool {
        guard let block, case .heading = block.kind, !beginsBlock else { return false }
        return (range.location..<range.upperBound).allSatisfy { location in
            let unit = text.character(at: location)
            return unit == 0x20 || unit == 0x09 || unit.isLineEnd
                || block.hiddenRanges.contains { NSLocationInRange(location, $0) }
        }
    }

    /// How many characters wide the line is when set as code, where a tab goes to the next stop.
    var codeColumns: Int { text.columns(of: range) }

    /// Of a line of code where a quote or list item takes part of a tab, how many columns are left of it.
    var columnsLeftOfSplitTab: Int? {
        guard let block, case .codeBlock(let code) = block.kind else { return nil }
        return code.splitTabColumns[range.location - block.range.location]
    }

    /// Which way the text of the line's block runs, and so which side everything that nests it is on.
    /// A line outside of blocks goes the way of the block it shares a quote with.
    var isRightToLeft: Bool {
        if isInBlock { return isRightToLeft(blockAt: index) }
        return quoteNeighbour.map { isRightToLeft(blockAt: $0.index) } ?? false
    }

    /// A block with nothing of its own to tell which way it runs, such as an empty item, a picture or a
    /// rule, goes the way of the nearest one in its list or quote that has, looking above it first.
    private func isRightToLeft(blockAt index: Int) -> Bool {
        let block = blocks[index]
        if let own = block.ownDirection(in: text) { return own }
        guard block.followsAround(in: text) else { return false }
        return direction(around: index, step: -1) ?? direction(around: index, step: 1) ?? false
    }

    private func direction(around index: Int, step: Int) -> Bool? {
        let block = blocks[index]
        let level = block.list?.level
        var last = block
        for distance in 1...Block.directionReach {
            let next = index + step * distance
            guard blocks.indices.contains(next) else { break }
            let other = blocks[next]
            let (above, below) = step < 0 ? (other, last) : (last, other)
            // Neither the list nor the quote may end on the way.
            guard level == nil || other.isInList, other.quoteDepth >= block.quoteDepth,
                  quotes(block.quoteDepth, goingOnFrom: above.range.upperBound, to: below.range.location) == block.quoteDepth
            else { break }
            last = other
            // What is nested deeper than the block says nothing of the list it is in.
            if other.quoteDepth == block.quoteDepth, level.map({ (other.list?.level ?? 0) <= $0 }) ?? true,
               let direction = other.ownDirection(in: text) {
                return direction
            }
        }
        return nil
    }

    /// The bars beside the line of the quotes it is in.
    func quoteBars(in theme: Theme, outset: CGFloat) -> [Decoration.BarPart] {
        let depth = block?.quoteDepth ?? quoteMarkers(onLineAt: range.location)
        guard depth > 0 else { return [] }
        let places = block.map { Nesting(of: $0, in: theme, outset: outset).quoteBars }
            ?? barPlaces(outsideBlocks: depth, in: theme, outset: outset)
        let above = quotesSharedWithLineAbove
        let below = quotesSharedWithLineBelow
        return places.enumerated().map { quote, x in
            Decoration.BarPart(x: x, isTop: quote >= above, isBottom: quote >= below)
        }
    }

    private func barPlaces(outsideBlocks depth: Int, in theme: Theme, outset: CGFloat) -> [CGFloat] {
        var places = quoteNeighbour.map {
            Array(Nesting(of: blocks[$0.index], in: theme, outset: outset).quoteBars.prefix(min($0.shared, depth)))
        } ?? []
        // Quotes that no block is in are nested one just inside the other.
        while places.count < depth {
            places.append(places.last.map { $0 + theme.quoteBar.indent } ?? 0)
        }
        return places
    }

    /// How many of the line's quotes, outermost first, the line above it is in too.
    private var quotesSharedWithLineAbove: Int {
        if let block, !beginsBlock { return block.quoteDepth }
        guard range.location > 0 else { return 0 }
        if index > 0, blocks[index - 1].range.upperBound == range.location {
            return block?.quotesShared(withPrevious: blocks[index - 1]) ?? blocks[index - 1].quoteDepth
        }
        let above = text.paragraphRange(for: NSRange(location: range.location - 1, length: 0)).location
        return min(quoteMarkers(onLineAt: above), block?.quotesBegunAbove ?? .max)
    }

    private var quotesSharedWithLineBelow: Int {
        if let block, !endsBlock { return block.quoteDepth }
        guard range.upperBound < text.length else { return 0 }
        let next = block == nil ? index : index + 1
        if next < blocks.count, blocks[next].range.location <= range.upperBound {
            return block.map { blocks[next].quotesShared(withPrevious: $0) } ?? blocks[next].quotesBegunAbove
        }
        return quoteMarkers(onLineAt: range.upperBound)
    }

    /// For a line outside of blocks: the block, above or below it, that shares the most of its quotes.
    private var quoteNeighbour: (index: Int, shared: Int)? {
        guard quoteMarkers(onLineAt: range.location) > 0 else { return nil }
        var above: (index: Int, shared: Int)?
        if index > 0 {
            var shared = quoteMarkers(onLineAt: range.location)
            var start = range.location
            while shared > 0, start > blocks[index - 1].range.upperBound {
                start = text.paragraphRange(for: NSRange(location: start - 1, length: 0)).location
                if start >= blocks[index - 1].range.upperBound {
                    shared = min(shared, quoteMarkers(onLineAt: start))
                }
            }
            above = (index - 1, min(shared, blocks[index - 1].quoteDepth))
        }
        var below: (index: Int, shared: Int)?
        if index < blocks.count {
            let shared = quotes(
                quoteMarkers(onLineAt: range.location), goingOnFrom: range.upperBound, to: blocks[index].range.location
            )
            below = (index, min(shared, blocks[index].quotesBegunAbove))
        }
        let found = (below?.shared ?? 0) > (above?.shared ?? 0) ? below : above
        return (found?.shared ?? 0) > 0 ? found : nil
    }

    /// How many `>` the line at `location` starts with, blanks aside.
    private func quoteMarkers(onLineAt location: Int) -> Int {
        var count = 0
        var index = location
        while index < text.length {
            switch text.character(at: index) {
            case 0x3E: count += 1
            case 0x20, 0x09: break
            default: return count
            }
            index += 1
        }
        return count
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
        return theme.gap(
            after: blocks[index - 1], before: blocks[index], quotesShared: quotesSharedAcrossGap, underTitle: underTitle
        )
    }

    /// How many quotes, outermost first, go on from the block before the line to the one at or after it.
    private var quotesSharedAcrossGap: Int {
        quotes(
            blocks[index].quotesShared(withPrevious: blocks[index - 1]),
            goingOnFrom: blocks[index - 1].range.upperBound, to: blocks[index].range.location
        )
    }

    /// How many of `count` quotes, outermost first, go on through the lines from `start` up to `end`. A
    /// line with fewer markers ends the rest.
    private func quotes(_ count: Int, goingOnFrom start: Int, to end: Int) -> Int {
        var count = count
        var start = start
        while count > 0, start < end {
            count = min(count, quoteMarkers(onLineAt: start))
            start = text.paragraphRange(for: NSRange(location: start, length: 0)).upperBound
        }
        return count
    }

    /// The height of the line if it is a blank one: the first after a block makes up the whole
    /// distance to the next. Empty lines at the edge of a quote are part of the quote, not of that
    /// distance.
    func blankHeight(in theme: Theme) -> CGFloat {
        guard index > 0, index < blocks.count else { return theme.paragraphGap }
        let end = blocks[index - 1].range.upperBound
        let shared = quotesSharedAcrossGap
        guard quoteMarkers(onLineAt: range.location) <= shared else { return theme.paragraphGap }
        var start = range.location
        while start > end {
            let above = text.paragraphRange(for: NSRange(location: start - 1, length: 0)).location
            guard quoteMarkers(onLineAt: above) > shared else { break }
            start = above
        }
        return start == end ? gap(in: theme) : theme.paragraphGap
    }
}

extension ParsedDocument {
    /// `range` and the lines around it whose height or quote bars depend on what is in it.
    func rangeWithSpacing(around range: NSRange, of text: NSString) -> NSRange {
        var start = range.location
        var end = range.upperBound
        let first = LinePlace(range: NSRange(location: start, length: 0), of: text, parsedAs: self)
        if let previous = first.previousBlock {
            start = min(start, previous.range.upperBound)
            // A quote's bar ends according to what is on the line below it.
            if previous.quoteDepth > 0 {
                let last = NSRange(location: previous.range.upperBound - 1, length: 0)
                start = min(start, text.paragraphRange(for: last).location)
            }
        }
        // Any line up to the next block may make up the gap to it, and that block's first does where no
        // line is between.
        let next = firstBlockIndex(endingAfter: end)
        if next == blocks.count {
            end = text.length
        } else if blocks[next].range.location >= end {
            end = blocks[next].range.location + 1
        }
        // What is before a block near the start decides whether it is the line under the title.
        for block in blocks.prefix(4) where block.isEmphasised && block.range.upperBound >= start {
            end = max(end, block.range.upperBound + 1)
        }
        // What takes its direction from a block that changed is drawn again with it.
        let reach = Block.directionReach
        let above = blocks[..<firstBlockIndex(endingAfter: range.location)].suffix(reach).reversed()
        let held = next < blocks.count && blocks[next].range.location < range.upperBound ? 1 : 0
        let below = blocks[(next + held)...].prefix(reach)
        for side in [Array(above), Array(below)] {
            for block in side.prefix(while: { $0.quoteDepth > 0 || $0.isInList }) where block.followsAround(in: text) {
                start = min(start, block.range.location)
                end = max(end, block.range.upperBound)
            }
        }
        return NSRange(location: start, length: end - start)
    }
}

extension Block {
    fileprivate var isOutermost: Bool { quoteDepth == 0 && !isInList }

    /// How many blocks away one without a direction of its own looks for it. A bound, as every line of
    /// a long list of numbers would otherwise look through all of it.
    fileprivate static let directionReach = 32

    /// Whether the block goes the way of those around it in its list or quote.
    fileprivate func followsAround(in text: NSString) -> Bool {
        guard quoteDepth > 0 || isInList else { return false }
        switch kind {
        case .codeBlock, .table, .html: return false
        case .paragraph, .heading, .thematicBreak, .media: return ownDirection(in: text) == nil
        }
    }

    /// As natural writing direction has it, by the first strong character, but of what a rendered view
    /// shows, and for the block as a whole. Code always runs from the left.
    fileprivate func ownDirection(in text: NSString) -> Bool? {
        switch kind {
        case .codeBlock, .table, .media, .html: return nil
        case .paragraph, .heading, .thematicBreak: break
        }
        let markers = list?.markers.map(\.range) ?? []
        let hidden = (hiddenRanges + markers).sorted { $0.location < $1.location }
        var index = range.location
        for next in hidden + [NSRange(location: range.upperBound, length: 0)] {
            while index < min(next.location, text.length) {
                var value = UInt32(text.character(at: index))
                index += 1
                if UTF16.isLeadSurrogate(UInt16(value)), index < text.length, UTF16.isTrailSurrogate(text.character(at: index)) {
                    value = 0x10000 + (value - 0xD800) << 10 + UInt32(text.character(at: index)) - 0xDC00
                    index += 1
                }
                if let isRightToLeft = Unicode.Scalar(value)?.isStronglyRightToLeft { return isRightToLeft }
            }
            index = max(index, next.upperBound)
        }
        return nil
    }
}

extension Unicode.Scalar {
    /// `nil` for what has no direction of its own, as digits and punctuation do not.
    fileprivate var isStronglyRightToLeft: Bool? {
        switch value {
        case 0x200E: return false
        case 0x200F, 0x061C: return true
        default: break
        }
        switch properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .spacingMark: break
        default: return nil
        }
        // The blocks of Hebrew, Arabic and the other scripts written from the right.
        switch value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF, 0x10800...0x10FFF, 0x1E800...0x1EFFF: return true
        default: return false
        }
    }
}

extension LinePlace {
    fileprivate var previousBlock: Block? { index > 0 ? blocks[index - 1] : nil }
}
