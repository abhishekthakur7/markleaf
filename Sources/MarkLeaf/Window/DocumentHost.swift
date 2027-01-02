import AppKit
import MarkdownEditor
import SwiftUI

/// Places a document in a window. Each design has a window layout of its own, and the document in front
/// moves to whichever is shown.
struct DocumentHost: NSViewControllerRepresentable {
    let controller: DocumentViewController
    let coveredBottom: CGFloat

    func makeNSViewController(context: Context) -> NSViewController {
        HostController(document: controller)
    }

    func updateNSViewController(_ host: NSViewController, context: Context) {
        (host as? HostController)?.show(controller)
        (host as? HostController)?.coveredBottom = coveredBottom
    }
}

private final class HostController: NSViewController {
    private var document: DocumentViewController
    /// The document ends above this. An inset of its scroll view would not do, as AppKit counts a
    /// caret under one as in view and leaves it there.
    var coveredBottom: CGFloat = 0 {
        didSet { placeDocument() }
    }
    /// A view taken out of a window loses the keyboard, and does not get it back by being put in
    /// again. So it is noted before the move, and given back once the new place is in a window.
    private var focusToRestore: NSView?

    init(document: DocumentViewController) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        view = NSView()
        let content = document.view
        if let focused = content.window?.firstResponder as? NSView, focused.isDescendant(of: content) {
            // A field being typed in has lent it the window's field editor, which leaves the field as
            // it moves. The field is what can be given the keyboard again.
            let editor = focused as? NSText
            focusToRestore = editor?.isFieldEditor == true ? editor?.delegate as? NSView : focused
        }
        embed()
    }

    /// Puts another document in this one's place. The keyboard goes with it, unless something else in
    /// the window has it.
    func show(_ next: DocumentViewController) {
        guard next !== document else { return }
        let window = view.window
        let responder = window?.firstResponder
        let hadKeyboard = responder === window || (responder as? NSView)?.isDescendant(of: document.view) == true
        if document.parent === self {
            document.view.removeFromSuperview()
            document.removeFromParent()
        }
        document = next
        focusToRestore = nil
        embed()
        if hadKeyboard {
            next.takeKeyboard()
        }
    }

    private func embed() {
        let content = document.view
        document.removeFromParent()
        addChild(document)
        content.autoresizingMask = [.width, .height]
        view.addSubview(content)
        placeDocument()
    }

    private func placeDocument() {
        document.view.frame = NSRect(
            x: 0, y: coveredBottom, width: view.bounds.width, height: max(view.bounds.height - coveredBottom, 0)
        )
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        placeDocument()
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if let focusToRestore {
            view.window?.makeFirstResponder(focusToRestore)
        }
        focusToRestore = nil
    }
}
