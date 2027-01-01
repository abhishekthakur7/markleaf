import Foundation
import Testing
@testable import MarkLeaf

private let never = Duration.seconds(3600)

enum Outcome {
    case shown, failed, cancelled
}

@MainActor
struct OpeningTests {
    @Test(.timeLimit(.minutes(1)), arguments: [
        (Duration.zero, false, Outcome.shown), (.zero, false, .failed),
        (.zero, true, .failed), (.zero, true, .cancelled),
        (never, false, .shown),
    ])
    func anOpenIsNamedOnlyWhileItIsSlow(patience: Duration, hasDocument: Bool, outcome: Outcome) async throws {
        let desk = try Desk(patience: patience)
        if hasDocument {
            let a = try desk.file("a.md", "alpha")
            // Unsaved changes are asked about, and the answer is to cancel.
            if outcome == .cancelled { await desk.edit(a) } else { await desk.session.open(a) }
        }
        let before: PageNotice? = hasDocument ? nil : .noDocument
        #expect(desk.session.pageNotice == before)
        let title = desk.session.title
        let b = try desk.file("b.md", "bravo")
        if outcome == .failed { try Data([0xFF]).write(to: b) }
        desk.disk.held = ["b.md"]
        let opening = Task { await desk.session.open(b) }
        let reader = await desk.disk.reader(of: "b.md")
        if patience == .zero {
            while desk.session.pageNotice != .opening("b.md") { await Task.yield() }
        } else {
            #expect(desk.session.pageNotice == nil)
        }
        #expect(desk.session.title == title)
        reader.resume()
        await opening.value
        #expect(desk.session.pageNotice == (outcome == .shown ? nil : before))
        #expect((desk.session.errorMessage != nil) == (outcome == .failed))
        #expect(desk.session.fileURL?.lastPathComponent == (outcome == .shown ? "b.md" : hasDocument ? "a.md" : nil))
    }

    @Test(.timeLimit(.minutes(1)))
    func theFileAskedForLastIsTheOneNamed() async throws {
        let desk = try Desk(patience: .zero)
        let first = try desk.file("first.md", "one"), second = try desk.file("second.md", "two")
        desk.disk.held = ["first.md", "second.md"]
        let opening = Task { await desk.session.open(first) }
        let firstReader = await desk.disk.reader(of: "first.md")
        while desk.session.pageNotice != .opening("first.md") { await Task.yield() }
        let reopening = Task { await desk.session.open(second) }
        while desk.session.pageNotice != .opening("second.md") { await Task.yield() }
        firstReader.resume()
        let secondReader = await desk.disk.reader(of: "second.md")
        #expect(desk.session.pageNotice == .opening("second.md"))
        secondReader.resume()
        await opening.value
        await reopening.value
        #expect(desk.session.pageNotice == nil)
        #expect(desk.session.fileURL == second)
    }
}
