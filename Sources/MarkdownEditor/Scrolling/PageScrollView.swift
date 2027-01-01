import AppKit

/// A scroll view whose document runs under what lies at its top, a toolbar or the find bar, and can
/// fade into the background colour on the way there.
final class PageScrollView: NSScrollView {
    /// How far below what covers the top the document fades out.
    var topFadeHeight: CGFloat = 0 {
        didSet {
            scrollerInsets.top = topFadeHeight
            tile()
        }
    }

    let fade = TopFadeView()

    /// Called when `coveredInsets` come to be others.
    var coverDidChange: (() -> Void)?
    private var reportedCover = NSEdgeInsets()

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(fade, positioned: .above, relativeTo: contentView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// How far in from each side of the clip view the text is covered. The clip view has insets of its
    /// own, which also count rounded corners and change with where the view is.
    var coveredInsets: NSEdgeInsets {
        var covered = contentInsets
        if isFindBarVisible, let findBarView {
            covered.top = max(covered.top, findBarView.frame.maxY - contentView.frame.minY)
        }
        return covered
    }

    override var backgroundColor: NSColor {
        didSet { fade.color = backgroundColor }
    }

    /// AppKit also tiles when the find bar comes or goes.
    override func tile() {
        super.tile()
        // AppKit may put the find bar under what is already there.
        if let findBarView, let bar = subviews.firstIndex(of: findBarView),
           let own = subviews.firstIndex(of: fade), own > bar {
            addSubview(fade, positioned: .below, relativeTo: findBarView)
        }
        let covered = coveredInsets
        fade.isHidden = topFadeHeight == 0
        fade.solidHeight = covered.top
        fade.frame = NSRect(x: 0, y: 0, width: bounds.width, height: covered.top + topFadeHeight)
        // AppKit also sets the same insets again while it is still resizing the views.
        if !NSEdgeInsetsEqual(covered, reportedCover) {
            reportedCover = covered
            coverDidChange?()
        }
    }
}

/// `color`, solid for `solidHeight` from the top and fading out from there.
final class TopFadeView: NSView {
    var color = NSColor.clear {
        didSet { paint() }
    }
    var solidHeight: CGFloat = 0 {
        didSet { paint() }
    }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func makeBackingLayer() -> CALayer { CAGradientLayer() }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        paint()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func paint() {
        guard let gradient = layer as? CAGradientLayer, bounds.height > 0 else { return }
        effectiveAppearance.performAsCurrentDrawingAppearance {
            gradient.colors = [color.cgColor, color.cgColor, color.withAlphaComponent(0).cgColor]
        }
        gradient.locations = [0, NSNumber(value: Double(min(solidHeight / bounds.height, 1))), 1]
        // The layer's y axis points up.
        gradient.startPoint = CGPoint(x: 0.5, y: 1)
        gradient.endPoint = CGPoint(x: 0.5, y: 0)
    }
}
