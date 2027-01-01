import AppKit
import MarkdownCore

/// Everything that draws a document takes its look from here: a `DocumentStyle` worked out to fonts,
/// colours and distances in points. What differs between the designs is in `PageMeasures`, the palette
/// and `Values`, whose members read as the theme's own.
@dynamicMemberLookup
final class Theme {
    struct Box {
        let fill: NSColor
        let border: NSColor?
        let radius: CGFloat
        let padding: CGSize

        /// Fills `rect` and draws a hairline border just inside it. `outline` is for what takes the
        /// colours of the box but has another shape.
        func draw(in rect: CGRect, of context: CGContext, outline: ((CGRect) -> CGPath)? = nil) {
            let outline = outline ?? { rect in
                let radius = min(radius, rect.width / 2, rect.height / 2)
                return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
            }
            context.setFillColor(fill.cgColor)
            context.addPath(outline(rect))
            context.fillPath()
            if let border {
                context.setStrokeColor(border.cgColor)
                context.setLineWidth(0.5)
                context.addPath(outline(rect.insetBy(dx: 0.25, dy: 0.25)))
                context.strokePath()
            }
        }
    }

    struct InlineCode {
        let font: NSFont
        let box: Box
    }

    struct QuoteBar {
        let color: NSColor
        let width: CGFloat
        /// How much shorter than the quote it is at either end.
        let inset: CGFloat
        /// From the bar to the text.
        let indent: CGFloat
    }

    /// How the markers of list items are set, right-aligned at some distance before the text.
    struct List {
        enum Bullet {
            case dot(diameter: CGFloat)
            case character
        }

        struct Checkbox {
            let size: CGFloat
            let radius: CGFloat
            let border: (color: NSColor, width: CGFloat)
            /// What a checked one is filled with.
            let fill: NSColor
            let check: NSColor
        }

        /// From the text of an item to that of an item nested in it.
        let indent: CGFloat
        /// Whether items that are not nested have their text in line with that of paragraphs, given room
        /// for the markers beside the column.
        let hangsOutsideColumn: Bool
        let bullet: Bullet
        let bulletColor: NSColor
        let bulletGap: CGFloat
        let number: TextStyle
        let checkbox: Checkbox
        /// Between a number or checkbox and the text.
        let gap: CGFloat
    }

    enum Rule {
        case line(NSColor)
        case ornament(NSColor)
    }

    /// What each design sets for itself.
    struct Values {
        let syntax: NSColor
        let caret: NSColor
        let selection: NSColor
        /// `nil` leaves links in the colour of the text around them.
        let link: NSColor?
        let linkUnderline: NSColor

        let code: TextStyle
        let source: TextStyle
        let quote: TextStyle
        let headings: [TextStyle]

        let codeBox: Box
        let codeColors: CodeColors
        let quoteBar: QuoteBar
        let list: List
        let rule: Rule
        let ruleHeight: CGFloat
        let figure: FigureStyle
        /// `nil` leaves the line under the title as ordinary text.
        let metadata: MetadataStyle?
        let table: TableStyle
        let diagram: DiagramStyle

        let inlineCodeScale: CGFloat
        let inlineCodeBox: (_ textSize: CGFloat) -> Box
        let margins: BlockMargins
    }

    let style: DocumentStyle
    /// Hidden syntax stays in the text so offsets never change; it is drawn too small to see.
    let hidden = NSFont.systemFont(ofSize: 0.01)
    let measures: PageMeasures
    private let palette: DocumentStyle.Palette
    private let values: Values
    /// By size.
    private var inlineCodes: [CGFloat: InlineCode] = [:]

    init(_ style: DocumentStyle) {
        self.style = style
        measures = PageMeasures(for: style)
        palette = style.palette
        values = style.design.definition.values(style)
    }

    subscript<Value>(dynamicMember member: KeyPath<Values, Value>) -> Value { values[keyPath: member] }

    private lazy var plainMeasures = PageMeasures(for: style, kind: .plainText)

    /// All there is to how a line of plain text looks.
    private(set) lazy var plainAttributes: [NSAttributedString.Key: Any] = {
        let text = plainMeasures.body
        let paragraph = NSMutableParagraphStyle()
        text.setLineHeight(of: paragraph)
        text.setTabStops(of: paragraph)
        var attributes = text.attributes
        attributes[.paragraphStyle] = paragraph
        attributes[.ligature] = 0
        return attributes
    }()

    func measures(of kind: DocumentKind) -> PageMeasures {
        kind == .plainText ? plainMeasures : measures
    }

    var body: TextStyle { measures.body }
    var columnWidth: CGFloat { measures.columnWidth }
    var preferredOutset: CGFloat { measures.preferredOutset }
    var page: NSColor { palette.page }
    var secondaryText: NSColor { palette.secondaryText }

    func inlineCode(in text: TextStyle) -> InlineCode {
        let size = text.font.pointSize * values.inlineCodeScale
        if let made = inlineCodes[size] { return made }
        let code = InlineCode(font: style.codeFont.font(ofSize: size), box: values.inlineCodeBox(size))
        inlineCodes[size] = code
        return code
    }

    /// The text of a block when it is shown as text.
    func text(of block: Block) -> TextStyle {
        text(of: block.kind, isQuoted: block.quoteDepth > 0)
    }

    func text(of kind: BlockKind, isQuoted: Bool) -> TextStyle {
        switch kind {
        case .heading(let level): values.headings[headingLevel: level]
        case .codeBlock, .table, .media, .html: values.code
        case .paragraph, .thematicBreak: isQuoted ? values.quote : measures.body
        }
    }

    func gap(
        after previous: Block, before next: Block, quotesShared: Int, underTitle: BlockSpacing.UnderTitle? = nil
    ) -> CGFloat {
        BlockSpacing(theme: self).gap(after: previous, before: next, quotesShared: quotesShared, underTitle: underTitle)
    }

    var paragraphGap: CGFloat { values.margins.paragraph }

    /// What a code box has above its first line of code and below its last, which is set lower than the
    /// middle of its line.
    var codeBoxPadding: (top: CGFloat, bottom: CGFloat) {
        (values.codeBox.padding.height - values.code.drop, values.codeBox.padding.height + values.code.drop)
    }
}

extension Array {
    /// The entry for headings of `level`, from a list that has one for each level from the first.
    subscript(headingLevel level: Int) -> Element { self[Swift.min(Swift.max(level, 1), count) - 1] }
}
