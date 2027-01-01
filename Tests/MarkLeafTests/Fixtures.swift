import AppKit
import Foundation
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

    func read(_ url: URL) async throws -> (file: DocumentFile, text: String) {
        if held.contains(url.lastPathComponent) {
            await withCheckedContinuation { readers[url.lastPathComponent] = $0 }
        }
        return try DocumentFile.read(url)
    }

    /// Returns once the held file is being read, which it goes on being until resumed.
    func reader(of name: String) async -> CheckedContinuation<Void, Never> {
        while readers[name] == nil { await Task.yield() }
        return readers.removeValue(forKey: name)!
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

    var shown: String { session.documentController.text }

    func onDisk(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
}
