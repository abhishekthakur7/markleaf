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
}
