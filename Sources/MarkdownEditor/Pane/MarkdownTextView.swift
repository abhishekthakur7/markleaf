import AppKit

/// A TextKit 2 text view that lets its owner take part in each of its layout passes.
final class MarkdownTextView: NSTextView {
    var willLayOut: (() -> Void)?
    var didLayOut: (() -> Void)?
    /// Runs what ends a live resize, during which the view may get another height.
    var endLiveResize: ((_ end: () -> Void) -> Void)?

    /// Called before AppKit scrolls a range into view, as the find bar does with each match it shows.
    var willScrollRangeToVisible: ((NSRange) -> Void)?
    /// Called after AppKit scrolled a range into view, or found that it was there already.
    var didScrollRangeToVisible: ((NSRange) -> Void)?

    var appearanceDidChange: (() -> Void)?
    /// Gets each click first, in the coordinates of the view, and returns whether it was for something
    /// other than the text.
    var takesClick: ((CGPoint) -> Bool)?

    override func mouseDown(with event: NSEvent) {
        guard takesClick?(convert(event.locationInWindow, from: nil)) != true else { return }
        super.mouseDown(with: event)
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        willScrollRangeToVisible?(range)
        super.scrollRangeToVisible(range)
        didScrollRangeToVisible?(range)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        appearanceDidChange?()
    }

    override func layout() {
        willLayOut?()
        super.layout()
        didLayOut?()
    }

    override func viewDidEndLiveResize() {
        let end = { super.viewDidEndLiveResize() }
        if let endLiveResize { endLiveResize(end) } else { end() }
    }
}
