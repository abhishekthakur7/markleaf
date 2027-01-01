import AppKit
import Foundation
import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

@MainActor
final class Answers: ReaderPrompts {
    enum Question: Equatable {
        case unsaved(String), saveAnyway(String, DocumentFile.Hazards)
    }

    var unsaved = UnsavedChangesChoice.cancel
    var savesAnyway = false
    var whileAsking: () -> Void = {}
    private(set) var asked: [Question] = []

    func unsavedChanges(in fileName: String) -> UnsavedChangesChoice {
        asked.append(.unsaved(fileName))
        whileAsking()
        return unsaved
    }

    func savesAnyway(_ fileName: String, despite hazards: DocumentFile.Hazards) -> Bool {
        asked.append(.saveAnyway(fileName, hazards))
        whileAsking()
        return savesAnyway
    }
}

/// Reads files at once, except those it is told to hold until the test lets them go.
@MainActor
final class Disk {
    var held: Set<String> = []
    private var readers: [String: CheckedContinuation<Void, Never>] = [:]
    private(set) var reads: [String: Int] = [:]

    func read(_ url: URL) async throws -> (file: DocumentFile, text: String) {
        // An open that asks for the same file again and again would otherwise never end.
        reads[url.lastPathComponent, default: 0] += 1
        guard reads[url.lastPathComponent, default: 0] <= 10 else { throw CocoaError(.fileReadUnknown) }
        if held.contains(url.lastPathComponent) {
            await withCheckedContinuation { readers[url.lastPathComponent] = $0 }
        }
        return try DocumentFile.read(url)
    }

    /// Returns once the held file is being read, which it goes on being until resumed.
    func reader(
        of name: String, sourceLocation: SourceLocation = #_sourceLocation
    ) async throws -> CheckedContinuation<Void, Never> {
        try await wait(until: { readers[name] != nil }, sourceLocation: sourceLocation)
        return readers.removeValue(forKey: name)!
    }
}

/// Lets what can run do so until `condition` holds, and fails if it is not going to. It gives up
/// after so many turns, not so many seconds: every test shares the main actor, so on a slow machine
/// the others can take most of any stretch of time, and a turn is what lets the awaited work go on.
@MainActor
func wait(until condition: () -> Bool, sourceLocation: SourceLocation = #_sourceLocation) async throws {
    var turnsLeft = 20_000
    while !condition(), turnsLeft > 0 {
        try await Task.sleep(for: .milliseconds(1))
        turnsLeft -= 1
    }
    try #require(condition(), sourceLocation: sourceLocation)
}

/// Does `action` the way the app does what a menu item or a window button asks: from the run loop,
/// not from a task. Only then do main-actor tasks go on while a question is up.
@MainActor
func fromTheRunLoop(_ action: @escaping @MainActor () -> Void) async {
    await withCheckedContinuation { done in
        RunLoop.main.perform {
            MainActor.assumeIsolated(action)
            done.resume()
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }
}

/// A session with a folder of files to open, whose questions are answered by the test.
@MainActor
final class Desk {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Unsaved-\(UUID().uuidString)")
    let answers = Answers()
    let disk = Disk()
    let session: DocumentSession

    init(patience: Duration = .milliseconds(500)) throws {
        _ = NSApplication.shared
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        session = DocumentSession(prompts: answers, patience: patience) { [disk] in
            try await disk.read($0)
        }
    }

    deinit { try? FileManager.default.removeItem(at: folder) }

    func file(_ name: String, _ text: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func link(_ name: String, to destination: String) throws {
        let url = folder.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: url.path, withDestinationPath: destination)
    }

    /// Opens the file and types at its start.
    func edit(_ url: URL) async {
        await session.open(url)
        await session.setEditing(true)
        type("EDIT ")
    }

    func type(_ text: String) {
        session.documentController.primary.textView.insertText(text, replacementRange: NSRange(location: 0, length: 0))
    }

    /// Asks for the file from inside a question, and runs the run loop as the alert would meanwhile.
    @discardableResult
    func openWhileAsking(_ url: URL) -> Task<Void, Never> {
        let earlier = disk.reads[url.lastPathComponent, default: 0]
        let opening = Task { await session.open(url) }
        runTheRunLoop { disk.reads[url.lastPathComponent, default: 0] > earlier }
        #expect(disk.reads[url.lastPathComponent, default: 0] > earlier)
        // What the read leads to passes between the main actor and other threads. So do these, which
        // are queued after it, and by the last of them it has got as far as it can.
        for _ in 0..<20 {
            var isThrough = false
            Task {
                await Task.detached {}.value
                isThrough = true
            }
            runTheRunLoop { isThrough }
        }
        return opening
    }

    private func runTheRunLoop(until condition: () -> Bool) {
        let deadline = Date(timeIntervalSinceNow: 10)
        while !condition(), Date() < deadline {
            RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001))
        }
    }

    var shown: String { session.documentController.text }

    func onDisk(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
}
