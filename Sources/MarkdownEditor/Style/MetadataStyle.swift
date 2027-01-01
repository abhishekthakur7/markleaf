import AppKit
import CoreText

/// How the line under the title is set: in capitals, spaced out and upright.
struct MetadataStyle {
    let text: TextStyle
    let spaceAbove: CGFloat
    let spaceBelow: CGFloat
    private let hasSmallCapitals: Bool

    /// `size` and `lineHeight` are those of the body, which the line keeps so that nothing moves when
    /// its markdown shows.
    init(_ face: FontFace, size: CGFloat, lineHeight: CGFloat, color: NSColor) {
        hasSmallCapitals = face.hasSmallCapitals
        text = hasSmallCapitals
            ? TextStyle(
                face, size: size, lineHeight: lineHeight, tracking: 0.075 * size, color: color, figures: .smallCapitals
            )
            : TextStyle(
                face, size: 0.7 * size, lineHeight: lineHeight, tracking: 0.12 * (0.7 * size), color: color
            )
        spaceAbove = lineHeight
        spaceBelow = 1.7 * lineHeight
    }

    /// Puts capitals in a line whose face has none that are small, each in the place of one letter.
    func prepare(_ line: NSMutableAttributedString) {
        guard !hasSmallCapitals else { return }
        let capitals = line.string.map { letter in
            let capital = letter.uppercased()
            return capital.utf16.count == letter.utf16.count ? capital : String(letter)
        }
        line.replaceCharacters(in: NSRange(location: 0, length: line.length), with: capitals.joined())
    }
}

extension FontFace {
    fileprivate var hasSmallCapitals: Bool {
        let features = CTFontCopyFeatures(font(ofSize: 12)) as? [[CFString: Any]] ?? []
        return [kLowerCaseType, kUpperCaseType].allSatisfy { type in
            features.contains { $0[kCTFontFeatureTypeIdentifierKey] as? Int == type }
        }
    }
}
