import Foundation
@testable import MarkdownEditor
import Testing

@MainActor
@Suite struct CheckboxTests {
    @Test(arguments: [
        (EditorMode.live, " ", "x"),
        (.live, "x", " "),
        (.read, " ", " "),
    ])
    func clickingACheckboxTogglesItsTaskOnlyWhileEditing(mode: EditorMode, mark: String, clicked: String) async throws {
        let text = "Above\n\n- [ ] one\n- [\(mark)] two\n"
        let document = await openDocument(text, mode: mode)
        var edits = 0
        document.controller.onChange = { edits += 1 }
        let frame = try #require(document.checkboxFrames.last)
        document.click(at: CGPoint(x: frame.midX, y: frame.midY))
        #expect(document.controller.text == "Above\n\n- [ ] one\n- [\(clicked)] two\n")
        #expect(edits == (clicked == mark ? 0 : 1))

        document.undo()
        #expect(document.controller.text == text)
    }
}
