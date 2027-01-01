import AppKit

extension DesignDefinition {
    static var native: DesignDefinition {
        DesignDefinition(
            defaults: DocumentStyle(
                design: .native, bodyFont: .system(.serif), headingFont: .system(.sans), codeFont: .system(.mono),
                textSize: 18, lineSpacing: 1.6, lineWidth: 82,
                plainTextFont: .system(.mono), plainTextSize: 14
            ),
            palette: DocumentStyle.Palette(
                page: NativeColors.page.color,
                text: NativeColors.text.color,
                secondaryText: NativeColors.secondaryText.color,
                accent: .controlAccentColor,
                separator: NativeColors.line.color
            ),
            measures: nativeMeasures,
            values: nativeValues
        )
    }

    private static func nativeMeasures(_ style: DocumentStyle) -> PageMeasures {
        let size = CGFloat(style.textSize)
        return PageMeasures(
            style,
            body: TextStyle(style.bodyFont, size: size, lineHeight: size * style.lineSpacing, color: NativeColors.text.color),
            preferredOutset: 0,
            margin: CGSize(width: 56, height: 40)
        )
    }

    private static func nativeValues(_ style: DocumentStyle) -> Theme.Values {
        let size = CGFloat(style.textSize)
        let lead = size * style.lineSpacing
        let bodyFont = style.bodyFont
        let headingFont = style.headingFont ?? bodyFont
        let text = NativeColors.text.color
        let muted = NativeColors.secondaryText.color
        let cell = 0.84 * size

        func heading(
            _ scale: CGFloat, _ weight: NSFont.Weight, lineHeightMultiple: CGFloat, trackingMultiple: CGFloat = 0,
            isMuted: Bool = false
        ) -> TextStyle {
            let size = scale * size
            return TextStyle(
                headingFont, size: size, weight: weight, lineHeight: lineHeightMultiple * size,
                tracking: trackingMultiple * size, color: isMuted ? muted : text
            )
        }

        return Theme.Values(
            syntax: NativeColors.syntax.color,
            caret: .controlAccentColor,
            selection: .selectedTextBackgroundColor,
            link: NativeColors.link.color,
            linkUnderline: NativeColors.linkUnderline.color,

            code: TextStyle(style.codeFont, size: 0.75 * size, lineHeight: 1.2 * size, color: text),
            source: TextStyle(style.codeFont, size: 0.78 * size, lineHeight: 1.25 * size, color: text),
            quote: TextStyle(bodyFont, size: size, lineHeight: lead, color: muted),
            headings: [
                heading(2.1, .bold, lineHeightMultiple: 1.14, trackingMultiple: -0.021),
                heading(1.44, .bold, lineHeightMultiple: 1.24, trackingMultiple: -0.015),
                heading(1.13, .semibold, lineHeightMultiple: 1.32, trackingMultiple: -0.008),
                heading(1, .semibold, lineHeightMultiple: 1.4),
                heading(0.9, .semibold, lineHeightMultiple: 1.4),
                heading(0.9, .semibold, lineHeightMultiple: 1.4, isMuted: true),
            ],

            codeBox: Theme.Box(
                fill: NativeColors.codeBox.color, border: nil, radius: 12,
                padding: CGSize(width: 1.5 * 0.75 * size, height: 1.35 * 0.75 * size)
            ),
            codeColors: NativeColors.code,
            quoteBar: Theme.QuoteBar(color: NativeColors.quoteBar.color, width: 3, inset: 0.2 * size, indent: 1.2 * size),
            list: Theme.List(
                indent: 1.5 * size,
                hangsOutsideColumn: false,
                bullet: .dot(diameter: 0.3 * size),
                bulletColor: muted,
                bulletGap: 0.7 * size,
                number: TextStyle(bodyFont, size: size, lineHeight: lead, color: muted, figures: .tabular),
                checkbox: Theme.List.Checkbox(
                    size: size, radius: 0.3 * size, border: (muted, 1.25), fill: .controlAccentColor, check: .white
                ),
                gap: 0.5 * size
            ),
            rule: .line(NativeColors.line.color),
            ruleHeight: 1.6 * size,
            figure: FigureStyle(
                cornerRadius: 12,
                captionText: TextStyle(bodyFont, size: 0.82 * size, lineHeight: 1.45 * 0.82 * size, color: muted),
                alignment: .natural, gap: 0.75 * 0.82 * size, isBalanced: false
            ),
            metadata: nil,
            table: TableStyle(
                cell: TextStyle(bodyFont, size: cell, lineHeight: 1.4 * cell, color: text, figures: .tabular),
                header: TextStyle(
                    bodyFont, size: 0.92 * cell, weight: .semibold, lineHeight: 1.4 * 0.92 * cell, color: muted, figures: .tabular
                ),
                columnGap: cell,
                headerPadding: (0.57 * cell, 0.57 * cell),
                cellPadding: (0.62 * cell, 0.62 * cell),
                edgePadding: (0, 0),
                frame: nil,
                headerLine: (NativeColors.line.color, 1),
                rowLine: (NativeColors.line.color, 1)
            ),
            diagram: DiagramStyle(
                font: .system(.sans), fontSize: 13, edgeLabelSize: 11.5, hasItalicEdgeLabels: false, cornerRadius: 10,
                colors: DiagramStyle.Colors(
                    page: NativeColors.page,
                    text: NativeColors.text,
                    mutedText: NativeColors.secondaryText,
                    node: NativeColors.node,
                    nodeLine: NativeColors.nodeLine,
                    wire: NativeColors.wire,
                    tint: NativeColors.tint,
                    tintLine: NativeColors.tintLine,
                    decision: NativeColors.tint,
                    series: NativeColors.series
                )
            ),

            inlineCodeScale: 0.84,
            inlineCodeBox: {
                Theme.Box(
                    fill: NativeColors.chip.color, border: nil, radius: 0.36 * $0,
                    padding: CGSize(width: 0.36 * $0, height: 0.12 * $0)
                )
            },
            margins: BlockMargins(
                paragraph: size,
                listItem: 0.36 * size,
                aboveHeadings: [2.52, 2.52, 1.92, 1.7, 1.6, 1.6].map { $0 * size },
                belowHeadings: [1.05, 0.72, 0.62, 0.55, 0.5, 0.5].map { $0 * size },
                quote: 1.4 * size,
                embed: 1.5 * size,
                rule: 2 * size
            )
        )
    }
}
