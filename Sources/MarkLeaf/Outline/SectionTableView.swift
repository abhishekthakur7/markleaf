import AppKit

/// A table in a sidebar. Undo and Redo stay the document's while it has the keyboard.
class SectionTableView: NSTableView {
    weak var undoTarget: AnyObject?

    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if let undoTarget, action == Selector(("undo:")) || action == Selector(("redo:")) {
            return undoTarget
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }
}
