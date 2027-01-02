import Foundation
import MarkdownEditor
import Observation

/// What a window holds: the folder it has open, if any, and the files open in tabs, one of them in front.
@MainActor
@Observable
final class Workspace {
    private typealias Opening = (tab: DocumentSession, task: Task<Void, Never>)

    private(set) var folder: FolderTree?
    /// In the order the tab row shows them. Never empty: with nothing open it holds one empty session.
    private(set) var tabs: [DocumentSession]
    private(set) var front: DocumentSession
    /// The tab the next file looked at takes over. It is always the last.
    private(set) var preview: DocumentSession?
    /// How every document is set. A tab behind takes it up as it comes forward, so that a change of
    /// type does not set every open document anew.
    @ObservationIgnored var style = DocumentStyle(design: .native) {
        didSet { dress(front) }
    }
    @ObservationIgnored var topFadeHeight: CGFloat = 0 {
        didSet { dress(front) }
    }
    /// Brings up the window, which the reader may have closed.
    @ObservationIgnored var showWindow: () -> Void = {}
    private let questions: QuestionGate
    private let makeSession: () -> DocumentSession

    init(
        prompts: any ReaderPrompts = AlertPrompts(),
        patience: Duration = .milliseconds(500),
        read: @escaping DocumentSession.Read = DocumentSession.readFromDisk
    ) {
        let questions = QuestionGate()
        self.questions = questions
        makeSession = { DocumentSession(prompts: prompts, questions: questions, patience: patience, read: read) }
        let empty = makeSession()
        tabs = [empty]
        front = empty
        adopt(empty)
    }

    /// What the tabs' documents could not do, until dismissed.
    var errorMessage: String? {
        let messages = tabs.compactMap(\.errorMessage)
        return messages.isEmpty ? nil : messages.joined(separator: "\n\n")
    }

    func dismissError() {
        for tab in tabs {
            tab.errorMessage = nil
        }
    }

    func isPreview(_ tab: DocumentSession) -> Bool {
        preview === tab
    }

    /// What the lists of files mark an entry with.
    func marks(of entry: FolderTree.Entry) -> FileMarks {
        guard !entry.isFolder, let tab = tab(showing: entry.url) else { return FileMarks() }
        let isPreview = isPreview(tab)
        return FileMarks(
            isFront: tab === front, isPreview: isPreview, isKept: !isPreview, isUnsaved: tab.hasUnsavedChanges
        )
    }

    private func tab(showing url: URL) -> DocumentSession? {
        // The paths are compared first, as asking the file system about every row would be slow.
        let path = url.path, name = url.lastPathComponent
        return tabs.first { $0.targetURL?.path == path } ?? tabs.first { tab in
            tab.targetURL.map { $0.lastPathComponent == name && DocumentFile.isSameFile($0, url) } ?? false
        }
    }

    /// The name of the folder the tab's file is in, if another tab's file has the same name.
    func folderName(of tab: DocumentSession) -> String? {
        guard let name = tab.name, tabs.contains(where: { $0 !== tab && $0.name == name }) else { return nil }
        return tab.targetURL?.deletingLastPathComponent().lastPathComponent
    }

    /// An open the reader asks for other than in the window. A folder becomes the window's folder, the
    /// last if there are several, and every file gets a tab that stays, the last of them in front.
    func open(_ urls: [URL]) async {
        guard !urls.isEmpty else { return }
        showWindow()
        var files: [URL] = []
        var root: URL?
        for url in urls {
            if FolderListing.isFolder(url) {
                root = url
            } else {
                files.append(url)
            }
        }
        if let root {
            show(folder: root)
        }
        let previous = front
        let openings = files.map { url in
            if let tab = tab(of: url) {
                keep(tab)
                return opening(url, in: tab)
            }
            return opening(url, in: addTab())
        }
        await finish(openings, otherwise: previous)
        // It may have been closed while the files were on their way.
        showWindow()
    }

    /// Shows the file without committing to it: in its own tab if it has one, else in the preview tab.
    func preview(_ url: URL) async {
        if let tab = tab(of: url) { return await select(tab, showing: url) }
        let previous = front
        let tab = preview ?? addTab()
        preview = tab
        await finish([opening(url, in: tab)], otherwise: previous)
    }

    /// Shows the file in a tab that stays.
    func keep(_ url: URL) async {
        if let tab = tab(of: url) {
            keep(tab)
            return await select(tab, showing: url)
        }
        let previous = front
        await finish([opening(url, in: addTab())], otherwise: previous)
    }

    func keep(_ tab: DocumentSession) {
        if preview === tab {
            preview = nil
        }
    }

    /// Brings the tab forward, caught up with its file. The task, if there is one, ends when the file
    /// has been read.
    @discardableResult
    func select(_ tab: DocumentSession) -> Task<Void, Never>? {
        guard index(of: tab) != nil else { return nil }
        dress(tab)
        front = tab
        let catchingUp = tab.catchUp()
        revealFront()
        return catchingUp
    }

    /// For the reader's return to the app, as files can have changed while they were in another.
    func catchUp() {
        for tab in tabs {
            tab.followFile()
        }
        front.catchUp()
        folder?.refresh()
    }

    func selectNext() {
        step(by: 1)
    }

    func selectPrevious() {
        step(by: -1)
    }

    /// Whether there are tabs to tell apart or go between: several, or a file with a folder of others
    /// beside it.
    var showsTabs: Bool {
        tabs.count > 1 || folder != nil && !front.isEmpty
    }

    /// With no tabs to go on with, closing the front one is closing the window.
    var closingFrontTabClosesWindow: Bool {
        !showsTabs
    }

    /// Closes the tab, unless the reader keeps it for its unsaved changes, or asks for its file again while
    /// being asked about them.
    @discardableResult
    func close(_ tab: DocumentSession) -> Bool {
        guard !questions.isAsking, index(of: tab) != nil else { return false }
        if tab.hasUnsavedChanges {
            select(tab)
        }
        let wasAwaited = tab.arrival != nil
        guard tab.mayDiscardDocument(), wasAwaited || tab.arrival == nil else { return false }
        remove(tab)
        return true
    }

    /// Whether the window may be closed, or the app quit. Each tab with unsaved changes is brought forward
    /// and asked about, until the reader cancels.
    func mayCloseWindow() -> Bool {
        guard !questions.isAsking else { return false }
        for tab in tabs {
            if tab.hasUnsavedChanges {
                select(tab)
            }
            // Also takes the edits given up out of the document, which stays if a later tab is cancelled.
            guard tab.mayCloseWindow() else { return false }
            // The file read over edits given up may be gone, and the tab then has to go too.
            if let arrival = tab.arrival {
                Task { await finish([(tab, arrival)], otherwise: tab) }
            }
        }
        return true
    }

    private func index(of tab: DocumentSession) -> Int? {
        tabs.firstIndex { $0 === tab }
    }

    /// The tab that has the file, or else the one still showing it on its way to another.
    private func tab(of url: URL) -> DocumentSession? {
        // A file that was moved is looked for where it is now.
        for tab in tabs {
            tab.followFile()
        }
        func isOfURL(_ other: URL?) -> Bool {
            other.map { DocumentFile.isSameFile($0, url) } ?? false
        }
        return tabs.first { isOfURL($0.targetURL) } ?? tabs.first { isOfURL($0.fileURL) }
    }

    /// A tab for a file that none has: the empty one if that is all there is, else a new one.
    private func addTab() -> DocumentSession {
        if tabs.count == 1, front.isEmpty { return front }
        let tab = makeSession()
        adopt(tab)
        tabs.insert(tab, at: preview.flatMap(index) ?? tabs.endIndex)
        return tab
    }

    private func adopt(_ tab: DocumentSession) {
        tab.onEdit = { [weak self, weak tab] in
            if let tab {
                self?.keepEdited(tab)
            }
        }
        dress(tab)
    }

    /// A tab typed in stays with its document, so a file on its way to it is shown in another.
    private func keepEdited(_ tab: DocumentSession) {
        let wasPreview = isPreview(tab)
        keep(tab)
        guard let url = tab.withdrawRequest() else { return }
        // Not from inside the text view's own edit.
        Task { wasPreview ? await preview(url) : await keep(url) }
    }

    private func dress(_ tab: DocumentSession) {
        let controller = tab.documentController
        if controller.style != style {
            controller.style = style
        }
        if controller.topFadeHeight != topFadeHeight {
            controller.topFadeHeight = topFadeHeight
        }
    }

    private func opening(_ url: URL, in tab: DocumentSession) -> Opening {
        let task = tab.request(url)
        select(tab)
        return (tab, task)
    }

    private func finish(_ openings: [Opening], otherwise previous: DocumentSession) async {
        for opening in openings {
            await opening.task.value
        }
        let arrived = openings.map(\.tab).last { !$0.isEmpty && !$0.didNotArrive }
        for (tab, _) in openings {
            if tab.isEmpty {
                remove(tab, bringingForward: arrived ?? previous)
            } else if tab === front, tab.didNotArrive {
                // It still has its last file, which is not what it was brought forward for.
                select(arrived ?? previous)
            }
        }
    }

    /// Brings forward the tab that has the file. One on its way to another file stays with this one.
    private func select(_ tab: DocumentSession, showing url: URL) async {
        let catchingUp = select(tab)
        if let target = tab.targetURL, !DocumentFile.isSameFile(target, url) {
            await tab.open(url)
        } else {
            await catchingUp?.value
        }
    }

    /// If the tab is in front, `successor` takes its place there, or else its neighbour.
    private func remove(_ tab: DocumentSession, bringingForward successor: DocumentSession? = nil) {
        guard let index = index(of: tab) else { return }
        keep(tab)
        tabs.remove(at: index)
        if tabs.isEmpty {
            let empty = tab.isEmpty ? tab : makeSession()
            adopt(empty)
            tabs = [empty]
        }
        if front === tab {
            select(successor.flatMap { self.index(of: $0) == nil ? nil : $0 } ?? tabs[min(index, tabs.count - 1)])
        }
        // Why a file did not arrive is still to be said when its tab is gone.
        if self.index(of: tab) == nil, let message = tab.errorMessage {
            front.errorMessage = [front.errorMessage, message].compactMap(\.self).joined(separator: "\n\n")
        }
    }

    private func step(by offset: Int) {
        guard let index = index(of: front) else { return }
        select(tabs[(index + offset + tabs.count) % tabs.count])
    }

    private func show(folder root: URL) {
        if let folder, DocumentFile.isSameFile(folder.root, root) { return }
        folder = FolderTree(root: root)
        revealFront()
    }

    private func revealFront() {
        if let url = front.targetURL {
            folder?.reveal(url)
        }
    }
}
