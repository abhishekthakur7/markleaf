import AppKit
import SwiftUI
import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

@MainActor
struct DocumentFocusTests {
    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
    func theKeyboardStaysWhereItWasWhenTheDesignChanges(isInFindBar: Bool) async throws {
        _ = NSApplication.shared
        let model = AppModel(settings: AppSettings(store: nil))
        model.settings.design = .native
        let document = model.session.documentController
        // Never put on screen.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: .titled, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DocumentWindowView(model: model))
        func field() -> NSView? {
            let responder = window.firstResponder
            if let editor = responder as? NSText, editor.isFieldEditor { return editor.delegate as? NSView }
            return responder as? NSView
        }
        func turn(until condition: () -> Bool) async throws {
            try await wait {
                window.contentView?.layoutSubtreeIfNeeded()
                return condition()
            }
        }
        try await turn { document.view.window === window }
        window.makeFirstResponder(document.primary.textView)
        if isInFindBar {
            document.performFind(.showFindInterface)
            try await turn { field() is NSSearchField }
        }
        let focused = try #require(field())
        let host = try #require(document.parent)
        model.settings.design = .editorial
        try await turn { document.parent !== host && document.view.window === window }
        // What AppKit calls once a window on screen has the new layout in it.
        document.parent?.viewDidAppear()
        #expect(field() === focused)
    }
}
