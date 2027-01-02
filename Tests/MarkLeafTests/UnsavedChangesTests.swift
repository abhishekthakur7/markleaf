import AppKit
import Foundation
import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

enum Obstacle: CaseIterable {
    case locked, readOnlyInAnUnwritableFolder, unreadable, replacedByAFolder
}

enum Route: CaseIterable {
    case direct, chain, climbingOutOfALinkedFolder, targetGone
}

@MainActor
struct UnsavedChangesTests {
    @Test(arguments: [UnsavedChangesChoice.save, .cancel, .discard])
    func openingAnotherFileAsksFirst(_ choice: UnsavedChangesChoice) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        await desk.edit(a)
        desk.answers.unsaved = choice
        // Once the edits are given up, nothing may stand between the reader and the other file.
        if choice == .discard {
            desk.answers.whileAsking = { try? FileManager.default.removeItem(at: b) }
        }
        await desk.session.open(b)
        let stays = choice == .cancel
        #expect(desk.answers.asked == [.unsaved("a.md")])
        #expect(desk.onDisk(a) == (choice == .save ? "EDIT alpha" : "alpha"))
        #expect(desk.session.fileURL == (stays ? a : b))
        #expect(desk.shown == (stays ? "EDIT alpha" : "bravo"))
        #expect(desk.session.hasUnsavedChanges == stays)
        #expect(desk.session.isEditing == stays)
    }

    @Test func nothingIsAskedWhenNothingWouldBeLost() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        #expect(desk.session.mayDiscardDocument())
        await desk.edit(a)
        desk.session.save()
        desk.type("MORE ")
        desk.session.save()
        await desk.session.open(b)
        #expect(desk.session.mayDiscardDocument())
        #expect(desk.session.mayCloseWindow())
        #expect(desk.answers.asked.isEmpty)
        #expect(desk.onDisk(a) == "MORE EDIT alpha")
        #expect(desk.session.fileURL == b)
    }

    @Test(arguments: [false, true])
    func savingWithNothingUnsavedTouchesNothing(isChangedOutside: Bool) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        await desk.session.open(a)
        if isChangedOutside { _ = try desk.file("a.md", "theirs") }
        let written = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: a.path)
        desk.answers.savesAnyway = true
        desk.session.save()
        #expect(desk.answers.asked.isEmpty)
        #expect(desk.onDisk(a) == (isChangedOutside ? "theirs" : "alpha"))
        #expect(try FileManager.default.attributesOfItem(atPath: a.path)[.modificationDate] as? Date == written)
    }

    @Test(.timeLimit(.minutes(5)), arguments: [
        (UnsavedChangesChoice.save, false), (.cancel, false), (.discard, false), (.discard, true),
    ])
    func closingTheWindowAsksAndKeepsNothingGivenUp(choice: UnsavedChangesChoice, isGone: Bool) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        await desk.edit(a)
        if isGone { try FileManager.default.removeItem(at: a) }
        desk.answers.unsaved = choice
        #expect(desk.session.mayCloseWindow() == (choice != .cancel))
        #expect(desk.answers.asked == [.unsaved("a.md")])
        // The app can stay running, and show the window again. The text changes before the read that
        // takes the edits out is over.
        await desk.session.arrival?.value
        #expect(desk.shown == (choice != .discard ? "EDIT alpha" : isGone ? "" : "alpha"))
        #expect(desk.session.fileURL == (isGone ? nil : a))
        #expect(desk.session.hasUnsavedChanges == (choice == .cancel))
        #expect((desk.session.errorMessage != nil) == isGone)
        #expect(desk.onDisk(a) == (isGone ? nil : choice == .save ? "EDIT alpha" : "alpha"))
    }

    @Test(.timeLimit(.minutes(5)))
    func editsMadeAfterOthersWereGivenUpAreKeptLikeAny() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        let missing = desk.folder.appendingPathComponent("missing.md")
        await desk.edit(a)
        desk.disk.held = ["a.md"]
        desk.answers.unsaved = .discard
        #expect(desk.session.mayCloseWindow())
        let reader = try await desk.disk.reader(of: "a.md")
        desk.type("MORE ")
        desk.answers.unsaved = .cancel
        reader.resume()
        try await wait { desk.answers.asked.count == 2 }
        await desk.session.open(missing)
        #expect(desk.session.fileURL == a)
        #expect(desk.shown == "MORE EDIT alpha")
        #expect(desk.session.hasUnsavedChanges)
        desk.answers.unsaved = .discard
        await desk.session.open(b)
        #expect(desk.session.fileURL == b)
        #expect(desk.shown == "bravo")
    }

    @Test(.timeLimit(.minutes(5)))
    func editsGivenUpCannotBeSavedWhileStillOnScreen() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        await desk.edit(a)
        desk.disk.held = ["a.md"]
        desk.answers.unsaved = .discard
        #expect(desk.session.mayCloseWindow())
        let reader = try await desk.disk.reader(of: "a.md")
        desk.session.save()
        #expect(desk.onDisk(a) == "alpha")
        reader.resume()
    }

    @Test(.timeLimit(.minutes(5)), arguments: [UnsavedChangesChoice.save, .cancel, .discard])
    func aFileAskedForWhileAQuestionIsUpWaitsForTheAnswer(_ choice: UnsavedChangesChoice) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        await desk.edit(a)
        desk.answers.unsaved = choice
        // The closures hold the desk that holds them.
        defer { desk.answers.whileAsking = {} }
        desk.answers.whileAsking = {
            desk.answers.whileAsking = { desk.answers.unsaved = .discard }
            desk.openWhileAsking(b)
        }
        await fromTheRunLoop { _ = desk.session.mayCloseWindow() }
        try await wait { desk.session.fileURL == b && desk.session.pageNotice == nil }
        #expect(desk.shown == "bravo")
        // Edits the answer left in place are asked about again, as by any open.
        #expect(desk.answers.asked.count == (choice == .cancel ? 2 : 1))
        #expect(desk.onDisk(a) == (choice == .save ? "EDIT alpha" : "alpha"))
    }

    @Test(.timeLimit(.minutes(5)))
    func aFileReadWhileASaveOverItWasBeingConfirmedIsReadAgain() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        await desk.edit(a)
        _ = try desk.file("a.md", "theirs")
        desk.answers.savesAnyway = true
        defer { desk.answers.whileAsking = {} }
        var opening: Task<Void, Never>?
        desk.answers.whileAsking = { opening = desk.openWhileAsking(a) }
        await fromTheRunLoop { desk.session.save() }
        try await #require(opening).value
        #expect(desk.shown == "EDIT alpha")
        #expect(desk.onDisk(a) == "EDIT alpha")
    }

    @Test func nothingCanBeUndoneOnceAnotherFileIsTakingItsPlace() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        let b = try desk.file("b.md", String(repeating: "bravo *charlie*\n\n", count: 20_000))
        // The text view has no undo manager outside a window.
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentViewController = desk.session.documentController
        await desk.edit(a)
        desk.session.save()
        let opening = Task { await desk.session.open(b) }
        try await wait { !desk.session.isEditing }
        #expect(desk.shown == "EDIT alpha")
        desk.session.documentController.primary.textView.undoManager?.undo()
        #expect(desk.shown == "EDIT alpha")
        await opening.value
        #expect(desk.session.fileURL == b)
        #expect(!desk.session.hasUnsavedChanges)
    }

    @Test func undoAndRedoBackToTheSavedTextLeaveNothingUnsaved() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "\u{FEFF}alpha")
        // The text view has no undo manager outside a window.
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentViewController = desk.session.documentController
        await desk.edit(a)
        let undo = try #require(desk.session.documentController.primary.textView.undoManager)
        undo.undo()
        #expect(desk.shown == "alpha")
        #expect(!desk.session.hasUnsavedChanges)
        undo.redo()
        #expect(desk.session.hasUnsavedChanges)
        // A save moves what undo has to get back to.
        desk.session.save()
        undo.undo()
        #expect(desk.session.hasUnsavedChanges)
        undo.redo()
        #expect(!desk.session.hasUnsavedChanges)
    }

    /// A long document takes a while to leave editing, and can be typed into and saved until it has.
    @Test(.timeLimit(.minutes(5)), arguments: [(false, "b.md"), (true, "b.md"), (false, "a.md")])
    func aSaveOverAHazardGoesThroughWhileTheDocumentIsBeingReplaced(fromAPrompt: Bool, by name: String) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", String(repeating: "\n", count: 80_000))
        _ = try desk.file("b.md", "bravo")
        let next = desk.folder.appendingPathComponent(name)
        // The text view has no undo manager outside a window.
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentViewController = desk.session.documentController
        await desk.edit(a)
        desk.session.save()
        _ = try desk.file("a.md", "theirs")
        let opening = desk.session.request(next)
        let undo = try #require(desk.session.documentController.primary.textView.undoManager)
        // Leaving editing takes a few turns, which `wait` would sleep through.
        for _ in 0..<20_000 where undo.canUndo {
            await Task.yield()
        }
        try #require(!undo.canUndo && desk.session.isEditing)
        desk.type("MORE ")
        desk.answers.unsaved = .save
        desk.answers.savesAnyway = true
        if fromAPrompt {
            #expect(desk.session.mayDiscardDocument())
        } else {
            desk.session.save()
        }
        #expect(desk.onDisk(a)?.hasPrefix("MORE EDIT ") == true)
        #expect(!desk.session.hasUnsavedChanges)
        await opening.value
        #expect(desk.session.fileURL == next)
        #expect(desk.shown == desk.onDisk(next))
    }

    @Test func aFailedSaveGoesNoFurther() async throws {
        let desk = try Desk()
        let a = try desk.file("inner/a.md", "alpha"), b = try desk.file("b.md", "bravo")
        await desk.edit(a)
        try FileManager.default.removeItem(at: a.deletingLastPathComponent())
        desk.answers.unsaved = .save
        #expect(!desk.session.mayDiscardDocument())
        await desk.session.open(b)
        #expect(desk.session.errorMessage != nil)
        #expect(desk.session.fileURL == a)
        #expect(desk.shown == "EDIT alpha")
        #expect(desk.session.hasUnsavedChanges)
    }

    @Test(arguments: [
        (DocumentFile.Hazards.changedOutside, false, false),
        (DocumentFile.Hazards.changedOutside, false, true),
        (DocumentFile.Hazards.changedOutside, true, false),
        (DocumentFile.Hazards.readOnly, false, true),
        (DocumentFile.Hazards([.changedOutside, .readOnly]), false, true),
    ])
    func savingOverAHazardAsks(hazards: DocumentFile.Hazards, opening: Bool, saves: Bool) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        await desk.edit(a)
        if hazards.contains(.changedOutside) { _ = try desk.file("a.md", "theirs") }
        let mode = hazards.contains(.readOnly) ? 0o444 : 0o644
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: a.path)
        let before = desk.onDisk(a)
        desk.answers.savesAnyway = saves
        if opening {
            desk.answers.unsaved = .save
            await desk.session.open(b)
        } else {
            desk.session.save()
        }
        #expect(desk.answers.asked == (opening ? [.unsaved("a.md")] : []) + [.saveAnyway("a.md", hazards)])
        #expect(desk.onDisk(a) == (saves ? "EDIT alpha" : before))
        #expect(try FileManager.default.attributesOfItem(atPath: a.path)[.posixPermissions] as? Int == mode)
        #expect(desk.session.hasUnsavedChanges == !saves)
        #expect(desk.session.fileURL == a)
        #expect(desk.shown == "EDIT alpha")
    }

    @Test func aHazardThatArisesWhileAskingIsAskedAboutToo() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        try FileManager.default.setAttributes([.posixPermissions: 0o444], ofItemAtPath: a.path)
        await desk.edit(a)
        desk.answers.savesAnyway = true
        // The closures hold the desk that holds them.
        defer { desk.answers.whileAsking = {} }
        desk.answers.whileAsking = {
            _ = try? desk.file("a.md", "theirs")
            desk.answers.whileAsking = { desk.answers.savesAnyway = false }
        }
        desk.session.save()
        #expect(desk.answers.asked == [
            .saveAnyway("a.md", .readOnly), .saveAnyway("a.md", [.changedOutside, .readOnly]),
        ])
        #expect(desk.onDisk(a) == "theirs")
    }

    @Test(arguments: Obstacle.allCases)
    func aSaveThatNoAnswerCouldAllowFailsWithoutAsking(_ obstacle: Obstacle) async throws {
        let desk = try Desk()
        let a = try desk.file("inner/a.md", "alpha")
        let folder = a.deletingLastPathComponent().path
        await desk.edit(a)
        switch obstacle {
        case .locked:
            #expect(chflags(a.path, UInt32(UF_IMMUTABLE)) == 0)
        case .readOnlyInAnUnwritableFolder:
            #expect(chmod(a.path, 0o444) == 0 && chmod(folder, 0o555) == 0)
        case .unreadable:
            #expect(chmod(a.path, 0) == 0)
        case .replacedByAFolder:
            try FileManager.default.removeItem(at: a)
            _ = try desk.file("inner/a.md/kept.md", "theirs")
        }
        defer {
            _ = chflags(a.path, 0)
            _ = chmod(folder, 0o755)
        }
        desk.answers.savesAnyway = true
        desk.session.save()
        _ = chmod(a.path, 0o755)
        #expect(desk.answers.asked.isEmpty)
        let reason = switch obstacle {
        case .locked: "locked"
        // The system words this one, in the reader's language.
        case .readOnlyInAnUnwritableFolder:
            CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: a.path]).localizedDescription
        case .unreadable, .replacedByAFolder: "can’t be read"
        }
        #expect(desk.session.errorMessage?.contains(reason) == true)
        if obstacle == .replacedByAFolder {
            #expect(desk.onDisk(a.appendingPathComponent("kept.md")) == "theirs")
        } else {
            #expect(desk.onDisk(a) == "alpha")
        }
        #expect(desk.session.hasUnsavedChanges)
    }

    @Test func aByteOrderMarkStaysInTheFileAndOutOfTheText() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "\u{FEFF}alpha")
        await desk.edit(a)
        #expect(desk.shown == "EDIT alpha")
        desk.session.save()
        #expect(try Data(contentsOf: a) == Data("\u{FEFF}EDIT alpha".utf8))
        desk.type("MORE ")
        desk.session.save()
        #expect(desk.answers.asked.isEmpty)
        // Losing the mark elsewhere is a change like any.
        try Data("MORE EDIT alpha".utf8).write(to: a)
        desk.type("LAST ")
        desk.session.save()
        #expect(desk.answers.asked == [.saveAnyway("a.md", .changedOutside)])
    }

    @Test(arguments: Route.allCases)
    func savingWritesTheSameFileDirectlyOrThroughLinks(_ route: Route) async throws {
        let desk = try Desk()
        var target = try desk.file("deep/target.md", "alpha")
        let created = Date(timeIntervalSince1970: 1_000_000_000)
        try FileManager.default.setAttributes([.posixPermissions: 0o700, .creationDate: created], ofItemAtPath: target.path)
        #expect(setxattr(target.path, "test.note", "kept", 4, 0, 0) == 0)
        let flags = UInt32(UF_HIDDEN | UF_NODUMP)
        #expect(chflags(target.path, flags) == 0)
        try (target as NSURL).setResourceValue(["Draft"], forKey: .tagNamesKey)
        let (name, links): (String, [(String, String)]) = switch route {
        case .direct: ("deep/target.md", [])
        case .chain: ("a.md", [("a.md", desk.folder.path + "/deep/b.md"), ("deep/b.md", "target.md")])
        case .climbingOutOfALinkedFolder: ("short/a.md", [("short", "deep/inner"), ("deep/inner/a.md", "../target.md")])
        case .targetGone: ("a.md", [("a.md", "deep/target.md")])
        }
        for (link, destination) in links { try desk.link(link, to: destination) }
        let opened = desk.folder.appendingPathComponent(name)
        await desk.edit(opened)
        if route == .targetGone { try FileManager.default.removeItem(at: target) }
        desk.session.save()
        desk.type("MORE ")
        desk.session.save()
        #expect(desk.answers.asked.isEmpty)
        #expect(desk.onDisk(target) == "MORE EDIT alpha")
        for (link, destination) in links {
            let path = desk.folder.appendingPathComponent(link).path
            #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == destination)
        }
        #expect(desk.session.fileURL == opened)
        if route != .targetGone {
            target.removeAllCachedResourceValues()
            let attributes = try FileManager.default.attributesOfItem(atPath: target.path)
            #expect(attributes[.posixPermissions] as? Int == 0o700)
            #expect(attributes[.creationDate] as? Date == created)
            #expect(getxattr(target.path, "test.note", nil, 0, 0, 0) == 4)
            var status = stat()
            #expect(stat(target.path, &status) == 0 && status.st_flags & flags == flags)
            #expect(try target.resourceValues(forKeys: [.tagNamesKey]).tagNames == ["Draft"])
        }
        _ = try desk.file("deep/target.md", "theirs")
        desk.type("LAST ")
        desk.session.save()
        #expect(desk.answers.asked == [.saveAnyway(opened.lastPathComponent, .changedOutside)])
        #expect(desk.onDisk(target) == "theirs")
    }
}
