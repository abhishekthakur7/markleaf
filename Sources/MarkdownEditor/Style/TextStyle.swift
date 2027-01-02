import AppKit

enum Figures {
    case standard, oldStyle, tabular
    /// Old-style figures among capitals of the same height.
    case smallCapitals
}

/// How one kind of text is set.
struct TextStyle {
    let font: NSFont
    let strongFont: NSFont
    let color: NSColor
    let tracking: CGFloat
    /// From one line to the next.
    let lineHeight: CGFloat

    /// `lineHeight` and `tracking` are in points.
    init(
        _ face: FontFace, size: CGFloat, weight: NSFont.Weight = .regular, isItalic: Bool = false,
        lineHeight: CGFloat, tracking: CGFloat = 0, color: NSColor, figures: Figures = .standard
    ) {
        func font(_ weight: NSFont.Weight) -> NSFont {
            let font = face.font(ofSize: size, weight: weight).with(figures)
            return isItalic ? font.adding(.italic) : font
        }
        self.font = font(weight)
        strongFont = font(.bold)
        self.color = color
        self.tracking = tracking
        self.lineHeight = lineHeight
    }

    /// The one way that a text which is not markdown is set.
    init(plainTextOf style: DocumentStyle) {
        let size = CGFloat(style.plainTextSize)
        self.init(
            style.plainTextFont, size: size, lineHeight: 1.55 * size, color: style.palette.text, figures: .tabular
        )
    }

    var attributes: [NSAttributedString.Key: Any] {
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        if tracking != 0 {
            attributes[.kern] = tracking
        }
        return attributes
    }

    /// Sets the line height as a fixed line and spacing above it rather than as a taller line, which
    /// would make the caret as tall. TextKit leaves the spacing out above the first line of a document.
    func setLineHeight(of paragraph: NSMutableParagraphStyle) {
        let height = min(glyphHeight, lineHeight)
        paragraph.minimumLineHeight = height
        paragraph.maximumLineHeight = height
        paragraph.lineSpacing = lineHeight - height
    }

    /// How many characters apart the tab stops of code are, as far as CommonMark takes a tab to go.
    static let tabColumns = 4

    /// For a monospaced face. Puts the first stop `first` characters from where the text of the
    /// paragraph starts, fewer than `tabColumns` where part of a tab is used up, and one every
    /// `tabColumns` after it. It is called once the paragraph has its indents.
    func setTabStops(of paragraph: NSMutableParagraphStyle, first: Int = tabColumns) {
        let character = (" " as NSString).size(withAttributes: attributes).width
        // Stops are measured from the side of the text container, not from the indent. Those at the
        // default interval follow on from the last one given.
        paragraph.tabStops = [NSTextTab(textAlignment: .left, location: paragraph.headIndent + CGFloat(first) * character)]
        paragraph.defaultTabInterval = CGFloat(Self.tabColumns) * character
    }

    /// For text that is only drawn. A line's room beyond its glyphs goes above them, so such text is
    /// drawn `drop` higher to sit in the middle.
    func drawingAttributes(alignment: NSTextAlignment) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        var attributes = attributes
        attributes[.paragraphStyle] = paragraph
        return attributes
    }

    /// How much lower text is than in the middle of its line, because of where the spacing goes.
    var drop: CGFloat { (lineHeight - glyphHeight) / 2 }

    var glyphHeight: CGFloat { font.ascender - font.descender + font.leading }

    /// The average over ordinary text.
    var characterWidth: CGFloat {
        let sample = Self.sample as NSString
        return sample.size(withAttributes: [.font: font, .kern: tracking]).width / CGFloat(sample.length)
    }

    /// Of an ideograph, which a face without one takes from another that has.
    var wideCharacterWidth: CGFloat {
        ("国" as NSString).size(withAttributes: [.font: font, .kern: tracking]).width
    }

    private static let sample = """
        A weather station is a small project with a long tail. The hardware takes a weekend. Trusting the numbers \
        takes a season, because every sensor lies a little and each one lies in its own way.
        """
}

extension NSFont {
    var isItalic: Bool { fontDescriptor.symbolicTraits.contains(.italic) }

    /// The font in italic or upright. A face that lacks the one asked for stays as it is.
    func withItalic(_ italic: Bool) -> NSFont {
        if italic { return adding(.italic) }
        guard isItalic else { return self }
        let descriptor = fontDescriptor.withSymbolicTraits(fontDescriptor.symbolicTraits.subtracting(.italic))
        return NSFont(descriptor: descriptor, size: pointSize) ?? self
    }

    fileprivate func with(_ figures: Figures) -> NSFont {
        let features: [(type: Int, selector: Int)] = switch figures {
        case .standard: []
        case .oldStyle: [(kNumberCaseType, kLowerCaseNumbersSelector), (kNumberSpacingType, kProportionalNumbersSelector)]
        case .smallCapitals:
            [
                (kNumberCaseType, kLowerCaseNumbersSelector), (kNumberSpacingType, kProportionalNumbersSelector),
                (kLowerCaseType, kLowerCaseSmallCapsSelector), (kUpperCaseType, kUpperCaseSmallCapsSelector),
            ]
        case .tabular: [(kNumberCaseType, kUpperCaseNumbersSelector), (kNumberSpacingType, kMonospacedNumbersSelector)]
        }
        guard !features.isEmpty else { return self }
        let descriptor = fontDescriptor.addingAttributes([
            .featureSettings: features.map {
                [NSFontDescriptor.FeatureKey.typeIdentifier: $0.type, .selectorIdentifier: $0.selector]
            },
        ])
        return NSFont(descriptor: descriptor, size: pointSize) ?? self
    }
}
