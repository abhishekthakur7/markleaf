import AppKit

/// How a document looks: one of the app's designs, and the reader's choice of type within it.
public struct DocumentStyle: Equatable, Sendable, Codable {
    public enum Design: String, CaseIterable, Sendable, Codable {
        case native, editorial
    }

    public static let textSizes: ClosedRange<Double> = 12...28
    public static let lineSpacings: ClosedRange<Double> = 1.2...2.0
    public static let lineWidths: ClosedRange<Double> = 45...100

    public let design: Design
    public var bodyFont: FontFace
    /// `nil` sets headings in the body face.
    public var headingFont: FontFace?
    public var codeFont: FontFace
    /// The size of body text in points. Headings and code are sized from it.
    public var textSize: Double
    /// Line height as a multiple of the text size.
    public var lineSpacing: Double
    /// The longest line of body text, in characters of average width.
    public var lineWidth: Double
}

extension DocumentStyle {
    /// The design as it comes, before the reader changes anything.
    public init(design: Design) {
        self = design.definition.defaults
    }

    /// The colours the window around a document shares with it. Each follows light and dark by itself.
    public struct Palette {
        public let page: NSColor
        public let text: NSColor
        public let secondaryText: NSColor
        public let accent: NSColor
        public let separator: NSColor
    }

    public var palette: Palette { design.definition.palette }
}
