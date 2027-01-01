import AppKit
import SwiftUI

/// A section's title in the margin, with a short rule before the current one.
final class MarginEntryView: NSView {
    var press: () -> Void = {}

    private let label = NSTextField(wrappingLabelWithString: "")
    private let rule = NSBox()
    private var isSubsection = false
    private var isCurrent = false
    private var isHovered = false
    private var textColor = NSColor.labelColor
    private var secondaryColor = NSColor.secondaryLabelColor

    /// What a label leaves free on each side of its text.
    private static let labelPadding: CGFloat = 2
    private static let edge: CGFloat = 20
    private static let trailing: CGFloat = 4
    private static let padding: CGFloat = 5

    private var textStart: CGFloat { Self.edge + (isSubsection ? 26 : 14) }

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        label.isSelectable = false
        rule.boxType = .custom
        rule.borderWidth = 0
        addSubview(label)
        addSubview(rule)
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

    func show(_ entry: MarginSections.Entry, font: NSFont, colors: PageColors) {
        setText(entry, font: font)
        isHovered = false
        textColor = NSColor(colors.text)
        secondaryColor = NSColor(colors.secondary)
        rule.fillColor = NSColor(colors.accent)
        setAccessibilityLabel(entry.item.title)
        needsLayout = true
    }

    func setCurrent(_ isCurrent: Bool, animated: Bool) {
        self.isCurrent = isCurrent
        setAccessibilitySelected(isCurrent)
        colorText()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.2 : 0
            (animated ? rule.animator() : rule).frame = ruleFrame
        }
    }

    /// How tall the row of `entry` is. This sets the view's text and nothing else.
    func height(of entry: MarginSections.Entry, font: NSFont, atWidth width: CGFloat) -> CGFloat {
        setText(entry, font: font)
        let bounds = NSRect(x: 0, y: 0, width: labelWidth(in: width), height: .greatestFiniteMagnitude)
        return ceil(label.cell?.cellSize(forBounds: bounds).height ?? 0) + 2 * Self.padding
    }

    override func layout() {
        super.layout()
        label.frame = NSRect(
            x: textStart - Self.labelPadding,
            y: Self.padding,
            width: labelWidth(in: bounds.width),
            height: bounds.height - 2 * Self.padding
        )
        rule.frame = ruleFrame
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        colorText()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        colorText()
    }

    override func accessibilityPerformPress() -> Bool {
        press()
        return true
    }

    private func setText(_ entry: MarginSections.Entry, font: NSFont) {
        isSubsection = entry.isSubsection
        let italic = isSubsection
            ? NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(.italic), size: font.pointSize)
            : nil
        label.font = italic ?? font
        label.stringValue = entry.item.title
    }

    private var ruleFrame: NSRect {
        NSRect(x: Self.edge + (isSubsection ? 12 : 0), y: 13, width: isCurrent ? 8 : 0, height: 1)
    }

    private func labelWidth(in width: CGFloat) -> CGFloat {
        max(width - textStart - Self.trailing + 2 * Self.labelPadding, 0)
    }

    private func colorText() {
        label.textColor = isCurrent || isHovered ? textColor : secondaryColor
    }
}
