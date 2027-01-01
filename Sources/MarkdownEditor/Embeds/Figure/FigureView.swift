import AppKit

/// Has a view for the caption, and with it a bitmap, only while it is in the window.
final class FigureView: NSView {
    typealias Parts = (picture: CGRect, caption: CGRect?)

    private let picture: NSView
    private var caption: Caption?
    private let parts: (CGFloat) -> Parts
    private var captionView: CaptionView?
    /// The text view that asked for this one, and whether it could be edited then.
    weak var host: NSView?
    var isForEditing = false

    init(picture: NSView, caption: Caption?, label: String, parts: @escaping (CGFloat) -> Parts) {
        self.picture = picture
        self.caption = caption
        self.parts = parts
        super.init(frame: .zero)
        addSubview(picture)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(label)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    var isPlaying: Bool { (picture as? PosterView)?.isPlaying == true }

    func stop() {
        (picture as? PosterView)?.stop()
    }

    /// Takes on another look while what is in it goes on.
    func restyle(caption: Caption?, theme: Theme) {
        self.caption = caption
        (picture as? PosterView)?.restyle(theme)
        makeCaptionView()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        makeCaptionView()
    }

    private func makeCaptionView() {
        captionView?.removeFromSuperview()
        captionView = window == nil ? nil : caption.map(CaptionView.init)
        captionView.map(addSubview)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let parts = parts(bounds.width)
        picture.frame = parts.picture
        captionView?.frame = parts.caption ?? .zero
    }
}

private final class CaptionView: NSView {
    private let caption: Caption

    init(_ caption: Caption) {
        self.caption = caption
        super.init(frame: .zero)
        // The tails of the last line can reach below it.
        clipsToBounds = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        caption.draw(in: bounds)
    }
}
