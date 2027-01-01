import AppKit
import Testing
@testable import MarkdownEditor

@MainActor
struct DiagramRendererTests {
    /// Keeps nothing on disk, so that every diagram is drawn anew.
    private static let renderer = DiagramRenderer(cacheDirectory: nil)

    /// Each type of diagram is drawn by code that is loaded only when it is needed.
    @Test(arguments: [
        ("flowchart TD\n  A --> B\n", true),
        ("sequenceDiagram\n  A->>B: hello\n", true),
        ("gantt\n  dateFormat YYYY-MM-DD\n  Task :a, 2026-01-01, 3d\n", true),
        ("pie\n  \"a\" : 3\n  \"b\" : 5\n", true),
        // A diagram with a mistake gives no picture, and not a picture of the mistake.
        ("flowchart TD\n  A -->\n", false),
    ])
    func rendersEachTypeOfDiagram(source: String, isValid: Bool) async throws {
        let configuration = MermaidConfiguration(EmbedLook(theme: Theme(DocumentStyle(design: .native)), isDark: false))
        let image = await Self.renderer.mermaidImage(for: source, configuration: configuration)
        #expect((image != nil) == isValid)
        if let image {
            #expect(image.size.width > 0 && image.size.height > 0)
        }
    }
}
