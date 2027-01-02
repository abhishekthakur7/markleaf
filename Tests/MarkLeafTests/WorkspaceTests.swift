import AppKit
import MarkdownEditor
import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

enum Keeping: CaseIterable {
    case notAtAll, doubleClickingTheFile, doubleClickingTheTab, typing
}

enum Asking: CaseIterable {
    case opening, previewingInANewTab, previewingInThePreviewTab
}

@MainActor
struct WorkspaceTests {
    private func names(_ workspace: Workspace) -> [String] {
        workspace.tabs.map { $0.name ?? "" }
    }

    @Test(.timeLimit(.minutes(5)), arguments: Keeping.allCases)
    func theNextFileLookedAtTakesThePreviewTabUnlessItWasKept(_ keeping: Keeping) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        await workspace.preview(a)
        #expect(workspace.isPreview(workspace.front))
        switch keeping {
        case .notAtAll: break
        case .doubleClickingTheFile: await workspace.keep(a)
        case .doubleClickingTheTab: workspace.keep(workspace.front)
        case .typing: await desk.edit(workspace.front)
        }
        await workspace.preview(b)
        #expect(names(workspace) == (keeping == .notAtAll ? ["b.md"] : ["a.md", "b.md"]))
        #expect(workspace.preview === workspace.tabs.last)
        #expect(workspace.front === workspace.preview)
        #expect(desk.answers.asked.isEmpty)
    }

    /// A second click keeps the tab before the typing does, and the file it asked for stays kept.
    @Test(.timeLimit(.minutes(5)), arguments: [false, true])
    func typingWhileTheNextFileLoadsShowsItInAnotherTab(isKeptByASecondClick: Bool) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        await workspace.preview(a)
        let edited = workspace.front
        await edited.setEditing(true)
        desk.disk.held = ["b.md"]
        let opening = Task { await workspace.preview(b) }
        let reader = try await desk.disk.reader(of: "b.md")
        desk.disk.held = []
        if isKeptByASecondClick {
            Task { await workspace.keep(b) }
            try await wait { workspace.preview == nil }
        }
        desk.type("EDIT ", in: edited)
        try await wait { workspace.front.fileURL == b }
        reader.resume()
        await opening.value
        #expect(names(workspace) == ["a.md", "b.md"])
        #expect(edited.fileURL == a)
        #expect(edited.documentController.text == "EDIT alpha")
        #expect(workspace.isPreview(workspace.front) == !isKeptByASecondClick)
        #expect(desk.answers.asked.isEmpty)
    }

    @Test(.timeLimit(.minutes(5)))
    func typingInADocumentStillLeavingEditModeKeepsItThere() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        // Long enough to be edited beside a preview, which takes time to leave.
        let a = try desk.file("a.md", String(repeating: "\n", count: 80_000))
        let b = try desk.file("b.md", "bravo")
        await workspace.keep(a)
        let edited = workspace.front
        // The text view has no undo manager outside a window.
        let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentViewController = edited.documentController
        await desk.edit(edited)
        edited.save()
        let opening = edited.request(b)
        let undo = try #require(edited.documentController.primary.textView.undoManager)
        // Leaving editing takes a few turns, which `wait` would sleep through.
        for _ in 0..<20_000 where undo.canUndo {
            await Task.yield()
        }
        try #require(!undo.canUndo && edited.isEditing)
        desk.type("MORE ", in: edited)
        await opening.value
        try await wait { workspace.front.fileURL == b }
        #expect(edited.fileURL == a)
        #expect(edited.hasUnsavedChanges)
        #expect(desk.answers.asked.isEmpty)
    }

    /// The marks of both designs' lists of files.
    @Test(.timeLimit(.minutes(5)))
    func aFileIsMarkedByWhatItsTabIs() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let files = try ["a.md", "b.md", "c.md"].map { try desk.file($0, "text") }
        await workspace.open([files[0]])
        await desk.edit(workspace.front)
        await workspace.preview(files[1])
        #expect(files.map { workspace.marks(of: .init(url: $0, isFolder: false)) } == [
            FileMarks(isKept: true, isUnsaved: true), FileMarks(isFront: true, isPreview: true), FileMarks(),
        ])
    }

    @Test(.timeLimit(.minutes(5)), arguments: ["a.md", "alias/a.md"])
    func aFilesRowIsMarkedByItsTabBeforeAndAfterItArrives(openedAs path: String) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        _ = try desk.file("a.md", "alpha")
        try desk.link("alias", to: ".")
        await workspace.open([desk.folder])
        let row = try #require(workspace.folder?.rows.first { $0.entry.name == "a.md" }).entry
        desk.disk.held = ["a.md"]
        let opening = Task { await workspace.preview(desk.folder.appendingPathComponent(path)) }
        let reader = try await desk.disk.reader(of: "a.md")
        #expect(workspace.marks(of: row).isFront)
        reader.resume()
        await opening.value
        #expect(workspace.marks(of: row).isFront)
    }

    @Test(.timeLimit(.minutes(5)), arguments: ["a.md", "link.md", "sub/../a.md"])
    func aFileThatHasATabIsBroughtForwardByAnyPathToIt(path: String) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        _ = try desk.file("sub/c.md", "")
        try desk.link("link.md", to: "a.md")
        await workspace.keep(a)
        await workspace.preview(b)
        await workspace.preview(desk.folder.appendingPathComponent(path))
        #expect(names(workspace) == ["a.md", "b.md"])
        #expect(workspace.front === workspace.tabs[0])
    }

    @Test(.timeLimit(.minutes(5)), arguments: Asking.allCases)
    func aFileThatCannotBeReadLeavesTheTabsAsTheyWereAndIsReported(_ asking: Asking) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha"), b = try desk.file("b.md", "bravo")
        await workspace.keep(a)
        if asking == .previewingInThePreviewTab { await workspace.preview(b) } else { await workspace.keep(b) }
        let preview = workspace.preview
        workspace.select(workspace.tabs[0])
        let missing = desk.folder.appendingPathComponent("missing.md")
        if asking == .opening { await workspace.open([missing]) } else { await workspace.preview(missing) }
        #expect(names(workspace) == ["a.md", "b.md"])
        #expect(workspace.front === workspace.tabs[0])
        #expect(workspace.preview === preview)
        #expect(workspace.errorMessage != nil)
        workspace.dismissError()
        #expect(workspace.errorMessage == nil)
    }

    @Test(.timeLimit(.minutes(5)), arguments: ["mast.jpg", "Art.app"])
    func aFileThatIsNotTextHasATabThatSaysSo(name: String) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let picture = desk.folder.appendingPathComponent(name)
        // A file package is a file to the reader, though a directory on disk.
        if name.hasSuffix(".app") {
            try FileManager.default.createDirectory(at: picture, withIntermediateDirectories: true)
        } else {
            try Data([0xFF, 0xD8]).write(to: picture)
        }
        await workspace.open([picture])
        let tab = workspace.front
        #expect(workspace.folder == nil)
        #expect(tab.pageNotice == .cannotDisplay(name))
        #expect(tab.fileURL == picture)
        #expect(!tab.hasText)
        await tab.setEditing(true)
        #expect(!tab.isEditing)
        let renamed = desk.folder.appendingPathComponent("renamed-\(name)")
        try FileManager.default.moveItem(at: picture, to: renamed)
        await workspace.preview(renamed)
        #expect(workspace.tabs.count == 1)
        #expect(tab.pageNotice == .cannotDisplay(renamed.lastPathComponent))
        #expect(workspace.errorMessage == nil)
    }

    @Test(.timeLimit(.minutes(5)))
    func aFolderAndFilesOpenTogether() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha"), b = try desk.file("notes", "bravo")
        let inner = try desk.file("inner/c.md", "").deletingLastPathComponent()
        await workspace.open([a, inner, b])
        #expect(workspace.folder?.root == inner)
        #expect(names(workspace) == ["a.md", "notes"])
        #expect(workspace.tabs.map(\.kind) == [.markdown, .plainText])
        #expect(workspace.front === workspace.tabs[1])
        #expect(workspace.preview == nil)
    }

    @Test(.timeLimit(.minutes(5)))
    func closingBringsForwardTheNeighbourAndLeavesAnEmptyTabAtTheEnd() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let files = try ["a.md", "b.md", "c.md"].map { try desk.file($0, "text") }
        await workspace.open(files)
        workspace.selectNext()
        #expect(workspace.front.name == "a.md")
        workspace.selectPrevious()
        workspace.selectPrevious()
        #expect(workspace.front.name == "b.md")
        #expect(!workspace.closingFrontTabClosesWindow)
        workspace.close(workspace.front)
        #expect(workspace.front.name == "c.md")
        workspace.close(workspace.front)
        #expect(workspace.front.name == "a.md")
        #expect(workspace.closingFrontTabClosesWindow)
        workspace.close(workspace.front)
        #expect(workspace.tabs.count == 1)
        #expect(workspace.front.pageNotice == .noDocument)
        // With a folder to go on with, only the empty tab stands for the window.
        await workspace.open([desk.folder, files[0]])
        #expect(!workspace.closingFrontTabClosesWindow)
        workspace.close(workspace.front)
        #expect(workspace.closingFrontTabClosesWindow)
    }

    @Test(.timeLimit(.minutes(5)), arguments: [UnsavedChangesChoice.cancel, .discard])
    func closingATabWithUnsavedChangesAsksAboutItInFront(_ choice: UnsavedChangesChoice) async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        await workspace.open([try desk.file("a.md", "alpha"), try desk.file("b.md", "bravo")])
        let edited = workspace.tabs[0]
        await desk.edit(edited)
        desk.answers.unsaved = choice
        #expect(workspace.close(edited) == (choice == .discard))
        #expect(desk.answers.asked == [.unsaved("a.md")])
        #expect(names(workspace) == (choice == .discard ? ["b.md"] : ["a.md", "b.md"]))
        #expect(workspace.front.name == (choice == .discard ? "b.md" : "a.md"))
        #expect(edited.hasUnsavedChanges == (choice == .cancel))
    }

    @Test(.timeLimit(.minutes(5)))
    func closingTheWindowAsksAboutEachUnsavedTabUntilOneIsCancelled() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        await workspace.open(try ["a.md", "b.md", "c.md"].map { try desk.file($0, $0) })
        let (first, second) = (workspace.tabs[0], workspace.tabs[1])
        await desk.edit(first)
        await desk.edit(second)
        // The closures hold the desk that holds them.
        defer { desk.answers.whileAsking = {} }
        desk.answers.whileAsking = {
            desk.answers.unsaved = desk.answers.asked.count == 1 ? .discard : .cancel
            // No second question goes up over the first.
            #expect(!workspace.mayCloseWindow())
            #expect(!workspace.close(workspace.tabs[2]))
        }
        #expect(!workspace.mayCloseWindow())
        #expect(desk.answers.asked == [.unsaved("a.md"), .unsaved("b.md")])
        #expect(workspace.front === second)
        #expect(second.hasUnsavedChanges)
        try await wait { first.documentController.text == "a.md" }
        desk.answers.whileAsking = {}
        desk.answers.unsaved = .discard
        #expect(workspace.mayCloseWindow())
    }

    @Test(.timeLimit(.minutes(5)))
    func aTabWhoseFileIsAskedForWhileItIsBeingClosedStays() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha")
        await workspace.open([a, try desk.file("b.md", "bravo")])
        let edited = workspace.tabs[0]
        await desk.edit(edited)
        desk.answers.unsaved = .discard
        var opening: Task<Void, Never>?
        // The closures hold the desk that holds them.
        defer { desk.answers.whileAsking = {} }
        desk.answers.whileAsking = {
            opening = Task { await workspace.open([a]) }
            let deadline = Date(timeIntervalSinceNow: 10)
            while desk.disk.reads["a.md"] == 1, Date() < deadline {
                RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.001))
            }
        }
        await fromTheRunLoop { _ = workspace.close(edited) }
        try await #require(opening).value
        #expect(names(workspace) == ["a.md", "b.md"])
        #expect(workspace.front === edited)
        #expect(edited.documentController.text == "alpha")
    }

    @Test(.timeLimit(.minutes(5)))
    func aTabLeftWithNothingByACancelledQuitGoes() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha")
        await workspace.open([a, try desk.file("b.md", "bravo")])
        for tab in workspace.tabs {
            await desk.edit(tab)
        }
        try FileManager.default.removeItem(at: a)
        // The closures hold the desk that holds them.
        defer { desk.answers.whileAsking = {} }
        desk.answers.whileAsking = { desk.answers.unsaved = desk.answers.asked.count == 1 ? .discard : .cancel }
        #expect(!workspace.mayCloseWindow())
        try await wait { workspace.tabs.count == 1 }
        #expect(names(workspace) == ["b.md"])
        #expect(workspace.front === workspace.tabs[0])
        #expect(workspace.errorMessage != nil)
    }

    @Test(.timeLimit(.minutes(5)))
    func aChangeOfTypeReachesEveryTab() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        await workspace.open([try desk.file("a.md", "alpha"), try desk.file("b.md", "bravo")])
        var style = DocumentStyle(design: .editorial)
        style.textSize = 23
        workspace.style = style
        for _ in workspace.tabs {
            workspace.selectNext()
            #expect(workspace.front.documentController.style == style)
        }
        await workspace.preview(try desk.file("c.md", "charlie"))
        #expect(workspace.front.documentController.style == style)
    }

    @Test(.timeLimit(.minutes(5)))
    func aFileAskedForBringsUpTheWindowAndAReloadDoesNot() async throws {
        let desk = try Desk()
        let workspace = desk.workspace
        let a = try desk.file("a.md", "alpha")
        var isUp = false
        workspace.showWindow = { isUp = true }
        desk.disk.held = ["a.md"]
        let opening = Task { await workspace.open([a]) }
        let reader = try await desk.disk.reader(of: "a.md")
        #expect(isUp)
        // Closed while the file is on its way.
        isUp = false
        reader.resume()
        await opening.value
        #expect(isUp)
        desk.disk.held = []
        await desk.edit(workspace.front)
        isUp = false
        desk.answers.unsaved = .discard
        #expect(workspace.mayCloseWindow())
        try await wait { workspace.front.documentController.text == "alpha" }
        #expect(!isUp)
    }

    /// Six tabs of one width, of which three fit beside the menu.
    @Test(arguments: [
        (room: 600.0, front: 5, first: 0, shown: 0..<6),
        (350, 0, 0, 0..<3),
        // The run moves no further than the front tab takes it, to either side, and else stays.
        (350, 5, 0, 3..<6),
        (350, 1, 3, 1..<4),
        (350, 3, 2, 2..<5),
        // Not even one tab fits.
        (120, 5, 0, 5..<6),
    ])
    func theFrontTabIsAlwaysAmongThoseShown(_ tabs: (room: Double, front: Int, first: Int, shown: Range<Int>)) {
        let widths = Array(repeating: CGFloat(100), count: 6)
        #expect(TabFit.shown(widths: widths, room: tabs.room, more: 50, front: tabs.front, first: tabs.first) == tabs.shown)
    }

    @Test(arguments: [
        ("a.md", DocumentKind.markdown), ("a.MARKDOWN", .markdown), ("a.mdown", .markdown), ("a.Mkd", .markdown),
        ("a.txt", .plainText), ("Makefile", .plainText), ("md", .plainText),
    ])
    func aFilesNameSaysWhatItIs(name: String, kind: DocumentKind) {
        #expect(DocumentKind(fileAt: URL(fileURLWithPath: "/tmp/\(name)")) == kind)
    }
}
