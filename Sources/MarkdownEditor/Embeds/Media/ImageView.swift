import AppKit

/// TextKit puts an attachment's view in the window when its line comes into view and takes it out
/// when the line leaves, which is what tells this view when to hold its picture.
final class ImageView: NSView {
    private let picture: HeldPicture
    private var image: IOSurface? {
        didSet {
            layer?.contents = image
            onImageChange?()
        }
    }
    var hasImage: Bool { image != nil }
    var onImageChange: (() -> Void)?

    init(picture: HeldPicture, cornerRadius: CGFloat) {
        self.picture = picture
        super.init(frame: .zero)
        wantsLayer = true
        layer?.minificationFilter = .trilinear
        layer?.cornerRadius = cornerRadius
        layer?.masksToBounds = cornerRadius > 0
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.contents = image
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            image = nil
            picture.release(for: self)
        } else {
            holdPicture()
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        holdPicture()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        holdPicture()
    }

    override func viewDidEndLiveResize() {
        super.viewDidEndLiveResize()
        holdPicture()
    }

    private func holdPicture() {
        guard let window else { return }
        // While a window is being resized by hand, a picture that is there is not decoded again at
        // every width on the way.
        let width = inLiveResize && image != nil ? 0 : bounds.width * window.backingScaleFactor
        let held = picture.hold(for: self, width: width) { [weak self] in self?.image = $0 }
        if let held, held !== image {
            image = held
        }
    }
}
