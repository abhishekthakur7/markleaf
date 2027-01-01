import AppKit

/// The app's icon: an M whose middle runs down to a point, on a tile.
///
/// The bundle's own icon is `Support/AppIcon.icon`, which the system fits to its appearance. This
/// drawing is for the Dock when the reader's choice differs from it. `Scripts/artwork.sh` compiles
/// this file by itself to write the mark into that document, so it uses nothing but AppKit.
enum AppIconArtwork {
    case light, dark, acidGreen

    /// Drawn afresh at whatever size it is shown.
    var image: NSImage {
        NSImage(size: NSSize(width: 512, height: 512), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            draw(in: context, side: rect.width)
            return true
        }
    }

    /// Fills a square of `side` at the origin of a context whose y axis points up.
    func draw(in context: CGContext, side: CGFloat) {
        let unit = side / Self.canvas
        context.saveGState()
        defer { context.restoreGState() }
        // The shapes are measured from the top left corner.
        context.translateBy(x: 0, y: side)
        context.scaleBy(x: unit, y: -unit)

        context.saveGState()
        // A shadow is measured in the context's own units whatever its scale, so the drawing's scale
        // is found from the context.
        let pixelsPerUnit = abs(context.ctm.d)
        context.setShadow(
            offset: CGSize(width: 0, height: -10 * pixelsPerUnit),
            blur: 22 * pixelsPerUnit,
            color: CGColor(gray: 0, alpha: 0.3)
        )
        context.addPath(CGPath(roundedRect: Self.tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
        context.setFillColor(tileColor)
        context.fillPath()
        context.restoreGState()

        context.addLines(between: Self.mark)
        context.closePath()
        context.setFillColor(markColor)
        context.fillPath()
    }

    static let canvas: CGFloat = 1024
    /// The tile leaves the margin that macOS gives every icon.
    static let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    static let mark = [
        CGPoint(x: 248, y: 280), CGPoint(x: 386, y: 280), CGPoint(x: 512, y: 474), CGPoint(x: 638, y: 280),
        CGPoint(x: 776, y: 280), CGPoint(x: 776, y: 562), CGPoint(x: 656, y: 562), CGPoint(x: 656, y: 482),
        CGPoint(x: 512, y: 784), CGPoint(x: 368, y: 482), CGPoint(x: 368, y: 562), CGPoint(x: 248, y: 562),
    ]

    private var tileColor: CGColor {
        switch self {
        case .light: CGColor(gray: 1, alpha: 1)
        case .dark: CGColor(gray: 0.07, alpha: 1)
        case .acidGreen: Self.acidGreenColor
        }
    }

    private var markColor: CGColor {
        switch self {
        case .light: CGColor(gray: 0.07, alpha: 1)
        case .dark: CGColor(gray: 1, alpha: 1)
        case .acidGreen: CGColor(srgbRed: 0.106, green: 0.129, blue: 0.063, alpha: 1)
        }
    }

    static let acidGreenColor = CGColor(srgbRed: 0.890, green: 0.933, blue: 0.290, alpha: 1)
}
