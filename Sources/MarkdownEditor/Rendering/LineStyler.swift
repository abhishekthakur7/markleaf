import AppKit
import MarkdownCore

/// How each line of a pane looks and how tall it is: the one place that keeps the theme, what is made
/// from it and the look of the embeds in step.
@MainActor
final class LineStyler {
    /// What stands in for embed blocks. The pane feeds it the content; its look is set from here.
    let embeds: EmbedStore
    private(set) var theme: Theme
    /// How far the column of text is from the sides of the page.
    var outset: CGFloat
    private var heightEstimate: HeightEstimate
    private let highlighter = CodeHighlighter()
    private var fencedLines = FencedLines()

    var style: DocumentStyle {
        get { theme.style }
        set {
            theme = Theme(newValue)
            heightEstimate = HeightEstimate(theme: theme, embeds: embeds)
            embeds.look = EmbedLook(theme: theme, isDark: isDark)
        }
    }

    var isDark: Bool {
        get { embeds.look.isDark }
        set { embeds.look = EmbedLook(theme: theme, isDark: newValue) }
    }

    init(style: DocumentStyle, isDark: Bool, youTube: YouTubeAccess) {
        let theme = Theme(style)
        self.theme = theme
        outset = theme.preferredOutset
        embeds = EmbedStore(look: EmbedLook(theme: theme, isDark: isDark), youTube: youTube)
        heightEstimate = HeightEstimate(theme: theme, embeds: embeds)
    }

    /// Call right after every change to the text. Returns where lines start that are to be shown as
    /// source in another way than before for what was changed above them, if there are any.
    func textDidChange(_ change: TextChange, in text: NSString) -> Int? {
        highlighter.textDidChange(change)
        return fencedLines.textDidChange(change, in: text)
    }

    /// What to display for the line at `range`.
    func paragraph(
        for range: NSRange, of text: NSString, parsedAs document: ParsedDocument, mode: EditorMode, reveal: SyntaxReveal
    ) -> StyledParagraph {
        if case .plain = mode {
            let line = NSAttributedString(string: text.substring(with: range), attributes: theme.plainAttributes)
            return StyledParagraph(attributedString: line, decoration: Decoration())
        }
        let place = LinePlace(range: range, of: text, parsedAs: mode == .source ? ParsedDocument() : document)
        let block = place.block
        let showsSyntax = mode != .source && block.map(reveal.includes) ?? false
        let embed = block.flatMap { showsSyntax ? nil : embeds.attachment(forBlockAt: $0.range.location) }
        let line = text.substring(with: range)
        // Only a line that would pass for a heading is asked about, which spares reading what is above others.
        let isFencedSource = mode == .source && line.hasPrefix("#")
            && fencedLines.contains(lineAt: range.location, in: text)
        let paragraph = ParagraphRenderer(theme: theme, outset: outset).render(ParagraphRenderer.Request(
            text: line,
            place: place,
            mode: mode,
            showsSyntax: showsSyntax,
            embed: embed,
            codeTokens: highlighter.tokens(in: range, of: block, text: text),
            isFencedSource: isFencedSource
        ))
        guard let block, block.quoteDepth > 0, !showsSyntax, isAboveHiddenLine(place, of: text) else { return paragraph }
        // A quote's bar ends at the last line that has any height, as if that were the last of the block.
        let rest = NSRange(location: range.location, length: block.range.upperBound - range.location)
        var decoration = paragraph.decoration
        decoration.quoteBars = LinePlace(range: rest, of: text, parsedAs: document).quoteBars(in: theme, outset: outset)
        return StyledParagraph(attributedString: paragraph.attributedString, decoration: decoration)
    }

    private func isAboveHiddenLine(_ place: LinePlace, of text: NSString) -> Bool {
        guard case .heading = place.block?.kind, !place.endsBlock else { return false }
        let next = text.lineRange(for: NSRange(location: place.range.upperBound, length: 0))
        return place.moved(to: next).isHiddenHeadingLine
    }

    /// What draws an element that `paragraph(for:of:parsedAs:mode:reveal:)` made.
    func layoutFragment(for element: NSTextElement) -> NSTextLayoutFragment {
        guard let paragraph = element as? StyledParagraph, !paragraph.decoration.isEmpty else {
            return NSTextLayoutFragment(textElement: element, range: element.elementRange)
        }
        return DecoratedLayoutFragment(
            textElement: element, range: element.elementRange, decoration: paragraph.decoration, theme: theme
        )
    }

    /// The lines in `range`, which has to begin and end where lines do, with their estimated heights on
    /// a page `width` wide.
    func estimatedLines(
        in range: NSRange, of text: NSString, parsedAs document: ParsedDocument, mode: EditorMode, width: CGFloat
    ) -> [LineHeights.Line] {
        heightEstimate.lines(in: range, of: text, shownAs: mode, parsedAs: document, width: width, outset: outset)
    }
}
