import AppKit

/// A list in the margin, which tells what the keyboard does in it from what the pointer does.
final class MarginTable: SectionTableView {
    enum Key {
        case fold, unfold, open
    }

    var keyCommand: (Key) -> Bool = { _ in false }
    var keyboardChanged: () -> Void = {}
    /// Called when the reader clicks, types or scrolls here.
    var used: () -> Void = {}
    /// Whether a press on the row, -1 below them all, is dealt with there and then, so that it selects
    /// nothing.
    var takesPress: (Int) -> Bool = { _ in false }
    /// Whether the last press was the second click of two that both came here.
    private(set) var isSecondClick = false
    private var lastPress: TimeInterval?
    /// Whether the keyboard, not the pointer, chose the selected row.
    private(set) var isKeyboardDriven = false {
        didSet {
            if isKeyboardDriven != oldValue {
                keyboardChanged()
            }
        }
    }

    override func keyDown(with event: NSEvent) {
        used()
        isKeyboardDriven = true
        let key: Key? = switch event.specialKey {
        case .leftArrow: .fold
        case .rightArrow: .unfold
        case .carriageReturn, .enter: .open
        default: nil
        }
        if let key, keyCommand(key) { return }
        super.keyDown(with: event)
    }

    override func scrollWheel(with event: NSEvent) {
        used()
        super.scrollWheel(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        // A second click comes after the first has brought its file to the front, which is still to be
        // shown if the list loses height for it.
        if event.clickCount == 1 {
            used()
        }
        // The click count goes on from a click that went elsewhere, if the list has since come under it.
        isSecondClick = event.clickCount > 1
            && lastPress.map { event.timestamp - $0 <= NSEvent.doubleClickInterval } == true
        lastPress = event.timestamp
        isKeyboardDriven = false
        if takesPress(row(at: convert(event.locationInWindow, from: nil))) {
            window?.makeFirstResponder(self)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func resignFirstResponder() -> Bool {
        isKeyboardDriven = false
        return super.resignFirstResponder()
    }
}
