import AppKit

/// A row of a sidebar list that takes a faint fill under the pointer, and passes that on to its cell.
final class HoverRowView: NSTableRowView {
    /// Draws the selection as an outline, which marks a file that is only being previewed.
    var isHollow = false {
        didSet {
            guard isHollow != oldValue else { return }
            needsLayout = true
            needsDisplay = true
        }
    }

    /// A source list draws its selection in a view of its own, which the outline does without.
    override func layout() {
        super.layout()
        for case let fill as NSVisualEffectView in subviews {
            fill.isHidden = isHollow
        }
    }

    private var isHovered = false {
        didSet {
            guard isHovered != oldValue else { return }
            tellCells()
            needsDisplay = true
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self
        ))
        // Scrolling moves rows under a pointer that stays, with nothing entering or leaving.
        isHovered = window.map { bounds.contains(convert($0.mouseLocationOutsideOfEventStream, from: nil)) } ?? false
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        tellCells()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        if !isHollow { super.drawSelection(in: dirtyRect) }
    }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if isHovered, !isSelected {
            NSColor.labelColor.withAlphaComponent(0.055).setFill()
            shape(inset: 0).fill()
        } else if isHollow, isSelected {
            NSColor.labelColor.withAlphaComponent(0.22).setStroke()
            shape(inset: 0.5).stroke()
        }
    }

    override var isSelected: Bool {
        didSet { needsDisplay = true }
    }

    private func shape(inset: CGFloat) -> NSBezierPath {
        // Where the system draws the selection of a source list.
        let margin: CGFloat = style == .sourceList ? 10 : 0
        return NSBezierPath(roundedRect: bounds.insetBy(dx: margin + inset, dy: inset), xRadius: 8, yRadius: 8)
    }

    private var style: NSTableView.Style {
        (superview as? NSTableView)?.effectiveStyle ?? .plain
    }

    private func tellCells() {
        for case let cell as HoverAware in subviews {
            cell.show(isHovered: isHovered)
        }
    }
}

/// A cell that looks different while the pointer is on its row.
protocol HoverAware: NSView {
    func show(isHovered: Bool)
}
