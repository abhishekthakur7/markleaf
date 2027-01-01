import Foundation
import Testing
@testable import MarkLeaf

private let never = Duration.seconds(3600)

enum Outcome {
    case shown, failed, cancelled
}

@MainActor
struct OpeningTests {
    @Test(.timeLimit(.minutes(5)), arguments: [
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
        let reader = try await desk.disk.reader(of: "b.md")
        if patience == .zero {
            try await wait { desk.session.pageNotice == .opening("b.md") }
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

    @Test(.timeLimit(.minutes(5)))
    func theFileAskedForLastIsTheOneNamed() async throws {
        let desk = try Desk(patience: .zero)
        let first = try desk.file("first.md", "one"), second = try desk.file("second.md", "two")
        desk.disk.held = ["first.md", "second.md"]
        let opening = Task { await desk.session.open(first) }
        let firstReader = try await desk.disk.reader(of: "first.md")
        try await wait { desk.session.pageNotice == .opening("first.md") }
        let reopening = Task { await desk.session.open(second) }
        try await wait { desk.session.pageNotice == .opening("second.md") }
        firstReader.resume()
        let secondReader = try await desk.disk.reader(of: "second.md")
        #expect(desk.session.pageNotice == .opening("second.md"))
        secondReader.resume()
        await opening.value
        await reopening.value
        #expect(desk.session.pageNotice == nil)
        #expect(desk.session.fileURL == second)
    }

    @Test(.timeLimit(.minutes(5)), arguments: [Outcome.shown, .failed])
    func aLaterRequestDoesNotWaitForAnEarlierRead(earlier: Outcome) async throws {
        let desk = try Desk()
        let first = try desk.file("first.md", "one"), second = try desk.file("second.md", "two")
        if earlier == .failed { try Data([0xFF]).write(to: first) }
        desk.disk.held = ["first.md"]
        let opening = Task { await desk.session.open(first) }
        let firstReader = try await desk.disk.reader(of: "first.md")
        let reopening = Task { await desk.session.open(second) }
        try await wait { desk.session.fileURL == second && desk.session.pageNotice == nil }
        #expect(desk.session.fileURL == second)
        #expect(desk.shown == "two")
        firstReader.resume()
        await opening.value
        await reopening.value
        // Time for the read that was left behind to finish.
        try await Task.sleep(for: .milliseconds(50))
        #expect(desk.session.fileURL == second)
        #expect(desk.session.errorMessage == nil)
    }

    @Test(.timeLimit(.minutes(5)), arguments: [
        (0, false, nil), (1, false, "“1.md” was"), (3, false, "“1.md”, “2.md” and “3.md” were"),
        (4, false, "4 other files were"), (1, true, "“1.md” was"),
    ] as [(Int, Bool, String?)])
    func theReaderIsToldWhichOfSeveralFilesWereNotOpened(others: Int, firstFails: Bool, subject: String?) async throws {
        let desk = try Desk()
        let urls = try (0...others).map { try desk.file("\($0).md", "text") }
        if firstFails { try Data([0xFF]).write(to: urls[0]) }
        await desk.session.open(firstOf: urls)
        #expect(desk.session.fileURL == (firstFails ? nil : urls[0]))
        let note = subject.map { "Only one file can be open at a time, so \($0) not opened." }
        // Why the first could not be opened is not lost under the note.
        let messages = desk.session.errorMessage?.components(separatedBy: "\n\n") ?? []
        #expect(messages.count == (firstFails ? 1 : 0) + (note == nil ? 0 : 1))
        if let note { #expect(messages.last == note) }
    }

    @Test(.timeLimit(.minutes(5)))
    func aFileAskedForBringsUpTheWindowAndAReloadDoesNot() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        var isUp = false
        desk.session.showWindow = { isUp = true }
        desk.disk.held = ["a.md"]
        let opening = Task { await desk.session.open(a) }
        let reader = try await desk.disk.reader(of: "a.md")
        #expect(isUp)
        // Closed while the file is on its way.
        isUp = false
        reader.resume()
        await opening.value
        #expect(isUp)
        desk.disk.held = []
        await desk.edit(a)
        isUp = false
        desk.answers.unsaved = .discard
        #expect(desk.session.mayCloseWindow())
        try await wait { desk.shown == "alpha" }
        #expect(!isUp)
    }

    @Test(.timeLimit(.minutes(5)), arguments: [("link.md", false), ("a.md", true)])
    func askingForTheFileOnScreenReadsItAnewOnlyIfItHasChanged(name: String, isChangedOutside: Bool) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        try desk.link("link.md", to: "a.md")
        await desk.edit(a)
        desk.answers.unsaved = .discard
        if isChangedOutside { _ = try desk.file("a.md", "theirs") }
        await desk.session.open(desk.folder.appendingPathComponent(name))
        #expect(desk.answers.asked == (isChangedOutside ? [.unsaved("a.md")] : []))
        #expect(desk.shown == (isChangedOutside ? "theirs" : "EDIT alpha"))
        #expect(desk.session.isEditing == !isChangedOutside)
        #expect(desk.session.fileURL == a)
    }
}
