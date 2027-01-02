import AppKit

/// Shows a view that is wider than this one, to be scrolled sideways, and fades out a side past which it
/// goes on. A gesture that starts off up or down more than sideways is left to what encloses this.
final class SidewaysScrollView: NSScrollView {
    private static let fadeWidth: CGFloat = 28

    /// A mask rather than a colour laid over the sides, so that it suits any page.
    private let sideFade = CAGradientLayer()
    /// Of the gesture under way, once it has moved.
    private var isSideways: Bool?
    private var unmovedStart: NSEvent?

    init(content: NSView) {
        super.init(frame: .zero)
        documentView = content
        drawsBackground = false
        automaticallyAdjustsContentInsets = false
        hasHorizontalScroller = true
        scrollerStyle = .overlay
        verticalScrollElasticity = .none
        wantsLayer = true
        sideFade.colors = [NSColor.clear, .black, .black, .clear].map(\.cgColor)
        sideFade.startPoint = CGPoint(x: 0, y: 0.5)
        sideFade.endPoint = CGPoint(x: 1, y: 0.5)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    // One that takes room would not fit in the height the content has, and AppKit puts every scroll view
    // back to the preferred style when that changes.
    override var scrollerStyle: NSScroller.Style {
        get { super.scrollerStyle }
        set { super.scrollerStyle = .overlay }
    }

    override func scrollWheel(with event: NSEvent) {
        // A mouse wheel makes no gestures, so each of its steps is taken by itself.
        let isStep = event.phase.isEmpty && event.momentumPhase.isEmpty
        if isStep || event.phase.contains(.began) || event.phase.contains(.mayBegin) {
            isSideways = nil
            unmovedStart = nil
        }
        if isSideways == nil {
            let across = abs(event.scrollingDeltaX), down = abs(event.scrollingDeltaY)
            guard across > 0 || down > 0 else {
                // Whoever the gesture turns out to be for has to see it start.
                if event.phase.contains(.began) { unmovedStart = event }
                return
            }
            isSideways = across > down
            if let start = unmovedStart {
                unmovedStart = nil
                pass(start)
            }
        }
        pass(event)
    }

    private func pass(_ event: NSEvent) {
        if isSideways == true {
            super.scrollWheel(with: event)
        } else {
            nextResponder?.scrollWheel(with: event)
        }
    }

    override func reflectScrolledClipView(_ clipView: NSClipView) {
        super.reflectScrolledClipView(clipView)
        guard let content = documentView, bounds.width > 0 else { return }
        func fade(_ hidden: CGFloat) -> Double {
            Double(min(max(hidden, 0), Self.fadeWidth) / bounds.width)
        }
        let shown = clipView.bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sideFade.frame = bounds
        sideFade.locations = [0, fade(shown.minX), 1 - fade(content.frame.width - shown.maxX), 1].map { NSNumber(value: $0) }
        layer?.mask = sideFade
        CATransaction.commit()
    }
}
