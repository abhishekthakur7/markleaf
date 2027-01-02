import AppKit

/// A list in the margin: a table with nothing of its own drawn, in a scroll view without a scroller whose
/// rows fade out at an edge they run past.
final class FadingScrollView: NSScrollView {
    private static let topFade: CGFloat = 22
    private static let bottomFade: CGFloat = 26
    private let fade = CAGradientLayer()
    /// Called when the list is given another height.
    var heightChanged: () -> Void = {}
    private var height: CGFloat = 0

    init(_ table: NSTableView) {
        super.init(frame: .zero)
        wantsLayer = true
        drawsBackground = false
        automaticallyAdjustsContentInsets = false
        table.headerView = nil
        table.style = .plain
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        documentView = table
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        if bounds.height != height {
            height = bounds.height
            heightChanged()
        }
        updateFade()
    }

    /// Scrolls as little as it takes for `row` to be clear of both fades. A list with no room for that
    /// has it below the upper one.
    func reveal(_ row: NSRect) {
        var visible = contentView.bounds
        visible.origin.y = min(max(visible.minY, row.maxY + Self.bottomFade - visible.height), row.minY - Self.topFade)
        // Which stops at the ends of the list, where nothing fades.
        contentView.scroll(to: contentView.constrainBoundsRect(visible).origin)
        reflectScrolledClipView(contentView)
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        updateFade()
    }

    private func updateFade() {
        let visible = contentView.bounds
        let above = visible.minY + contentInsets.top
        let below = (documentView?.frame.height ?? 0) + contentInsets.bottom - visible.maxY
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        // A mask costs a pass of its own, so there is none while all of the list shows.
        guard above > 2 || below > 2, bounds.height > 0 else {
            layer?.mask = nil
            return
        }
        let clear = NSColor.clear.cgColor
        let opaque = NSColor.black.cgColor
        fade.frame = bounds
        fade.colors = [above > 2 ? clear : opaque, opaque, opaque, below > 2 ? clear : opaque]
        fade.locations = [0, Self.topFade / bounds.height, 1 - Self.bottomFade / bounds.height, 1].map { NSNumber(value: $0) }
        fade.startPoint = CGPoint(x: 0.5, y: 0)
        fade.endPoint = CGPoint(x: 0.5, y: 1)
        layer?.mask = fade
    }
}
