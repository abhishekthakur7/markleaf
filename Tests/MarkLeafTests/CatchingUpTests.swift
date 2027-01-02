import AppKit
import Foundation
import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

enum Occasion: CaseIterable {
    case clickingTheFile, doubleClickingTheFile, bringingTheTabForward, comingBackToTheApp
}

enum Move: CaseIterable {
    case renamed, respelled, toAnotherFolder, renamedAfterAnotherApplicationSavedIt

    var newName: String {
        switch self {
        case .renamed, .renamedAfterAnotherApplicationSavedIt: "b.md"
        case .respelled: "A.md"
        case .toAnotherFolder: "moved/a.md"
        }
    }
}

@MainActor
struct CatchingUpTests {
    private func move(_ file: URL, to destination: URL) throws {
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        // `FileManager` takes a change of case alone for a file already there.
        try #require(rename(file.path, destination.path) == 0)
    }

    @Test(.timeLimit(.minutes(5)), arguments: Occasion.allCases)
    func aTabShowsWhatWasWrittenToItsFileOutside(_ occasion: Occasion) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha")
        await workspace.open([a, try desk.file("b.md", "bravo")])
        let tab = workspace.tabs[0]
        await tab.setEditing(true)
        if occasion != .bringingTheTabForward { await workspace.select(tab)?.value }
        _ = try desk.file("a.md", "theirs")
        switch occasion {
        case .clickingTheFile: await workspace.preview(a)
        case .doubleClickingTheFile: await workspace.keep(a)
        case .bringingTheTabForward: await workspace.select(tab)?.value
        case .comingBackToTheApp: workspace.catchUp()
        }
        try await wait { tab.documentController.text == "theirs" && tab.isEditing }
        #expect(workspace.front === tab)
        #expect(!tab.hasUnsavedChanges)
        #expect(desk.answers.asked.isEmpty)
    }

    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
    func catchingUpLeavesUnsavedEditsAndAMissingFilesTextAlone(isDeleted: Bool) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha")
        await workspace.open([a])
        if isDeleted {
            try FileManager.default.removeItem(at: a)
        } else {
            await desk.edit(workspace.front)
            _ = try desk.file("a.md", "theirs")
        }
        await workspace.preview(a)
        #expect(workspace.front.documentController.text == (isDeleted ? "alpha" : "EDIT alpha"))
        #expect(workspace.front.fileURL == a)
        #expect(workspace.front.hasUnsavedChanges == !isDeleted)
        #expect(workspace.errorMessage == nil)
        #expect(desk.answers.asked.isEmpty)
    }

    @Test(.timeLimit(.minutes(5)))
    func typingWhileAFileIsBeingCaughtUpWithKeepsWhatWasTyped() async throws {
        let desk = try Desk(patience: .zero)
        await desk.session.open(try desk.file("a.md", "alpha"))
        await desk.session.setEditing(true)
        _ = try desk.file("a.md", "theirs")
        desk.disk.held = ["a.md"]
        let catchingUp = try #require(desk.session.catchUp())
        let reader = try await desk.disk.reader(of: "a.md")
        // Nobody asked for the file, so it is not announced however long it takes.
        try await Task.sleep(for: .milliseconds(20))
        #expect(desk.session.pageNotice == nil)
        desk.type("EDIT ")
        reader.resume()
        await catchingUp.value
        #expect(desk.shown == "EDIT alpha")
        #expect(desk.session.hasUnsavedChanges)
        #expect(desk.answers.asked.isEmpty)
    }

    @Test(.timeLimit(.minutes(5)), arguments: Move.allCases)
    func aTabGoesWhereItsFileWasMoved(_ how: Move) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha")
        let moved = desk.folder.appendingPathComponent(how.newName)
        await workspace.open([a])
        let tab = workspace.front
        await desk.edit(tab)
        // A save puts a new file in the old one's place, which is the one to follow.
        tab.save()
        desk.type("MORE ", in: tab)
        if how == .renamedAfterAnotherApplicationSavedIt {
            _ = try desk.file("a.md", "EDIT alpha")
            workspace.catchUp()
        }
        try move(a, to: moved)
        await workspace.preview(moved)
        #expect(workspace.tabs.count == 1)
        #expect(tab.fileURL == moved)
        #expect(tab.title == "\(moved.lastPathComponent) — Edited")
        #expect(tab.documentController.text == "MORE EDIT alpha")
        #expect(workspace.marks(of: .init(url: moved, isFolder: false)).isFront)
        tab.save()
        #expect(desk.answers.asked.isEmpty)
        #expect(desk.onDisk(moved) == "MORE EDIT alpha")
        let files = try FileManager.default.subpathsOfDirectory(atPath: desk.folder.path).filter { $0.hasSuffix(".md") }
        #expect(files == [how.newName])
    }

    @Test(.timeLimit(.minutes(5)))
    func savingRightAfterARenameWritesTheNewName() async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha"), b = desk.folder.appendingPathComponent("b.md")
        await desk.edit(a)
        try move(a, to: b)
        desk.session.save()
        #expect(desk.answers.asked.isEmpty)
        #expect(desk.onDisk(b) == "EDIT alpha")
        #expect(desk.onDisk(a) == nil)
        #expect(desk.session.fileURL == b)
    }

    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
    func aFilePutInTheTrashOrReplacedIsNotFollowed(isTrashed: Bool) async throws {
        let desk = try Desk()
        let a = try desk.file("a.md", "alpha")
        await desk.edit(a)
        var gone = desk.folder.appendingPathComponent("b.md")
        if isTrashed {
            var trashed: NSURL?
            try FileManager.default.trashItem(at: a, resultingItemURL: &trashed)
            gone = try #require(trashed) as URL
        } else {
            try move(a, to: gone)
            _ = try desk.file("a.md", "theirs")
        }
        defer { try? FileManager.default.removeItem(at: gone) }
        desk.session.save()
        #expect(desk.answers.asked == (isTrashed ? [] : [.saveAnyway("a.md", .changedOutside)]))
        #expect(desk.onDisk(a) == (isTrashed ? "EDIT alpha" : "theirs"))
        #expect(desk.session.fileURL == a)
    }

    @Test(.timeLimit(.minutes(5)))
    func aTabBehindHasItsNewNameOnReturnAndIsShownAsThatSaysItIs() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha"), renamed = desk.folder.appendingPathComponent("a.txt")
        await workspace.open([a, try desk.file("b.md", "bravo")])
        try move(a, to: renamed)
        workspace.catchUp()
        #expect(workspace.marks(of: .init(url: renamed, isFolder: false)).isKept)
        let tab = workspace.tabs[0]
        await workspace.select(tab)?.value
        #expect(tab.kind == .plainText)
        #expect(tab.documentController.primary.kind == .plainText)
    }

    @Test(.timeLimit(.minutes(5)))
    func picturesAreFoundBesideAFileThatWasMovedWithThem() async throws {
        let desk = try Desk()
        let a = try desk.file("old/a.md", "![](picture.png)\n")
        let bitmap = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        let picture = a.deletingLastPathComponent().appendingPathComponent("picture.png")
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: picture)
        let pane = desk.session.documentController.primary
        // A picture is decoded only once it is in view, which takes a window.
        desk.session.documentController.view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        let window = ClickWindow(holding: desk.session.documentController.view)
        defer { window.contentView = nil }
        await desk.session.open(a)
        let moved = desk.folder.appendingPathComponent("new")
        try move(a.deletingLastPathComponent(), to: moved)
        await desk.session.catchUp()?.value
        let found = ImageCache.FileVersion(moved.appendingPathComponent("picture.png"))
        try await wait {
            pane.viewport.layOut()
            pane.textView.displayIfNeeded()
            return ImageCache.shared.cachedImage(of: found) != nil
        }
    }
}
