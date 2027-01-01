import AppKit

/// The edits that can be taken back. Reading changes nothing, so there it keeps them and offers none.
///
/// The document's text views hand it to the window as their undo manager. It also takes Undo and Redo
/// itself, for a view that stands for the document without being part of it.
final class DocumentHistory: UndoManager, NSMenuItemValidation {
    var isOffered = false

    override var canUndo: Bool { isOffered && super.canUndo }
    override var canRedo: Bool { isOffered && super.canRedo }

    override func undo() {
        if isOffered { super.undo() }
    }

    override func redo() {
        if isOffered { super.redo() }
    }

    @objc func undo(_ sender: Any?) { undo() }
    @objc func redo(_ sender: Any?) { redo() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        let isUndo = item.action == #selector(undo(_:))
        let isPossible = isUndo ? canUndo : canRedo
        item.title = !isPossible ? (isUndo ? "Undo" : "Redo") : isUndo ? undoMenuItemTitle : redoMenuItemTitle
        return isPossible
    }
}
