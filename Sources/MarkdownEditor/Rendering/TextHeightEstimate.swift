import CoreGraphics

/// Guesses how tall text set in one style is from its length alone.
struct TextHeightEstimate {
    private let lineHeight: CGFloat
    private let characterWidth: CGFloat

    init(_ style: TextStyle) {
        lineHeight = style.lineHeight
        characterWidth = style.characterWidth
    }

    func height(of length: Int, in width: CGFloat) -> CGFloat {
        max((CGFloat(length) * characterWidth / max(width, 1)).rounded(.up), 1) * lineHeight
    }
}
