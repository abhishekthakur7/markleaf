import AppKit

/// Shows a view that is wider than this one, to be scrolled sideways, and fades out a side past which it
/// goes on. A gesture that starts off up or down, or about as much as sideways, is left to what encloses this.
final class SidewaysScrollView: NSScrollView {
    /// Where one was left, to be kept by what outlasts it.
    final class Place {
        fileprivate var x: CGFloat = 0
        /// One left at the far end stays there, however far that comes to be.
        fileprivate var isAtEnd = false
    }

    private static let fadeWidth: CGFloat = 28
    /// How far a gesture goes before its direction can be told. Its first sample alone can point anywhere.
    private static let tellingDistance: CGFloat = 8

    /// A mask rather than a colour laid over the sides, so that it suits any page.
    private let sideFade = CAGradientLayer()
    private let place: Place
    /// Until it has been put where it was left, where it stands says nothing.
    private var isArranging = true

    /// Of the gesture under way, once it can be told.
    private var isSideways: Bool?
    /// What it has sent until then, for whoever it turns out to be for.
    private var held: [NSEvent] = []
    private var travelled = CGSize.zero
    private var isLifted = true

    init(content: NSView, place: Place) {
        self.place = place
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

    /// Takes a frame and the size its content now has, and goes to where it was left, as near as they allow.
    func arrange(in frame: NSRect, contentSize: NSSize) {
        isArranging = true
        documentView?.setFrameSize(contentSize)
        self.frame = frame
        let end = max(contentSize.width - contentView.bounds.width, 0)
        contentView.scroll(to: NSPoint(x: place.isAtEnd ? end : min(place.x, end), y: 0))
        reflectScrolledClipView(contentView)
        isArranging = false
    }

    override func scrollWheel(with event: NSEvent) {
        let across = abs(event.scrollingDeltaX), down = abs(event.scrollingDeltaY)
        // A mouse wheel makes no gestures, so each of its steps is taken by itself.
        if event.phase.isEmpty, event.momentumPhase.isEmpty {
            pass(event, sideways: across > down)
            return
        }
        // Fingers that rested before they moved make one gesture of the two.
        let follows = event.phase.contains(.began) && held.last?.phase.contains(.mayBegin) == true
        // A gesture whose start was never seen is told from what has come of it, not from the one before.
        let startsAnew = event.phase.contains(.mayBegin) || event.phase.contains(.began) && !follows
        if startsAnew || isLifted && !event.phase.isEmpty {
            (isSideways, held, travelled) = (nil, [], .zero)
        }
        if !event.phase.isEmpty {
            isLifted = !event.phase.isDisjoint(with: [.ended, .cancelled])
        }
        if let isSideways {
            pass(event, sideways: isSideways)
            return
        }
        held.append(event)
        travelled.width += across
        travelled.height += down
        let isOver = !event.phase.isDisjoint(with: [.ended, .cancelled])
            || !event.momentumPhase.isDisjoint(with: [.ended, .cancelled])
        guard isOver || travelled.width + travelled.height >= Self.tellingDistance else { return }
        let sideways = travelled.width > travelled.height * 1.25
        isSideways = sideways
        for event in held {
            pass(event, sideways: sideways)
        }
        held = []
    }

    private func pass(_ event: NSEvent, sideways: Bool) {
        if sideways {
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
        if !isArranging {
            let end = max(content.frame.width - shown.width, 0)
            place.x = min(max(shown.minX, 0), end)
            place.isAtEnd = end > 0 && shown.minX >= end - 0.5
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sideFade.frame = bounds
        sideFade.locations = [0, fade(shown.minX), 1 - fade(content.frame.width - shown.maxX), 1].map { NSNumber(value: $0) }
        layer?.mask = sideFade
        CATransaction.commit()
    }
}
