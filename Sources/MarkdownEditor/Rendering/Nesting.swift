import Foundation
import MarkdownCore

/// How rendered text fits the width of the page, which is part of how each line of it is rendered.
struct PageFit: Equatable {
    /// How many ems of the column are left to text however deeply it is nested.
    private static let narrowestText: CGFloat = 6

    /// How far the column of text is from the sides of the page.
    var outset: CGFloat
    /// The most that quotes and lists put anything in from the side of the column.
    var deepestIndent: CGFloat = .greatestFiniteMagnitude

    init(outset: CGFloat) {
        self.outset = outset
    }

    /// The indent goes by whole steps of a list, so that resizing seldom changes it.
    init(outset: CGFloat, column: CGFloat, theme: Theme) {
        self.outset = outset
        let room = column - Self.narrowestText * theme.body.font.pointSize
        deepestIndent = max((room / theme.list.indent).rounded(.down), 0) * theme.list.indent
    }
}

/// Where the quotes and list items around a block put it. Distances are from the side of the column.
struct Nesting {
    let list: ListPlacement?
    private let quoteLevels: [Int]
    private let blockSyntax: [NSRange]
    private let theme: Theme
    private let fit: PageFit
    private let hangsOutsideColumn: Bool

    init(of block: Block, in theme: Theme, fit: PageFit) {
        list = block.list
        quoteLevels = block.quoteLevels
        blockSyntax = block.hiddenRanges
        self.theme = theme
        self.fit = fit
        // Beside a quote's bar there is no room for markers either.
        hangsOutsideColumn = theme.list.hangsOutsideColumn && fit.outset > 0 && quoteLevels.first != 0
    }

    var isNested: Bool { list != nil || !quoteLevels.isEmpty }

    /// The syntax that only nests the block: the markers of list items and the indentation.
    var nestingSyntax: [NSRange] { (list?.markers.map(\.range) ?? []) + (list?.indentation ?? []) }

    /// All of the block that a rendered view hides.
    var hiddenSyntax: [NSRange] { blockSyntax + nestingSyntax }

    /// How far a box around the block is from either side of the page. One that is not nested spans it.
    var boxMargins: (leading: CGFloat, trailing: CGFloat) {
        isNested ? (fit.outset + indent, fit.outset) : (0, 0)
    }

    /// Where the text of the block starts.
    var indent: CGFloat { indent(atLevel: list?.level ?? 0, quotes: quoteLevels.count) }

    /// Where the bar of each quote is, outermost first.
    var quoteBars: [CGFloat] {
        quoteLevels.indices.map { indent(atLevel: quoteLevels[$0], quotes: $0) }
    }

    /// Where the text starts in the item at `level` that the block is in.
    func indent(ofItemAt level: Int) -> CGFloat {
        indent(atLevel: level, quotes: quoteLevels.count { $0 < level })
    }

    private func indent(atLevel level: Int, quotes: Int) -> CGFloat {
        let steps = hangsOutsideColumn ? max(level - 1, 0) : level
        return min(CGFloat(steps) * theme.list.indent + CGFloat(quotes) * theme.quoteBar.indent, fit.deepestIndent)
    }
}

extension Block {
    /// How many of the quotes around this block do not begin with it: those of an item that it
    /// opens do.
    var quotesBegunAbove: Int {
        let firstNewItem = list?.markers.first?.level ?? .max
        return quoteLevels.prefix { $0 < firstNewItem }.count
    }

    /// How many of the quotes around this block began before it, around `previous`.
    func quotesShared(withPrevious previous: Block) -> Int {
        guard quoteDepth > 0, previous.quoteDepth > 0 else { return 0 }
        let firstNewItem = list?.markers.first?.level ?? .max
        return zip(quoteLevels, previous.quoteLevels)
            .prefix { $0 == $1 && $0 < firstNewItem }
            .count
    }
}
