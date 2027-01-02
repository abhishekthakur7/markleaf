import AppKit
import MarkdownCore

/// Guesses how tall a line will be without rendering or laying it out. Over a whole document the
/// guesses add up to within a few percent of the real height.
@MainActor
struct HeightEstimate {
    private let theme: Theme
    private let embeds: EmbedStore
    private let source: TextHeightEstimate
    private let plain: TextHeightEstimate
    private let body: TextHeightEstimate
    private let quote: TextHeightEstimate
    private let code: TextHeightEstimate
    private let headings: [TextHeightEstimate]

    init(theme: Theme, embeds: EmbedStore) {
        self.theme = theme
        self.embeds = embeds
        source = TextHeightEstimate(theme.source)
        plain = TextHeightEstimate(theme.measures(of: .plainText).body)
        body = TextHeightEstimate(theme.body)
        quote = TextHeightEstimate(theme.text(of: .paragraph, isQuoted: true))
        code = TextHeightEstimate(theme.code)
        headings = theme.headings.map(TextHeightEstimate.init)
    }

    /// The lines in `range`, which has to begin and end where lines do, with their estimated heights.
    /// `width` is that of the page.
    func lines(
        in range: NSRange, of text: NSString, shownAs mode: EditorMode, parsedAs document: ParsedDocument,
        width: CGFloat, fit: PageFit
    ) -> [LineHeights.Line] {
        var place = LinePlace(range: NSRange(location: range.location, length: 0), of: text, parsedAs: document)
        let unrendered: TextHeightEstimate? = switch mode {
        case .read, .live: nil
        case .source: source
        case .plain: plain
        }
        return text.lines(in: range).map { line in
            // The last line fragment includes the empty line after a line end that ends the text.
            guard line.length > 0 else { return LineHeights.Line(length: 0, height: 0) }
            if let unrendered {
                let height = unrendered.height(of: text.columns(of: line), wide: text.wideCharacters(in: line), in: width)
                return LineHeights.Line(length: line.length, height: height)
            }
            place = place.moved(to: line)
            let wide = text.wideCharacters(in: line)
            let height = height(ofRenderedLineAt: place, wide: wide, width: width, fit: fit)
            return LineHeights.Line(length: line.length, height: height)
        }
    }

    private func height(ofRenderedLineAt place: LinePlace, wide: Int, width: CGFloat, fit: PageFit) -> CGFloat {
        let line = place.range
        guard let block = place.block else {
            // Without a look at the text, a line this short is taken to be blank or the marker of a quote.
            return line.length <= 4
                ? place.blankHeight(in: theme)
                : body.height(of: line.length, wide: wide, in: width - 2 * fit.outset)
        }
        return place.space(in: theme) + height(of: line, in: block, at: place, wide: wide, width: width, fit: fit)
    }

    private func height(
        of line: NSRange, in block: Block, at place: LinePlace, wide: Int, width: CGFloat, fit: PageFit
    ) -> CGFloat {
        if let height = embeds.estimatedHeight(of: block, beginsBlock: place.beginsBlock, in: theme, pageWidth: width) {
            return height
        }
        let nesting = Nesting(of: block, in: theme, fit: fit)
        let column = width - 2 * fit.outset - nesting.indent
        switch block.kind {
        case .paragraph:
            let hidden = nesting.hiddenSyntax.reduce(0) { $0 + $1.length }
            let visible = line.length * (block.range.length - hidden) / max(block.range.length, 1)
            return (block.quoteDepth > 0 ? quote : body).height(of: visible, wide: min(wide, visible), in: column)
        case .heading(let level):
            if place.isHiddenHeadingLine { return 0 }
            return headings[headingLevel: level].height(of: line.length, wide: wide, in: column)
        case .codeBlock(let content):
            let padding = theme.codeBox.padding
            guard NSLocationInRange(line.location, content.contentRange) else { return padding.height }
            let margins = nesting.boxMargins
            let room = width - margins.leading - margins.trailing - 2 * padding.width
            var height = code.height(of: place.codeColumns, wide: wide, in: room)
            // Without a fence at an edge of the box, the line of code there has the padding.
            if place.beginsBlock { height += theme.codeBoxPadding.top }
            if place.endsBlock { height += theme.codeBoxPadding.bottom }
            return height
        case .thematicBreak:
            return theme.ruleHeight
        case .table, .media, .html:
            return code.height(of: place.codeColumns, wide: wide, in: column)
        }
    }
}
