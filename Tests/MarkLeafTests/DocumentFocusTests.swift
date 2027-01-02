import AppKit
import SwiftUI
import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

enum KeyboardPlace: CaseIterable {
    case document, findField, fileList, fileListWithFindBarOpen
}

/// Stands for the list of files.
private final class FocusableView: NSView {
    override var acceptsFirstResponder: Bool { true }
}

@MainActor
struct DocumentFocusTests {
    /// Never put on screen.
    private func offScreenWindow(on model: AppModel) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: .titled, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DocumentWindowView(model: model))
        return window
    }

    private func layOut(_ window: NSWindow, until condition: () -> Bool) async throws {
        try await wait {
            window.contentView?.layoutSubtreeIfNeeded()
            return condition()
        }
    }

    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
    func theKeyboardStaysWhereItWasWhenTheDesignChanges(isInFindBar: Bool) async throws {
        _ = NSApplication.shared
        let model = AppModel(settings: AppSettings(store: nil))
        model.settings.design = .native
        let document = model.workspace.front.documentController
        let window = offScreenWindow(on: model)
        func field() -> NSView? {
            let responder = window.firstResponder
            if let editor = responder as? NSText, editor.isFieldEditor { return editor.delegate as? NSView }
            return responder as? NSView
        }
        try await layOut(window) { document.view.window === window }
        window.makeFirstResponder(document.primary.textView)
        if isInFindBar {
            document.performFind(.showFindInterface)
            try await layOut(window) { field() is NSSearchField }
        }
        let focused = try #require(field())
        let host = try #require(document.parent)
        model.settings.design = .editorial
        try await layOut(window) { document.parent !== host && document.view.window === window }
        // What AppKit calls once a window on screen has the new layout in it.
        document.parent?.viewDidAppear()
        #expect(field() === focused)
    }

    @Test(.timeLimit(.minutes(5)), arguments: KeyboardPlace.allCases)
    func aReloadOfAFileBeingEditedLeavesTheKeyboardWhereItWas(_ place: KeyboardPlace) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        let document = desk.session.documentController
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: .titled, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        let content = NSView(frame: window.contentLayoutRect)
        let list = FocusableView()
        document.view.frame = content.bounds
        content.addSubview(document.view)
        content.addSubview(list)
        window.contentView = content
        await desk.session.open(a)
        await desk.session.setEditing(true)
        #expect(window.firstResponder === document.primary.textView)
        if place == .findField || place == .fileListWithFindBarOpen {
            document.performFind(.showFindInterface)
            try await layOut(window) { (window.firstResponder as? NSText)?.delegate is NSSearchField }
        }
        if place == .fileList || place == .fileListWithFindBarOpen {
            try #require(window.makeFirstResponder(list))
        }
        // A field being typed in lends the keyboard to an editor of the window's.
        func focused() -> AnyObject? {
            let editor = window.firstResponder as? NSText
            return editor?.isFieldEditor == true ? editor?.delegate : window.firstResponder
        }
        let before = try #require(focused())

        _ = try desk.file("a.md", "theirs")
        await desk.session.catchUp()?.value

        #expect(desk.shown == "theirs")
        #expect(desk.session.isEditing)
        #expect(focused() === before)
    }

    @Test(.timeLimit(.minutes(5)))
    func theKeyboardGoesWithTheDocumentThatComesForward() async throws {
        let desk = try Desk()
        let model = AppModel(settings: AppSettings(store: nil))
        let workspace = model.workspace
        await workspace.open([try desk.file("a.md", "alpha"), try desk.file("b.md", "bravo")])
        let (back, front) = (workspace.tabs[0].documentController, workspace.tabs[1].documentController)
        let window = offScreenWindow(on: model)
        try await layOut(window) { front.view.window === window }
        window.makeFirstResponder(front.primary.textView)
        workspace.selectPrevious()
        try await layOut(window) { back.view.window === window }
        #expect(front.view.window == nil)
        #expect(window.firstResponder === back.primary.textView)
    }
}
