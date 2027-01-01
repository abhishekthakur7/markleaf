import AppKit
import MarkdownEditor
import SwiftUI

/// Places the document in a window. Each design has a window layout of its own, and the one document
/// moves to whichever is shown.
struct DocumentHost: NSViewControllerRepresentable {
    let controller: DocumentViewController

    func makeNSViewController(context: Context) -> NSViewController {
        HostController(document: controller)
    }

    func updateNSViewController(_ host: NSViewController, context: Context) {}
}

private final class HostController: NSViewController {
    private let document: DocumentViewController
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
        document.removeFromParent()
        addChild(document)
        content.frame = view.bounds
        content.autoresizingMask = [.width, .height]
        view.addSubview(content)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        if let focusToRestore {
            view.window?.makeFirstResponder(focusToRestore)
        }
        focusToRestore = nil
    }
}
