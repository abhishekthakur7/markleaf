import CoreGraphics
import MarkdownCore

/// The least distance to keep around each kind of block. Between two blocks, the larger one counts.
struct BlockMargins {
    let paragraph: CGFloat
    let listItem: CGFloat
    let aboveHeadings: [CGFloat]
    let belowHeadings: [CGFloat]
    let quote: CGFloat
    let embed: CGFloat
    let rule: CGFloat
}

/// How far apart a theme sets two blocks that follow each other.
struct BlockSpacing {
    /// Which of the two blocks is the line under the title, if either is. A design may set that line apart.
    enum UnderTitle {
        case previous, next
    }

    let theme: Theme

    /// The distance between the blocks, whether blank lines or nothing at all is between them.
    /// `quotesShared` is how many of the quotes around them go on from one to the other.
    func gap(after previous: Block, before next: Block, quotesShared: Int, underTitle: UnderTitle?) -> CGFloat {
        var ordinary: CGFloat { ordinaryGap(after: previous, before: next, quotesShared: quotesShared) }
        guard let underTitle, let metadata = theme.metadata else { return ordinary }
        switch underTitle {
        case .next:
            return metadata.spaceAbove + drop(of: previous) - metadata.text.drop
        case .previous:
            return max(metadata.spaceBelow + metadata.text.drop - drop(of: next), ordinary)
        }
    }

    /// How much lower what a block shows is than in the middle of its lines, which gaps make up for.
    func drop(of block: Block) -> CGFloat {
        switch block.kind {
        case .paragraph, .heading, .html: theme.text(of: block).drop
        case .codeBlock, .table, .media, .thematicBreak: 0
        }
    }

    private func ordinaryGap(after previous: Block, before next: Block, quotesShared: Int) -> CGFloat {
        let margins = theme.margins
        // Not so between two quotes next to each other, even inside a third.
        let isWithinQuote = quotesShared > 0 && min(previous.quoteDepth, next.quoteDepth) <= quotesShared
        let below = margin(
            of: previous, headings: margins.belowHeadings,
            paragraph: isInTightList(previous, next) ? margins.listItem : margins.paragraph, isWithinQuote: isWithinQuote
        )
        let above = margin(of: next, headings: margins.aboveHeadings, paragraph: 0, isWithinQuote: isWithinQuote)
        return max(max(below, above) + drop(of: previous) - drop(of: next), 1)
    }

    private func margin(of block: Block, headings: [CGFloat], paragraph: CGFloat, isWithinQuote: Bool) -> CGFloat {
        if block.quoteDepth > 0, !isWithinQuote { return theme.margins.quote }
        switch block.kind {
        case .heading(let level): return headings[headingLevel: level]
        case .paragraph, .html: return paragraph
        case .codeBlock, .table, .media: return theme.margins.embed
        case .thematicBreak: return theme.margins.rule
        }
    }

    /// Whether two blocks follow each other within a tight list, which has no blank lines.
    private func isInTightList(_ previous: Block, _ next: Block) -> Bool {
        guard previous.range.upperBound == next.range.location, let before = previous.list, let after = next.list else {
            return false
        }
        let opensNestedList = after.markers.first.map { $0.level > before.level } ?? false
        return opensNestedList ? before.isTight : after.isTight
    }
}
