import AppKit

/// A file or folder in the margin: chevron, glyph and name, and a dot for unsaved changes.
final class MarginFileView: NSView {
    var press: () -> Void = {}
    var keep: () -> Void = {}

    private let chevron = NSImageView()
    private let glyph = NSImageView()
    /// A kept file's sheet is filled in lightly, under its outline.
    private let filling = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let dot = NSBox()
    private var file: MarginFile?
    private var colors: PageColors?
    private var isHovered = false

    private static let indentation: CGFloat = 16
    private static let chevronWidth: CGFloat = 14
    private static let glyphWidth: CGFloat = 16
    private static let gap: CGFloat = 7
    private static let dotSize: CGFloat = 6
    private static let dotGap: CGFloat = 8

    override var isFlipped: Bool { true }

    var hasKeyboardRing = false {
        didSet {
            layer?.borderWidth = hasKeyboardRing ? 1.5 : 0
            layer?.borderColor = colors.map { NSColor($0.accent).cgColor }
        }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        label.lineBreakMode = .byTruncatingMiddle
        label.cell?.truncatesLastVisibleLine = true
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        dot.boxType = .custom
        dot.borderWidth = 0
        dot.cornerRadius = Self.dotSize / 2
        for image in [chevron, filling, glyph] {
            image.imageAlignment = .alignCenter
            image.setAccessibilityElement(false)
        }
        [chevron, filling, glyph, label, dot].forEach(addSubview)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ file: MarginFile, font: NSFont, colors: PageColors) {
        self.file = file
        self.colors = colors
        isHovered = false
        let entry = file.entry

        var traits: NSFontDescriptor.SymbolicTraits = []
        if file.marks.isFront { traits.insert(.bold) }
        if file.marks.isPreview { traits.insert(.italic) }
        label.font = font.adding(traits)
        label.stringValue = entry.name

        chevron.image = entry.isFolder
            ? symbol(file.row.isExpanded ? "chevron.down" : "chevron.right", size: 8.5, weight: .medium)
            : nil
        let kind = FileGlyph(entry)
        glyph.image = symbol(kind.symbolName(), size: 12, weight: .light)
        filling.image = file.marks.isKept ? symbol(kind.symbolName(isKept: true), size: 12, weight: .light) : nil
        dot.isHidden = !file.marks.isUnsaved
        dot.fillColor = NSColor(colors.accent)
        toolTip = Workspace.toolTip(entry.name, isPreview: file.marks.isPreview)

        setAccessibilityLabel(entry.name)
        setAccessibilitySelected(file.marks.isFront)
        let states = [
            entry.isFolder ? (file.row.isExpanded ? "expanded" : "collapsed") : nil,
            file.marks.isPreview ? "preview" : nil,
            file.marks.isUnsaved ? "edited" : nil,
        ]
        setAccessibilityValue(states.compactMap(\.self).joined(separator: ", "))
        setAccessibilityCustomActions(entry.isFolder ? [] : [
            NSAccessibilityCustomAction(name: "Keep Open") { [weak self] in
                self?.keep()
                return true
            },
        ])
        colorRow()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let file else { return }
        var x = MarginMetrics.leading + CGFloat(file.row.depth) * Self.indentation
        chevron.frame = NSRect(x: x - 2, y: 0, width: Self.chevronWidth, height: bounds.height)
        x += Self.chevronWidth
        glyph.frame = NSRect(x: x, y: 0, width: Self.glyphWidth, height: bounds.height)
        filling.frame = glyph.frame
        x += Self.glyphWidth + Self.gap
        let dotRoom = file.marks.isUnsaved ? Self.dotGap + Self.dotSize : 0
        let available = max(bounds.width - x - MarginMetrics.trailing - dotRoom, 0)
        let size = label.cell?.cellSize ?? .zero
        label.frame = NSRect(
            x: x - 2, y: (bounds.height - size.height) / 2, width: min(ceil(size.width), available + 2), height: size.height
        )
        dot.frame = NSRect(
            x: label.frame.maxX + Self.dotGap - 2, y: (bounds.height - Self.dotSize) / 2,
            width: Self.dotSize, height: Self.dotSize
        )
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        colorRow()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        colorRow()
    }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }

    private func symbol(_ name: String, size: CGFloat, weight: NSFont.Weight) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: weight))
    }

    private func colorRow() {
        guard let file, let colors else { return }
        let text = NSColor(colors.text)
        let secondary = NSColor(colors.secondary)
        let marks = file.marks
        label.textColor = marks.isFront || marks.isKept || marks.isPreview || isHovered ? text : secondary
        glyph.contentTintColor = marks.isFront ? text : marks.isKept ? text.withAlphaComponent(0.8) : secondary
        filling.contentTintColor = text.withAlphaComponent(0.18)
        chevron.contentTintColor = isHovered ? NSColor(colors.accent) : secondary.withAlphaComponent(0.7)
    }
}
