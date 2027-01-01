import AppKit
@testable import MarkdownEditor
import Testing

private let sample = "# Title\n\nSome **bold** text.\n"

/// Does what the menu item for `action` does in the window, if the window would let it be chosen.
@MainActor
private func choose(_ action: String, in document: DocumentProbe) -> Bool {
    let item = NSMenuItem(title: "", action: Selector((action)), keyEquivalent: "")
    guard document.window.validateMenuItem(item) else { return false }
    return document.window.firstResponder?.tryToPerform(Selector((action)), with: nil) == true
}

@MainActor
@Suite struct FindAndUndoTests {
    @Test(arguments: [EditorMode.live, .source])
    func editsAreTakenBackAndRedoneOnlyWhileEditing(mode: EditorMode) async {
        let document = await openDocument(sample, mode: mode)
        document.placeCaret(at: 0)
        document.type("new ")
        let typed = "new " + sample

        await document.controller.setPresentation(.reading)
        #expect(!choose("undo:", in: document))
        #expect(document.controller.text == typed)

        await document.controller.setPresentation(.editing)
        // The preview cannot be typed in, but the history is the document's.
        if let preview = document.controller.preview {
            document.window.makeFirstResponder(preview.textView)
        }
        #expect(choose("undo:", in: document))
        #expect(document.controller.text == sample)

        await document.controller.setPresentation(.reading)
        #expect(!choose("redo:", in: document))
        #expect(document.controller.text == sample)

        await document.controller.setPresentation(.editing)
        #expect(choose("redo:", in: document))
        #expect(document.controller.text == typed)

        await document.controller.load(text: "other", baseURL: nil)
        await document.controller.setPresentation(.editing)
        #expect(!choose("undo:", in: document))
    }

    @Test(arguments: [
        (false, NSTextFinder.Action.showFindInterface, false),
        (true, .showFindInterface, true),
        (true, .showReplaceInterface, false),
    ])
    func besideAPreviewFindIsInThePaneWithTheKeyboardAndReplaceInTheSource(
        previewHasKeyboard: Bool, action: NSTextFinder.Action, opensInPreview: Bool
    ) async throws {
        let document = await openDocument(sample, mode: .source)
        let preview = try #require(document.controller.preview)
        if previewHasKeyboard {
            document.window.makeFirstResponder(preview.textView)
        }
        document.controller.performFind(action)
        #expect(preview.scrollView.isFindBarVisible == opensInPreview)
        #expect(document.controller.primary.scrollView.isFindBarVisible != opensInPreview)
    }

    @Test func readingLeavesFindOpenWithoutReplace() async throws {
        let document = await openDocument(sample, mode: .live)
        let scrollView = document.controller.primary.scrollView
        /// Whether the find bar has the checkbox that brings out Replace.
        func offersReplace(in view: NSView) -> Bool {
            !view.isHidden && ((view as? NSButton)?.title == "Replace" || view.subviews.contains(where: offersReplace))
        }
        document.controller.performFind(.showReplaceInterface)
        #expect(offersReplace(in: try #require(scrollView.findBarView)))

        await document.controller.setPresentation(.reading)
        #expect(scrollView.isFindBarVisible)
        #expect(!offersReplace(in: try #require(scrollView.findBarView)))
    }

    /// With the block that hides the match, which a table does by being drawn as one. Serialized for
    /// the system's find pasteboard, which each case puts back as it was.
    @Test(.serialized, arguments: [
        (EditorMode.read, "| a | b |\n|---|---|\n" + String(repeating: "| 1 | 2 |\n", count: 12) + "| needle | 4 |\n"),
        (.read, "See [the docs](https://example.com/needle) for more.\n"),
        (.live, "See [the docs](https://example.com/needle) for more.\n"),
    ])
    func findShowsTheSourceOfABlockThatHidesTheMatch(mode: EditorMode, block: String) async throws {
        let filler = String(repeating: "Filler.\n\n", count: 60)
        let text = filler + block + "\n" + filler + "A *plain* needle.\n\n" + filler
        let document = await openDocument(text, mode: mode)
        var isChanged = false
        document.controller.onChange = { isChanged = true }
        let textView = document.controller.primary.textView
        let match = (text as NSString).range(of: "needle")
        func isMatchInView() async throws -> Bool {
            try await document.settle()
            let onScreen = textView.firstRect(forCharacterRange: match, actualRange: nil)
            let rect = textView.convert(document.window.convertFromScreen(onScreen), from: nil)
            return rect.width > 10 && textView.visibleRect.intersects(rect)
        }

        let pasteboard = NSPasteboard(name: .find)
        let findString = pasteboard.string(forType: .string)
        defer {
            pasteboard.clearContents()
            if let findString { pasteboard.setString(findString, forType: .string) }
        }
        /// As typing in the find bar does.
        func search(for word: String) throws {
            func fields(_ view: NSView) -> [NSSearchField] {
                (view as? NSSearchField).map { [$0] } ?? view.subviews.flatMap(fields)
            }
            let bar = try #require(document.controller.primary.scrollView.findBarView)
            let field = try #require(fields(bar).first)
            field.stringValue = word
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: field)
            field.sendAction(field.action, to: field.target)
        }

        document.controller.performFind(.showFindInterface)
        try search(for: "needle")
        #expect(await waitUntil { document.displayedText.contains(block) })
        #expect(try await isMatchInView())
        #expect(textView.isEditable == (mode == .live))

        document.controller.performFind(.nextMatch)
        try await document.settle()
        #expect(!document.displayedText.contains(block))
        // A match that can be seen leaves its block as it is set.
        #expect(!document.displayedText.contains("*plain*"))
        document.controller.performFind(.previousMatch)
        #expect(try await isMatchInView())
        // Leaving the editor opens the find bar anew.
        await document.controller.setPresentation(.reading)
        #expect(try await isMatchInView())

        // Closing selects the match, which keeps it shown.
        document.controller.performFind(.hideFindInterface)
        #expect(try await isMatchInView())
        // The selection moved away with the top of the view inside the block, which is to stay in view.
        document.scrollToCharacter((text as NSString).lineRange(for: match).location)
        document.placeCaret(at: 0)
        try await document.settle()
        #expect(!document.displayedText.contains(block))
        #expect(document.topCharacterOffset == offset(of: block, in: text))

        document.controller.performFind(.nextMatch)
        #expect(try await isMatchInView())
        document.controller.performFind(.nextMatch)
        try await document.settle()
        #expect(!document.displayedText.contains(block))
        document.controller.performFind(.previousMatch)
        #expect(try await isMatchInView())
        #expect(!isChanged)
        #expect(document.controller.text == text)
    }
}
