import AppKit

extension DesignDefinition {
    static var editorial: DesignDefinition {
        DesignDefinition(
            defaults: DocumentStyle(
                design: .editorial, bodyFont: .family("Iowan Old Style"), headingFont: nil, codeFont: .system(.mono),
                textSize: 19, lineSpacing: 1.5, lineWidth: 66,
                plainTextFont: .system(.mono), plainTextSize: 14
            ),
            palette: DocumentStyle.Palette(
                page: EditorialColors.page.color,
                text: EditorialColors.ink.color,
                secondaryText: EditorialColors.muted.color,
                accent: EditorialColors.accent.color,
                separator: EditorialColors.hairline.color
            ),
            measures: editorialMeasures,
            values: editorialValues
        )
    }

    private static func editorialMeasures(_ style: DocumentStyle) -> PageMeasures {
        let size = CGFloat(style.textSize)
        return PageMeasures(
            style,
            body: TextStyle(
                style.bodyFont, size: size, lineHeight: size * style.lineSpacing, color: EditorialColors.ink.color,
                figures: .oldStyle
            ),
            preferredOutset: (3.8 * size).rounded(),
            margin: CGSize(width: 52, height: 60)
        )
    }

    private static func editorialValues(_ style: DocumentStyle) -> Theme.Values {
        let size = CGFloat(style.textSize)
        let lead = size * style.lineSpacing
        let bodyFont = style.bodyFont
        let headingFont = style.headingFont ?? bodyFont
        let page = EditorialColors.page.color
        let text = EditorialColors.ink.color
        let muted = EditorialColors.muted.color
        let cell = 0.86 * size

        let xHeight = bodyFont.font(ofSize: size).xHeight
        // Another heading face is evened out with the body, and code is matched to it.
        let headingSize = size * pow(xHeight / headingFont.font(ofSize: size).xHeight, 0.75)
        let codeSize = size * xHeight / style.codeFont.font(ofSize: size).xHeight
        let isSans = headingFont.isSans
        let headingWeight = headingFont.editorialHeadingWeight

        func heading(
            _ scale: CGFloat, weight: NSFont.Weight? = nil, isItalic: Bool = false,
            lineHeightMultiple: CGFloat, trackingMultiple: CGFloat = 0, isMuted: Bool = false
        ) -> TextStyle {
            let size = scale * headingSize
            return TextStyle(
                headingFont, size: size, weight: weight ?? headingWeight, isItalic: isItalic,
                lineHeight: lineHeightMultiple * size, tracking: trackingMultiple * size, color: isMuted ? muted : text,
                figures: .oldStyle
            )
        }

        return Theme.Values(
            syntax: muted,
            caret: EditorialColors.accent.color,
            selection: EditorialColors.selection.color,
            link: nil,
            linkUnderline: EditorialColors.accent.color,

            code: TextStyle(style.codeFont, size: 0.805 * codeSize, lineHeight: 1.6 * 0.805 * codeSize, color: text),
            source: TextStyle(style.codeFont, size: 0.85 * codeSize, lineHeight: 1.6 * 0.85 * codeSize, color: text),
            quote: TextStyle(
                bodyFont, size: 1.1 * size, isItalic: true, lineHeight: 1.056 * lead, color: text, figures: .oldStyle
            ),
            headings: [
                heading(2.986, lineHeightMultiple: 1.06, trackingMultiple: -0.018),
                heading(1.728, lineHeightMultiple: 1.18, trackingMultiple: -0.009),
                heading(1.2, isItalic: !isSans, lineHeightMultiple: 1.3),
                heading(1, weight: .bold, lineHeightMultiple: 1.4),
                heading(1, isItalic: true, lineHeightMultiple: 1.4),
                heading(0.9, isItalic: true, lineHeightMultiple: 1.4, isMuted: true),
            ],

            codeBox: Theme.Box(
                fill: EditorialColors.codeBox.color, border: EditorialColors.hairline.color, radius: 10,
                padding: CGSize(width: 26, height: 2.1 * 0.805 * codeSize)
            ),
            codeColors: EditorialColors.code,
            quoteBar: Theme.QuoteBar(
                color: EditorialColors.accent.color, width: 1, inset: 0.385 * size, indent: 1.65 * size
            ),
            list: Theme.List(
                indent: 1.5 * size,
                hangsOutsideColumn: true,
                bullet: .character,
                bulletColor: EditorialColors.accent.color,
                bulletGap: 0.62 * size,
                number: TextStyle(bodyFont, size: size, lineHeight: lead, color: muted, figures: .oldStyle),
                checkbox: Theme.List.Checkbox(
                    size: 0.86 * size, radius: 0.19 * size, border: (muted, 0.065 * size),
                    fill: EditorialColors.accent.color, check: page
                ),
                gap: 0.62 * size
            ),
            rule: .ornament(EditorialColors.accent.color),
            ruleHeight: lead,
            figure: FigureStyle(
                cornerRadius: 6,
                captionText: TextStyle(
                    bodyFont, size: 0.833 * size, isItalic: true, lineHeight: 1.4 * 0.833 * size, color: muted, figures: .oldStyle
                ),
                alignment: .center, gap: 0.85 * 0.833 * size, isBalanced: true
            ),
            metadata: MetadataStyle(bodyFont, size: size, lineHeight: lead, color: muted),
            table: TableStyle(
                cell: TextStyle(bodyFont, size: cell, lineHeight: 1.4 * cell, color: text, figures: .tabular),
                header: TextStyle(bodyFont, size: cell, isItalic: true, lineHeight: 1.4 * cell, color: muted, figures: .tabular),
                columnGap: 1.2 * cell,
                headerPadding: (0.6 * cell, 0.55 * cell),
                cellPadding: (0.52 * cell, 0.52 * cell),
                edgePadding: (0.18 * cell, 0.23 * cell),
                frame: (text, 1.5),
                headerLine: (EditorialColors.rule.color, 0.5),
                rowLine: (EditorialColors.hairline.color, 0.5)
            ),
            diagram: DiagramStyle(
                font: bodyFont, fontSize: 14.5, edgeLabelSize: 13.5, hasItalicEdgeLabels: true, cornerRadius: 6,
                colors: DiagramStyle.Colors(
                    page: EditorialColors.page,
                    text: EditorialColors.ink,
                    mutedText: EditorialColors.muted,
                    node: EditorialColors.tint,
                    nodeLine: EditorialColors.rule,
                    wire: EditorialColors.muted,
                    tint: EditorialColors.hairline,
                    tintLine: EditorialColors.accent,
                    decision: EditorialColors.tint,
                    series: EditorialColors.series
                )
            ),

            inlineCodeScale: 0.92 * codeSize / size,
            inlineCodeBox: {
                Theme.Box(
                    fill: EditorialColors.codeBox.color, border: EditorialColors.hairline.color, radius: 0.3 * $0,
                    padding: CGSize(width: 0.34 * $0, height: 0.12 * $0)
                )
            },
            margins: BlockMargins(
                paragraph: 0.72 * lead,
                listItem: 0.26 * lead,
                aboveHeadings: [2.1, 2.1, 1.4, 1.2, 1.2, 1.2].map { $0 * lead },
                belowHeadings: [0.72, 0.5, 0.4, 0.4, 0.4, 0.4].map { $0 * lead },
                quote: 1.375 * lead,
                embed: 1.35 * lead,
                rule: 1.6 * lead
            )
        )
    }
}

extension FontFace {
    /// The weight of the Editorial design's headings in this face.
    package var editorialHeadingWeight: NSFont.Weight { isSans ? .semibold : .regular }

    fileprivate var isSans: Bool {
        switch self {
        case .system(let design): design != .serif
        case .family: font(ofSize: 12).fontDescriptor.symbolicTraits.contains(.classSansSerif)
        }
    }
}
