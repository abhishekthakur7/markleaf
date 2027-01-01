import AppKit

/// A table of the document's sections. Undo and Redo stay the document's while it has the keyboard.
final class SectionTableView: NSTableView {
    weak var undoTarget: AnyObject?

    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if let undoTarget, action == Selector(("undo:")) || action == Selector(("redo:")) {
            return undoTarget
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }
}
