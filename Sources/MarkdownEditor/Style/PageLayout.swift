import Foundation

/// What of a style decides where the column of text is on a page. It is made apart from the rest of a
/// `Theme`, which takes far more fonts, as the margin is asked for at each step of a window resize.
struct PageMeasures {
    let body: TextStyle
    let columnWidth: CGFloat
    /// How far code, tables and pictures reach past the column on either side when there is room.
    let preferredOutset: CGFloat
    /// The least there is around the page.
    let margin: CGSize

    init(_ style: DocumentStyle, body: TextStyle, preferredOutset: CGFloat, margin: CGSize) {
        self.body = body
        columnWidth = (style.lineWidth * body.characterWidth).rounded()
        self.preferredOutset = preferredOutset
        self.margin = margin
    }
}

extension PageMeasures {
    init(for style: DocumentStyle, kind: DocumentKind = .markdown) {
        let rendered = style.design.definition.measures(style)
        switch kind {
        case .markdown:
            self = rendered
        case .plainText:
            body = TextStyle(plainTextOf: style)
            columnWidth = (CGFloat(DocumentStyle.plainTextColumns) * body.characterWidth).rounded(.up)
            preferredOutset = 0
            margin = rendered.margin
        }
    }
}

/// Where the column of text is on a page of some width.
struct PageLayout {
    private static let sourceInset = CGSize(width: 20, height: 24)
    /// Beside rendered text in a narrow page, each side is at most the width divided by this.
    private static let narrowSideDivisor: CGFloat = 12
    /// Keeps the text from having no width, or less, in a page next to none.
    private static let narrowestText: CGFloat = 40

    /// What is around the text container on each side.
    let inset: CGSize
    /// How far the column of text is from the sides of the page.
    let outset: CGFloat

    /// Markdown source uses the full width; other text is kept to a measure and centred.
    init(width: CGFloat, measures: PageMeasures, isSource: Bool) {
        var inset = Self.sourceInset
        var usedOutset: CGFloat = 0
        if !isSource {
            let side = min(measures.margin.width, (width / Self.narrowSideDivisor).rounded(.down))
            let widest = max(width - 2 * side, Self.narrowestText)
            usedOutset = measures.columnWidth + 2 * measures.preferredOutset <= widest ? measures.preferredOutset : 0
            inset.width = (width - min(measures.columnWidth + 2 * usedOutset, widest)) / 2
            inset.height = measures.margin.height
        }
        self.inset = inset
        self.outset = usedOutset
    }
}
