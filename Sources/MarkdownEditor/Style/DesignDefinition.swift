/// All that one of the app's designs decides. Each design's folder makes its own.
struct DesignDefinition {
    /// The design as it comes, before the reader changes anything.
    let defaults: DocumentStyle
    let palette: DocumentStyle.Palette
    let measures: (DocumentStyle) -> PageMeasures
    let values: (DocumentStyle) -> Theme.Values
}

extension DocumentStyle.Design {
    var definition: DesignDefinition {
        switch self {
        case .native: .native
        case .editorial: .editorial
        }
    }
}
