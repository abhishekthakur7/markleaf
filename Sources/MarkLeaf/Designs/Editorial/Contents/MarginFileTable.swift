import AppKit

final class MarginFileTable: SectionTableView {
    enum Key {
        case fold, unfold, open
    }

    var keyCommand: (Key) -> Bool = { _ in false }
    var keyboardChanged: () -> Void = {}
    /// Called when the reader clicks, types or scrolls here.
    var used: () -> Void = {}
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
        isKeyboardDriven = false
        super.mouseDown(with: event)
    }

    override func resignFirstResponder() -> Bool {
        isKeyboardDriven = false
        return super.resignFirstResponder()
    }
}
