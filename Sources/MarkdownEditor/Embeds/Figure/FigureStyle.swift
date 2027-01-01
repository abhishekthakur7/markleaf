import AppKit

/// How a picture and the text under it are set.
struct FigureStyle {
    let cornerRadius: CGFloat
    let captionText: TextStyle
    /// Of the caption, and also that of a picture too small to fill the figure.
    let alignment: NSTextAlignment
    /// Between the picture and the caption.
    let gap: CGFloat
    /// Whether lines of the caption are broken to be about equally long.
    let isBalanced: Bool
}
