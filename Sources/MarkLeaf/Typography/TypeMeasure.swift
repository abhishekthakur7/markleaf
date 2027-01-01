import MarkdownEditor
import SwiftUI

/// One of the measures of type that the reader adjusts.
struct TypeMeasure: Sendable {
    let name: String
    let keyPath: WritableKeyPath<DocumentStyle, Double> & Sendable
    let range: ClosedRange<Double>
    let step: Double
    let format: FloatingPointFormatStyle<Double>
    var unit: String?

    static let textSize = TypeMeasure(
        name: "Text size", keyPath: \.textSize, range: DocumentStyle.textSizes, step: 1,
        format: .number, unit: "pt"
    )
    static let plainTextSize = TypeMeasure(
        name: "Text size", keyPath: \.plainTextSize, range: DocumentStyle.plainTextSizes, step: 1,
        format: .number, unit: "pt"
    )
    static let lineSpacing = TypeMeasure(
        name: "Line spacing", keyPath: \.lineSpacing, range: DocumentStyle.lineSpacings, step: 0.05,
        format: .number.precision(.fractionLength(2))
    )
    static let lineWidth = TypeMeasure(
        name: "Line width", keyPath: \.lineWidth, range: DocumentStyle.lineWidths, step: 1,
        format: .number.precision(.fractionLength(0)), unit: "characters"
    )

    static func textSize(for kind: DocumentKind) -> TypeMeasure {
        switch kind {
        case .markdown: textSize
        case .plainText: plainTextSize
        }
    }

    func binding(in style: Binding<DocumentStyle>) -> Binding<Double> {
        style[dynamicMember: keyPath].rounded(to: step)
    }

    /// The measure as `style` has it, with its unit.
    func value(in style: DocumentStyle) -> String {
        let number = style[keyPath: keyPath].formatted(format)
        return unit.map { "\(number) \($0)" } ?? number
    }
}
