import Foundation

/// Guesses how tall text set in one style is from how many characters wide it is alone.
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

extension NSString {
    /// How many characters wide the line at `line` is set as code, where a tab goes to the next stop.
    func columns(of line: NSRange) -> Int {
        var columns = 0
        var rest = line
        while case let tab = range(of: "\t", options: .literal, range: rest), tab.location != NSNotFound {
            columns += tab.location - rest.location
            columns += TextStyle.tabColumns - columns % TextStyle.tabColumns
            rest = NSRange(location: tab.upperBound, length: rest.upperBound - tab.upperBound)
        }
        return columns + rest.length
    }
}
