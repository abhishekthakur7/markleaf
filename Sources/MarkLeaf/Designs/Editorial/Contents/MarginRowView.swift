import AppKit

/// A row of a list in the margin, which looks different under the pointer.
class MarginRowView: NSView {
    private(set) var isHovered = false {
        didSet {
            if isHovered != oldValue {
                hoverChanged()
            }
        }
    }

    init() {
        super.init(frame: .zero)
        addTrackingArea(NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
            owner: self
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func hoverChanged() {}

    /// For a view that is to show another row.
    func forgetPointer() {
        isHovered = false
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        // Rows move under a pointer that stays, and from under it, with nothing entering or leaving.
        isHovered = window.map {
            // What can be seen of a view that does not clip reaches past its bounds.
            $0.isKeyWindow
                && bounds.intersection(visibleRect).contains(convert($0.mouseLocationOutsideOfEventStream, from: nil))
        } ?? false
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
    }
}
