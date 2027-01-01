/// What a design decides about its diagrams.
struct DiagramStyle {
    /// The design's colours in the parts they play in a diagram.
    struct Colors {
        let page, text, mutedText, node, nodeLine, wire, tint, tintLine, decision: Shade
        let series: [Shade]
    }

    let font: FontFace
    let fontSize: Double
    let edgeLabelSize: Double
    let hasItalicEdgeLabels: Bool
    let cornerRadius: Int
    let colors: Colors
}
