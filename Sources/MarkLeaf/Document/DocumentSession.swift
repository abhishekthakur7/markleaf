import Combine
import Foundation
import MarkdownEditor
import Observation

/// What the page says in place of a document, or over it.
enum PageNotice: Equatable {
    case noDocument
    case opening(String)
    /// A file that is not text.
    case cannotDisplay(String)
}

/// One document from opening to closing: the file it shows, whether it is being edited, and what
/// becomes of its changes.
@MainActor
@Observable
final class DocumentSession {
    /// What the text on screen has that the file does not.
    private enum Changes: Equatable {
        case none
        /// The reader has neither saved them nor given them up. `overGivenUp`: the text also still
        /// has edits that were given up before these were typed.
        case unsaved(overGivenUp: Bool)
        /// The reader gave them up, and the text holding them is still on screen. Typing makes them
        /// `unsaved` again, along with what is typed.
        case givenUp

        /// Until the text is saved or replaced, reading the file again is what rids it of these.
        var holdsGivenUpEdits: Bool {
            self == .givenUp || self == .unsaved(overGivenUp: true)
        }
    }

    typealias Contents = (file: DocumentFile, text: String)
    typealias Read = @Sendable (URL) async throws -> Contents

    private enum Source {
        case text(DocumentFile)
        /// A file that is not text, with nothing in it to read, edit or save.
        case notText(DocumentFile.Location)
    }

    nonisolated static let readFromDisk: Read = { url in
        // A read can stall for as long as a network share does, and others are started
        // meanwhile, so each takes a thread that may block, not one of the few that tasks share.
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try DocumentFile.read(url) })
            }
        }
    }

    let documentController = DocumentViewController()
    private var source: Source?
    private(set) var isEditing = false
    private var changes = Changes.none
    var errorMessage: String?
    /// Called after every change the reader makes to the text.
    @ObservationIgnored var onEdit: () -> Void = {}
    /// How the text on screen is shown, which the file's name said when it was read.
    private(set) var kind = DocumentKind.markdown
    /// The file asked for last, until it is shown or given up. `isCatchUp`: nobody asked for it, it
    /// is the file shown being read again in case it has changed.
    private var pendingOpen: (url: URL, isSlow: Bool, isCatchUp: Bool)?
    private let prompts: any ReaderPrompts
    private let questions: QuestionGate
    private let read: Read
    /// How long an open goes unremarked, so that a quick one does not flash a notice.
    private let patience: Duration
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var savesMade = 0
    @ObservationIgnored private var requestedURL: URL?
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// Whether the file asked for last could not be read, and what is shown is not it.
    @ObservationIgnored private(set) var didNotArrive = false
    @ObservationIgnored private var undoing: AnyCancellable?
    /// The read `opening` is waiting for. Finishing it ends the wait, and what is read is dropped.
    @ObservationIgnored private var awaitedRead: AsyncStream<Result<Contents, any Error>>.Continuation?
    /// Set while the document is being taken away, and cannot be set to editing.
    @ObservationIgnored private var isReplacing = false

    init(
        prompts: any ReaderPrompts,
        questions: QuestionGate = QuestionGate(),
        patience: Duration,
        read: @escaping Read
    ) {
        self.prompts = prompts
        self.questions = questions
        self.patience = patience
        self.read = read
        documentController.onChange = { [weak self] in
            guard let self else { return }
            changes = .unsaved(overGivenUp: changes.holdsGivenUpEdits)
            onEdit()
        }
        let history = documentController.undoManager
        undoing = NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange, object: history)
            .merge(with: NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange, object: history))
            .sink { [weak self] _ in
                MainActor.assumeIsolated { self?.noticeSavedText() }
            }
    }

    /// Undo and redo can bring back the text the file holds.
    private func noticeSavedText() {
        guard hasUnsavedChanges, let file, file.holds(documentController.text) else { return }
        changes = .none
    }

    private var file: DocumentFile? {
        if case .text(let file) = source { file } else { nil }
    }

    /// The file shown, whether or not there is text in it.
    var fileURL: URL? {
        switch source {
        case .text(let file): file.url
        case .notText(let location): location.url
        case nil: nil
        }
    }

    /// The file that will be shown once none is on its way.
    var targetURL: URL? { pendingOpen?.url ?? fileURL }

    /// The name of the file shown, or while there is none, of the one on its way.
    var name: String? { (fileURL ?? pendingOpen?.url)?.lastPathComponent }

    /// Ends when no file is left on its way, or nil if none that was asked for is.
    var arrival: Task<Void, Never>? { pendingOpen?.isCatchUp == false ? opening : nil }

    /// Whether there is neither a file here nor one on its way.
    var isEmpty: Bool { targetURL == nil }

    /// Whether there is a text to read and edit.
    var hasText: Bool { file != nil }

    var hasUnsavedChanges: Bool {
        guard case .unsaved = changes else { return false }
        return file != nil
    }

    var title: String {
        guard let fileURL else { return "MarkLeaf" }
        return fileURL.lastPathComponent + (hasUnsavedChanges ? " — Edited" : "")
    }

    var pageNotice: PageNotice? {
        if let pendingOpen, !pendingOpen.isCatchUp {
            return pendingOpen.isSlow ? .opening(pendingOpen.url.lastPathComponent) : nil
        }
        return switch source {
        case .text: nil
        case .notText(let location): .cannotDisplay(location.url.lastPathComponent)
        case nil: .noDocument
        }
    }

    /// Shows the file at `url`, unless another is asked for before it is shown. This is for an open the
    /// reader asks for, and returns once the file or the reason against it is on screen.
    func open(_ url: URL) async {
        await request(url).value
    }

    /// `open` for a caller that has more to do before the file arrives. `targetURL` is `url` on return,
    /// and the task ends when no file is left on its way.
    @discardableResult
    func request(_ url: URL) -> Task<Void, Never> {
        didNotArrive = false
        return bringIn(url, toCatchUp: false)
    }

    /// Brings the document up to what has become of its file outside the app: it goes where a moved
    /// file went, and without unsaved changes shows new contents. The reader is asked nothing. The
    /// task, if there is one, ends when the file has been read.
    @discardableResult
    func catchUp() -> Task<Void, Never>? {
        guard !questions.isAsking else { return nil }
        follow()
        if let pendingOpen { return pendingOpen.isCatchUp ? opening : nil }
        guard !hasUnsavedChanges, let fileURL else { return nil }
        return bringIn(fileURL, toCatchUp: true)
    }

    /// Goes where the file was moved to, if it was.
    func followFile() {
        // A question that is up is about the file as it was.
        guard !questions.isAsking else { return }
        follow()
    }

    private func follow() {
        let old = fileURL
        switch source {
        case .text(var file):
            let location = file.location.current
            guard location != file.location else { return }
            file.location = location
            source = .text(file)
        case .notText(let location):
            let current = location.current
            guard current != location else { return }
            source = .notText(current)
        case nil:
            return
        }
        guard let old, let new = fileURL, old.path != new.path else { return }
        // A catch-up on its way is for the name the file had.
        if pendingOpen?.isCatchUp == true {
            pendingOpen = nil
            requestedURL = nil
            awaitedRead?.finish()
        }
        let folder = new.deletingLastPathComponent()
        if folder.path != old.deletingLastPathComponent().path {
            documentController.move(to: folder)
        }
    }

    private func bringIn(_ url: URL, toCatchUp: Bool) -> Task<Void, Never> {
        requestedURL = url
        awaitedRead?.finish()
        let wasAwaited = arrival != nil
        pendingOpen = (url, wasAwaited && pendingOpen?.isSlow == true, toCatchUp)
        if !toCatchUp, !wasAwaited {
            startWaiting()
        }
        if let opening { return opening }
        let task = Task {
            while let url = requestedURL {
                requestedURL = nil
                await replaceDocument(with: url)
            }
            opening = nil
            waiting?.cancel()
            pendingOpen = nil
        }
        opening = task
        return task
    }

    /// Gives up a file on its way that is not the one shown, so that the document stays, and returns it.
    func withdrawRequest() -> URL? {
        guard let url = pendingOpen?.url, let fileURL, !DocumentFile.isSameFile(fileURL, url) else { return nil }
        pendingOpen = nil
        requestedURL = nil
        awaitedRead?.finish()
        return url
    }

    private func startWaiting() {
        waiting?.cancel()
        waiting = Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            guard !Task.isCancelled else { return }
            self?.pendingOpen?.isSlow = true
        }
    }

    /// Whether the document may be closed or replaced by another. Unsaved changes are saved or given
    /// up first, as the reader chooses.
    func mayDiscardDocument() -> Bool {
        settleUnsavedChanges() != .cancel
    }

    /// Like `mayDiscardDocument`, for closing the window. The app can go on running without it, so
    /// edits given up are also taken out of the document.
    func mayCloseWindow() -> Bool {
        let choice = settleUnsavedChanges()
        // A file already being opened takes those edits with it.
        if changes == .givenUp, let fileURL, arrival == nil {
            request(fileURL)
        }
        return choice != .cancel
    }

    /// Saves or gives up any unsaved changes, as the reader chooses. `cancel` leaves them as they are,
    /// and where there are none the answer is `discard`.
    private func settleUnsavedChanges() -> UnsavedChangesChoice {
        guard hasUnsavedChanges else { return .discard }
        return askingAlone(otherwise: .cancel) {
            follow()
            switch prompts.unsavedChanges(in: name ?? title) {
            case .save:
                return write() ? .save : .cancel
            case .cancel:
                return .cancel
            case .discard:
                changes = .givenUp
                return .discard
            }
        }
    }

    /// Quitting or saving can be asked for while a question is up, and is refused. A file asked for
    /// meanwhile waits for the answer.
    private func askingAlone<Answer>(otherwise refusal: Answer, _ ask: () -> Answer) -> Answer {
        questions.askingAlone(otherwise: refusal) {
            // The time the reader took to answer is not time the open has kept them waiting.
            defer { if opening != nil { startWaiting() } }
            return ask()
        }
    }

    private func readUnlessSuperseded(_ url: URL) async -> Result<Contents, any Error>? {
        let (results, arrival) = AsyncStream.makeStream(of: Result<Contents, any Error>.self)
        awaitedRead = arrival
        defer { awaitedRead = nil }
        Task { [read] in
            do {
                arrival.yield(.success(try await read(url)))
            } catch {
                arrival.yield(.failure(error))
            }
            arrival.finish()
        }
        for await result in results {
            return result
        }
        return nil
    }

    private func replaceDocument(with url: URL) async {
        let savesBefore = savesMade
        guard let result = await readUnlessSuperseded(url) else { return }
        // A question that is up may be about the document this file is to replace.
        await questions.answered()
        // A read that has arrived can have been superseded or withdrawn too.
        guard requestedURL == nil, let isCatchUp = pendingOpen?.isCatchUp else { return }
        // What was typed meanwhile stays, and saving it will ask about the file.
        if isCatchUp, hasUnsavedChanges { return }
        let next: (source: Source, text: String)
        do {
            let contents = try result.get()
            next = (.text(contents.file), contents.text)
        } catch CocoaError.fileReadInapplicableStringEncoding {
            next = (.notText(DocumentFile.Location(url)), "")
        } catch {
            if isCatchUp { return }
            // Better no document than one that passes given up edits off as its own.
            if changes == .givenUp {
                await closeDocument()
            }
            errorMessage = error.localizedDescription
            didNotArrive = fileURL.map { !DocumentFile.isSameFile($0, url) } ?? true
            return
        }
        // A file asked for while it is on screen stays as the reader has it.
        // One renamed to another kind of file is set anew, though not at the cost of unsaved edits.
        if !changes.holdsGivenUpEdits, let file, case .text(let found) = next.source, found.isUnchanged(since: file),
           hasUnsavedChanges || kind == DocumentKind(fileAt: file.url) {
            return
        }
        if isCatchUp, case .notText = source, case .notText = next.source { return }
        guard settleUnsavedChanges() != .cancel else { return }
        // Saving, whether just now or while the file was on its way, may have written to it.
        guard savesMade == savesBefore else {
            requestedURL = requestedURL ?? url
            return
        }
        // A file read again stays in the mode the reader has it in.
        let isReadAgain = fileURL.map { DocumentFile.isSameFile($0, url) } == true
        let staysInEditing = isEditing && isReadAgain
        let isShown = await takeDocumentAway {
            await documentController.load(
                text: next.text, kind: DocumentKind(fileAt: url), baseURL: url.deletingLastPathComponent(),
                keepingPlace: isReadAgain
            )
            source = next.source
            kind = DocumentKind(fileAt: url)
            changes = .none
            if staysInEditing, hasText {
                isEditing = true
                await documentController.setPresentation(.editing, takingKeyboard: false)
            }
        }
        if !isShown, pendingOpen != nil {
            requestedURL = requestedURL ?? url
        }
    }

    private func closeDocument() async {
        await takeDocumentAway {
            source = nil
            kind = .markdown
            changes = .none
            await documentController.load(text: "", baseURL: nil)
        }
    }

    /// Leaves editing and has `replace` put something else in the document's place. A long document
    /// takes a while to leave editing and can be typed into until it has, in which case it stays.
    @discardableResult
    private func takeDocumentAway(_ replace: () async -> Void) async -> Bool {
        isReplacing = true
        defer { isReplacing = false }
        let savesBefore = savesMade
        await documentController.setPresentation(.reading, takingKeyboard: false)
        // What was saved meanwhile may be in the file that was read to take its place.
        guard !hasUnsavedChanges, savesMade == savesBefore else {
            await documentController.setPresentation(isEditing ? .editing : .reading, takingKeyboard: false)
            return false
        }
        isEditing = false
        await replace()
        return true
    }

    func setEditing(_ editing: Bool) async {
        guard !isReplacing, hasText || !editing else { return }
        isEditing = editing
        await documentController.setPresentation(editing ? .editing : .reading)
    }

    func toggleEditing() {
        Task { await setEditing(!isEditing) }
    }

    func save() {
        guard hasUnsavedChanges else { return }
        _ = askingAlone(otherwise: false, write)
    }

    private func write() -> Bool {
        // Or a renamed file would be made again under its old name.
        follow()
        guard var target = file else { return false }
        var accepted: DocumentFile.Hazards = []
        // The file can meet with another hazard while the question is up.
        while case let hazards = target.hazards, !hazards.isSubset(of: accepted) {
            guard prompts.savesAnyway(target.name, despite: hazards), target == file else { return false }
            accepted.formUnion(hazards)
            follow()
            target = file ?? target
        }
        do {
            try target.write(documentController.text, accepting: accepted)
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
        source = .text(target)
        changes = .none
        savesMade += 1
        return true
    }
}
