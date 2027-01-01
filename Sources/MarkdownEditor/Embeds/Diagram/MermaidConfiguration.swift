import Foundation

/// The colours and type of a diagram, as Mermaid takes them.
struct MermaidConfiguration: Hashable, Sendable {
    /// For `mermaid.initialize`. It holds all that tells one look of a diagram from another.
    let json: String

    init(_ look: EmbedLook) {
        let diagram = look.theme.diagram
        let colors = diagram.colors
        func css(_ shade: Shade) -> String { shade.css(dark: look.isDark) }
        let family = diagram.font.css
        let size = diagram.fontSize

        // At the design's own text size and line width: a diagram is drawn once and scaled to the reader's.
        let page = PageMeasures(for: DocumentStyle(design: look.theme.style.design))

        var variables: [String: Any] = [
            "darkMode": look.isDark,
            "background": css(colors.page),
            "fontFamily": family,
            "fontSize": "\(size)px",
            "primaryColor": css(colors.node),
            "primaryBorderColor": css(colors.nodeLine),
            "primaryTextColor": css(colors.text),
            "secondaryColor": css(colors.tint),
            "secondaryBorderColor": css(colors.tintLine),
            "secondaryTextColor": css(colors.text),
            "tertiaryColor": css(colors.page),
            "tertiaryBorderColor": css(colors.nodeLine),
            "tertiaryTextColor": css(colors.text),
            "lineColor": css(colors.wire),
            "textColor": css(colors.text),
            "titleColor": css(colors.text),
            "edgeLabelBackground": css(colors.page),
            "noteBkgColor": css(colors.tint),
            "noteBorderColor": css(colors.tintLine),
            "noteTextColor": css(colors.text),
            "pieStrokeColor": css(colors.page),
            "pieOuterStrokeWidth": "0px",
            "pieOpacity": "1",
            "pieSectionTextColor": css(colors.text),
            "taskTextColor": css(colors.text),
            "taskTextOutsideColor": css(colors.text),
            "gridColor": css(colors.nodeLine),
        ]
        for index in 0..<12 {
            variables["pie\(index + 1)"] = css(colors.series[index % colors.series.count])
        }
        let configuration: [String: Any] = [
            "theme": "base",
            "fontFamily": family,
            "fontSize": size,
            "themeVariables": variables,
            "themeCSS": """
                .node rect { rx: \(diagram.cornerRadius)px; ry: \(diagram.cornerRadius)px; }
                .node polygon { fill: \(css(colors.decision)); stroke: \(css(colors.tintLine)); }
                .edgeLabel, .edgeLabel p, .edgeLabel span { font-size: \(diagram.edgeLabelSize)px; font-style: \(diagram.hasItalicEdgeLabels ? "italic" : "normal"); color: \(css(colors.mutedText)); }
                """,
            "flowchart": ["nodeSpacing": 40, "rankSpacing": 34, "padding": 11],
            // Without it a Gantt chart is as wide as the hidden web page, and shrinks to fit the document.
            "gantt": ["useWidth": page.columnWidth + 2 * page.preferredOutset],
        ]
        let data = try? JSONSerialization.data(withJSONObject: configuration, options: .sortedKeys)
        json = data.map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}
