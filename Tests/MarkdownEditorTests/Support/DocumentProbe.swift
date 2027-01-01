import AppKit
@testable import MarkdownEditor

/// What tests look at and do to a document in a window, which stays open for as long as this is held.
/// A view is only on screen while its window exists.
@MainActor
final class DocumentProbe {
    let controller: DocumentViewController
    let window: NSWindow
    private var scrollBarTakesRoom = false

    init(controller: DocumentViewController, window: NSWindow) {
        self.controller = controller
        self.window = window
    }

    private var primary: MarkdownPane { controller.primary }
    private var panes: [MarkdownPane] { [primary, controller.preview].compactMap { $0 } }

    // MARK: What is shown

    /// TextKit silently replaces its layout engine with the old one when it meets something it cannot
    /// handle, after which a text view has no layout manager of the new kind.
    var usesViewportLayout: Bool { panes.allSatisfy { $0.textView.textLayoutManager != nil } }

    /// Whether what is shown is final, rather than waiting for a background parse to correct it.
    var isSettled: Bool { !primary.document.isProvisional }

    /// The characters that are laid out for drawing: hidden syntax is left out, and an embed is one `U+FFFC`.
    var displayedText: String { displayedText(in: primary) }

    /// The lines of source that are drawn as headings.
    var strongSourceLines: [String] {
        let strong = Theme(controller.style).source.strongFont
        guard let layoutManager = primary.textView.textLayoutManager else { return [] }
        var result: [String] = []
        layoutManager.enumerateTextLayoutFragments(from: layoutManager.documentRange.location, options: [.ensuresLayout]) { fragment in
            if let line = (fragment.textElement as? NSTextParagraph)?.attributedString, line.length > 0,
               line.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == strong {
                result.append(line.string.trimmingCharacters(in: .newlines))
            }
            return true
        }
        return result
    }

    /// What the preview beside the source displays, if there is one.
    var previewText: String? { controller.preview.map(displayedText(in:)) }

    /// Where the checkboxes that have been laid out are drawn, in the coordinates of the window.
    var checkboxFrames: [CGRect] {
        let textView = primary.textView
        guard let layoutManager = textView.textLayoutManager else { return [] }
        var frames: [CGRect] = []
        layoutManager.enumerateTextLayoutFragments(from: layoutManager.documentRange.location, options: []) { fragment in
            let origin = CGPoint(
                x: textView.textContainerOrigin.x + fragment.layoutFragmentFrame.minX,
                y: textView.textContainerOrigin.y + fragment.layoutFragmentFrame.minY
            )
            frames += (fragment as? DecoratedLayoutFragment)?.checkboxes.map {
                textView.convert($0.frame.offsetBy(dx: origin.x, dy: origin.y), to: nil)
            } ?? []
            return true
        }
        return frames
    }

    /// The decoded picture that is being held for the file at `url`.
    func heldPicture(at url: URL) -> IOSurface? { ImageCache.shared.cachedImage(of: ImageCache.FileVersion(url)) }

    /// Lets go of every decoded picture that nothing else holds.
    func emptyPictureCache() {
        ImageCache.shared.removeAll()
    }

    // MARK: Where things are

    var viewportWidth: CGFloat { primary.viewport.openRect.width }
    var viewportHeight: CGFloat { primary.viewport.openRect.height }
    var scrollOffset: CGFloat { primary.viewport.openRect.minY }
    var topCharacterOffset: Int { primary.currentTopLineOffset }
    var previewTopCharacterOffset: Int? { controller.preview?.currentTopLineOffset }
    /// How wide the text is set.
    var textWidth: CGFloat? { primary.textView.textContainer?.size.width }
    /// The empty space above the start of the text.
    var spaceAboveText: CGFloat { primary.textView.textContainerInset.height }
    var scrollKnobProportion: CGFloat? { primary.scrollView.verticalScroller?.knobProportion }

    /// What TextKit built to show the line at the top of the view.
    var topLine: AnyObject? { fragment(at: topCharacterOffset)?.textElement }

    /// Where the line at `offset` starts, from the top left of the view.
    func position(ofLineAt offset: Int) -> CGPoint? {
        guard let line = fragment(at: offset) else { return nil }
        let textView = primary.textView
        let origin = CGPoint(x: textView.textContainerOrigin.x, y: line.layoutFragmentFrame.minY + textView.textContainerOrigin.y)
        return textView.convert(origin, to: primary.scrollView)
    }

    /// Where the character at `offset` is set in the text, with the top of the line it is on, which
    /// in a paragraph that wraps need not be the first.
    func position(ofCharacterAt offset: Int) -> CGPoint? {
        _ = height(ofLineAt: offset)
        guard let fragment = fragment(at: offset), let content = primary.textView.textContentStorage else { return nil }
        let index = offset - content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
        guard let line = fragment.textLineFragments.first(where: { NSLocationInRange(index, $0.characterRange) }) else {
            return nil
        }
        let origin = fragment.layoutFragmentFrame.origin
        return CGPoint(
            x: origin.x + line.typographicBounds.minX + line.locationForCharacter(at: index).x,
            y: origin.y + line.typographicBounds.minY
        )
    }

    /// Lays the line out first if need be, so that it can be asked of one out of view.
    func height(ofLineAt offset: Int) -> CGFloat {
        if let location = primary.textView.textContentStorage?.location(at: offset) {
            primary.textView.textLayoutManager?.ensureLayout(for: NSTextRange(location: location))
        }
        return fragment(at: offset)?.layoutFragmentFrame.height ?? 0
    }

    // MARK: Actions

    /// Lays out and draws whatever is pending, synchronously.
    func renderNow() {
        for pane in panes {
            pane.viewport.layOut()
            pane.textView.displayIfNeeded()
        }
        CATransaction.flush()
    }

    /// Lays out every line, which TextKit otherwise never does. Returns the exact document height.
    func layoutEntireDocument() -> CGFloat {
        guard let layoutManager = primary.textView.textLayoutManager else { return 0 }
        layoutManager.ensureLayout(for: layoutManager.documentRange)
        primary.textView.layoutSubtreeIfNeeded()
        return layoutManager.usageBoundsForTextContainer.height
    }

    /// Renders, and gives what follows from that time to happen.
    func settle() async throws {
        renderNow()
        try await Task.sleep(for: .milliseconds(30))
        restoreScrollBar()
    }

    func scroll(toY y: CGFloat) {
        primary.viewport.scroll(toY: y)
    }

    func scrollToCharacter(_ offset: Int) {
        primary.viewport.scrollToCharacter(offset)
    }

    func resizeWindow(width: CGFloat, height: CGFloat) {
        window.setContentSize(NSSize(width: width, height: height))
        renderNow()
    }

    /// Lays a toolbar and a sidebar over the view, as a window does with a view that runs under them.
    func cover(top: CGFloat, left: CGFloat) {
        primary.scrollView.automaticallyAdjustsContentInsets = false
        primary.scrollView.contentInsets = NSEdgeInsets(top: top, left: left, bottom: 0, right: 0)
    }

    /// As when a mouse is connected.
    func useScrollBarThatTakesRoom() {
        scrollBarTakesRoom = true
        restoreScrollBar()
    }

    /// WebKit, drawing a diagram for another test, puts every scroll bar in the process back to the
    /// preferred style, so a style set on one view only lasts until the test next suspends.
    private func restoreScrollBar() {
        if scrollBarTakesRoom {
            primary.scrollView.scrollerStyle = .legacy
        }
    }

    func placeCaret(at offset: Int) {
        primary.textView.setSelectedRange(NSRange(location: offset, length: 0))
    }

    func selectAll() {
        primary.textView.selectAll(nil)
    }

    func type(_ string: String) {
        primary.textView.insertText(string, replacementRange: primary.textView.selectedRange())
    }

    func undo() {
        primary.textView.undoManager?.undo()
    }

    /// `point` is in the coordinates of the window.
    func click(at point: CGPoint) {
        let textView = primary.textView
        // A text view that cannot be edited goes on to track a click that is its own. The event loop
        // it runs for that ends the test process, so the click is only offered, as `mouseDown` does first.
        guard textView.isEditable else {
            _ = textView.takesClick?(textView.convert(point, from: nil))
            return
        }
        guard let event = NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ) else { return }
        textView.mouseDown(with: event)
    }

    // MARK: Helpers

    private func fragment(at offset: Int) -> NSTextLayoutFragment? {
        guard let location = primary.textView.textContentStorage?.location(at: offset) else { return nil }
        return primary.textView.textLayoutManager?.textLayoutFragment(for: location)
    }

    private func displayedText(in pane: MarkdownPane) -> String {
        guard let layoutManager = pane.textView.textLayoutManager else { return "" }
        var result = ""
        layoutManager.enumerateTextLayoutFragments(from: layoutManager.documentRange.location, options: [.ensuresLayout]) { fragment in
            guard let line = (fragment.textElement as? NSTextParagraph)?.attributedString else { return true }
            line.enumerateAttributes(in: NSRange(location: 0, length: line.length)) { attributes, range, _ in
                let isVisible = (attributes[.font] as? NSFont).map { $0.pointSize >= 1 } ?? false
                if isVisible || attributes[.attachment] != nil {
                    result += line.attributedSubstring(from: range).string
                }
            }
            return true
        }
        return result
    }
}
