import Foundation

/// Guesses how tall text set in one style is from how many characters wide it is alone.
struct TextHeightEstimate {
    private let lineHeight: CGFloat
    private let characterWidth: CGFloat
    private let wideCharacterWidth: CGFloat

    init(_ style: TextStyle) {
        lineHeight = style.lineHeight
        characterWidth = style.characterWidth
        wideCharacterWidth = style.wideCharacterWidth
    }

    /// `wide` is how many of the `length` characters are full-width ones.
    func height(of length: Int, wide: Int = 0, in width: CGFloat) -> CGFloat {
        let text = CGFloat(length - wide) * characterWidth + CGFloat(wide) * wideCharacterWidth
        return max((text / max(width, 1)).rounded(.up), 1) * lineHeight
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

    /// How many characters of the line at `line` are about as wide as they are tall, as those of
    /// Chinese, Japanese and Korean are.
    func wideCharacters(in line: NSRange) -> Int {
        withUnsafeTemporaryAllocation(of: unichar.self, capacity: line.length) { units in
            guard let start = units.baseAddress else { return 0 }
            getCharacters(start, range: line)
            return units.count {
                switch $0 {
                case 0x1100...0x115F, 0x2E80...0xA4CF, 0xAC00...0xD7A3, 0xF900...0xFAFF, 0xFE30...0xFE4F, 0xFF00...0xFF60,
                     0xFFE0...0xFFE6: true
                // The first halves of the ideographs beyond the first plane.
                case 0xD840...0xD8BF: true
                default: false
                }
            }
        }
    }
}
