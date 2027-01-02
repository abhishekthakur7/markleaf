import AppKit

/// A TextKit 2 text view that lets its owner take part in each of its layout passes.
final class MarkdownTextView: NSTextView {
    var willLayOut: (() -> Void)?
    var didLayOut: (() -> Void)?
    /// Runs what ends a live resize, during which the view may get another height.
    var endLiveResize: ((_ end: () -> Void) -> Void)?

    /// Called before the finder scrolls to a match, whether in its bar or stepping without it.
    var willShowMatch: ((NSRange) -> Void)?
    /// Called after AppKit scrolled a range into view, or found that it was there already.
    var didScrollRangeToVisible: ((NSRange) -> Void)?

    var appearanceDidChange: (() -> Void)?
    /// Scrolls a page towards the end of the text, or towards its start.
    var scrollByPage: ((_ forward: Bool) -> Void)?
    /// Does the same and takes the caret along, or with `extending` the end of the selection that moves.
    var moveByPage: ((_ forward: Bool, _ extending: Bool) -> Void)?
    /// Gets each click first, in the coordinates of the view, and returns whether it was for something
    /// other than the text.
    var takesClick: ((CGPoint) -> Bool)?
    /// Set while a command of the Find menu runs, which is how the finder steps with its bar closed.
    private var isFinding = false

    override func mouseDown(with event: NSEvent) {
        guard takesClick?(convert(event.locationInWindow, from: nil)) != true else { return }
        super.mouseDown(with: event)
    }

    // AppKit pages by the whole height of the clip view, of which a toolbar and the fade cover a part.
    override func scrollPageDown(_ sender: Any?) { scrollByPage?(true) }
    override func scrollPageUp(_ sender: Any?) { scrollByPage?(false) }

    // In TextKit 2, what AppKit does for these moves no caret, and extends a selection by only one line.
    // Where there is no caret, the first two only scroll.
    override func pageDown(_ sender: Any?) {
        if isEditable { moveByPage?(true, false) } else { scrollByPage?(true) }
    }

    override func pageUp(_ sender: Any?) {
        if isEditable { moveByPage?(false, false) } else { scrollByPage?(false) }
    }

    override func pageDownAndModifySelection(_ sender: Any?) {
        if isEditable { moveByPage?(true, true) } else { super.pageDownAndModifySelection(sender) }
    }

    override func pageUpAndModifySelection(_ sender: Any?) {
        if isEditable { moveByPage?(false, true) } else { super.pageUpAndModifySelection(sender) }
    }

    override func performTextFinderAction(_ sender: Any?) {
        isFinding = true
        defer { isFinding = false }
        super.performTextFinderAction(sender)
    }

    override func scrollRangeToVisible(_ range: NSRange) {
        // Typing scrolls to the caret, which is empty and never a match.
        if range.length > 0, isFinding || enclosingScrollView?.isFindBarVisible == true {
            willShowMatch?(range)
        }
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
