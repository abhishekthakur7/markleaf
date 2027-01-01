import AppKit

/// How a document looks: one of the app's designs, and the reader's choice of type within it.
public struct DocumentStyle: Equatable, Sendable, Codable {
    public enum Design: String, CaseIterable, Sendable, Codable {
        case native, editorial
    }

    public static let textSizes: ClosedRange<Double> = 12...28
    public static let lineSpacings: ClosedRange<Double> = 1.2...2.0
    public static let lineWidths: ClosedRange<Double> = 45...100
    public static let plainTextSizes: ClosedRange<Double> = 10...24
    /// The columns a line of plain text has before it wraps, on a page wide enough for them.
    public static let plainTextColumns = 80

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
    /// The one face and size of a file that is not Markdown, which is shown as it is written.
    public var plainTextFont: FontFace
    public var plainTextSize: Double
}

extension DocumentStyle {
    /// A style saved before plain text had a face of its own takes the design's.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        design = try values.decode(Design.self, forKey: .design)
        let defaults = design.definition.defaults
        bodyFont = try values.decode(FontFace.self, forKey: .bodyFont)
        headingFont = try values.decodeIfPresent(FontFace.self, forKey: .headingFont)
        codeFont = try values.decode(FontFace.self, forKey: .codeFont)
        textSize = try values.decode(Double.self, forKey: .textSize)
        lineSpacing = try values.decode(Double.self, forKey: .lineSpacing)
        lineWidth = try values.decode(Double.self, forKey: .lineWidth)
        plainTextFont = try values.decodeIfPresent(FontFace.self, forKey: .plainTextFont) ?? defaults.plainTextFont
        plainTextSize = try values.decodeIfPresent(Double.self, forKey: .plainTextSize) ?? defaults.plainTextSize
    }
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

    /// This style with everything that says how a document of `kind` is set taken from `other`, which
    /// has to be of the same design.
    public func taking(_ kind: DocumentKind, from other: DocumentStyle) -> DocumentStyle {
        var result = kind == .markdown ? other : self
        let plainText = kind == .markdown ? self : other
        result.plainTextFont = plainText.plainTextFont
        result.plainTextSize = plainText.plainTextSize
        return result
    }

    /// Whether a document of `kind` looks the same in both.
    func looks(like other: DocumentStyle, for kind: DocumentKind) -> Bool {
        design == other.design && self == taking(kind, from: other)
    }
}
