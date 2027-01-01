import AppKit
import SwiftUI

/// Has a say in whether the close button of the window it is in closes it.
///
/// SwiftUI offers no veto and is the delegate of its windows, which it no longer recognises when
/// something else stands in. The button is the only way to close this window, so it is what is taken
/// over.
struct WindowCloseGuard: NSViewRepresentable {
    let shouldClose: () -> Bool

    /// Whether `window` is one a guard is in, which is to say the document window.
    static func isGuarding(_ window: NSWindow?) -> Bool {
        window?.standardWindowButton(.closeButton)?.target is GuardView
    }

    func makeNSView(context: Context) -> GuardView {
        GuardView()
    }

    func updateNSView(_ view: GuardView, context: Context) {
        view.shouldClose = shouldClose
        view.takeOver()
    }

    final class GuardView: NSView {
        var shouldClose: () -> Bool = { true }
        private weak var target: AnyObject?
        private var action: Selector?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            takeOver()
        }

        func takeOver() {
            guard let button = window?.standardWindowButton(.closeButton), button.target !== self else { return }
            target = button.target
            action = button.action
            button.target = self
            button.action = #selector(close)
        }

        @objc private func close(_ button: NSButton) {
            guard shouldClose(), let action else { return }
            NSApp.sendAction(action, to: target, from: button)
        }
    }
}
