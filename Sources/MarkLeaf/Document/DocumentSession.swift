import Foundation
import MarkdownEditor
import Observation

/// What the page says in place of a document, or over it.
enum PageNotice: Equatable {
    case noDocument
    case opening(String)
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

    let documentController = DocumentViewController()
    private var file: DocumentFile?
    private(set) var isEditing = false
    private var changes = Changes.none
    var errorMessage: String?
    /// Brings up the window the document is shown in, which the reader may have closed.
    @ObservationIgnored var showWindow: () -> Void = {}
    /// The file asked for last, until it is shown or given up.
    private var pendingOpen: (name: String, isSlow: Bool)?
    /// Files asked for along with another, which the reader is told of once that one is settled.
    @ObservationIgnored private var leftOut: [String] = []
    private let prompts: any ReaderPrompts
    private let read: Read
    /// How long an open goes unremarked, so that a quick one does not flash a notice.
    private let patience: Duration
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var awaitingAnswer: CheckedContinuation<Void, Never>?
    @ObservationIgnored private var savesMade = 0
    @ObservationIgnored private var requestedURL: URL?
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// The read `opening` is waiting for. Finishing it ends the wait, and what is read is dropped.
    @ObservationIgnored private var awaitedRead: AsyncStream<Result<Contents, any Error>>.Continuation?
    /// Set while the document is being taken away. The text on screen may then be the next file's
    /// while `fileURL` still names the last one.
    @ObservationIgnored private var isReplacing = false

    init(
        prompts: any ReaderPrompts = AlertPrompts(),
        patience: Duration = .milliseconds(500),
        read: @escaping Read = { url in
            // A read can stall for as long as a network share does, and others are started
            // meanwhile, so each takes a thread that may block, not one of the few that tasks share.
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result { try DocumentFile.read(url) })
                }
            }
        }
    ) {
        self.prompts = prompts
        self.patience = patience
        self.read = read
        documentController.onChange = { [weak self] in
            guard let self else { return }
            changes = .unsaved(overGivenUp: changes.holdsGivenUpEdits)
        }
    }

    var fileURL: URL? { file?.url }

    var hasUnsavedChanges: Bool {
        guard case .unsaved = changes else { return false }
        return file != nil
    }

    var title: String {
        guard let file else { return "MarkLeaf" }
        return file.name + (hasUnsavedChanges ? " — Edited" : "")
    }

    var pageNotice: PageNotice? {
        if let pendingOpen {
            return pendingOpen.isSlow ? .opening(pendingOpen.name) : nil
        }
        return file == nil ? .noDocument : nil
    }

    /// Shows the file at `url` in the window, unless another is asked for before it is shown. This is
    /// for an open the reader asks for, and returns once the file or the reason against it is on screen.
    func open(_ url: URL) async {
        showWindow()
        await request(url).value
        // It may have been closed while the file was on its way.
        showWindow()
    }

    /// Opens the first of files asked for together, since the window shows one.
    func open(firstOf urls: [URL]) async {
        guard let first = urls.first else { return }
        leftOut += urls.dropFirst().map(\.lastPathComponent)
        await open(first)
    }

    /// Has `url` take the document's place. The task returned ends when no file is left on its way.
    @discardableResult
    private func request(_ url: URL) -> Task<Void, Never> {
        requestedURL = url
        awaitedRead?.finish()
        pendingOpen = (url.lastPathComponent, pendingOpen?.isSlow ?? false)
        if let opening { return opening }
        startWaiting()
        let task = Task {
            while let url = requestedURL {
                requestedURL = nil
                await replaceDocument(with: url)
            }
            opening = nil
            waiting?.cancel()
            pendingOpen = nil
            reportLeftOut()
        }
        opening = task
        return task
    }

    private func reportLeftOut() {
        guard let last = leftOut.last else { return }
        let quoted = leftOut.map { "“\($0)”" }
        let subject = switch leftOut.count {
        case 1: "“\(last)” was"
        case 2, 3: "\(quoted.dropLast().joined(separator: ", ")) and \(quoted[quoted.count - 1]) were"
        default: "\(leftOut.count) other files were"
        }
        let message = "Only one file can be open at a time, so \(subject) not opened."
        // The one that was to be opened may have failed, and that is still to be said.
        errorMessage = [errorMessage, message].compactMap(\.self).joined(separator: "\n\n")
        leftOut = []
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
        if changes == .givenUp, let fileURL, opening == nil {
            request(fileURL)
        }
        return choice != .cancel
    }

    /// Saves or gives up any unsaved changes, as the reader chooses. `cancel` leaves them as they are,
    /// and where there are none the answer is `discard`.
    private func settleUnsavedChanges() -> UnsavedChangesChoice {
        guard hasUnsavedChanges, let file else { return .discard }
        return askingAlone(otherwise: .cancel) {
            switch prompts.unsavedChanges(in: file.name) {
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
        guard !isAsking else { return refusal }
        isAsking = true
        defer {
            isAsking = false
            awaitingAnswer?.resume()
            awaitingAnswer = nil
            // The time the reader took to answer is not time the open has kept them waiting.
            if opening != nil {
                startWaiting()
            }
        }
        return ask()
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
        // A question that is up is about the document this file is to replace.
        while isAsking {
            await withCheckedContinuation { awaitingAnswer = $0 }
        }
        // A read that has arrived can have been superseded too.
        guard requestedURL == nil else { return }
        let next: Contents
        do {
            next = try result.get()
        } catch {
            // Better no document than one that passes given up edits off as its own.
            if changes == .givenUp {
                await closeDocument()
            }
            errorMessage = error.localizedDescription
            return
        }
        // A file asked for while it is on screen stays as the reader has it.
        if !changes.holdsGivenUpEdits, let file, next.file.isUnchanged(since: file) { return }
        guard settleUnsavedChanges() != .cancel else { return }
        // Saving, whether just now or while the file was on its way, may have written to it.
        guard savesMade == savesBefore else {
            requestedURL = requestedURL ?? url
            return
        }
        let isShown = await takeDocumentAway {
            await documentController.load(text: next.text, baseURL: url.deletingLastPathComponent())
            file = next.file
            changes = .none
        }
        if !isShown {
            requestedURL = requestedURL ?? url
        }
    }

    private func closeDocument() async {
        await takeDocumentAway {
            file = nil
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
        await documentController.setPresentation(.reading)
        guard !hasUnsavedChanges else {
            await documentController.setPresentation(isEditing ? .editing : .reading)
            return false
        }
        isEditing = false
        await replace()
        return true
    }

    func setEditing(_ editing: Bool) async {
        guard !isReplacing else { return }
        isEditing = editing
        await documentController.setPresentation(editing ? .editing : .reading)
    }

    func toggleEditing() {
        Task { await setEditing(!isEditing) }
    }

    func save() {
        guard !isReplacing, hasUnsavedChanges else { return }
        _ = askingAlone(otherwise: false, write)
    }

    private func write() -> Bool {
        guard var target = file else { return false }
        var accepted: DocumentFile.Hazards = []
        // The file can meet with another hazard while the question is up.
        while case let hazards = target.hazards, !hazards.isSubset(of: accepted) {
            // The document may already be on its way out when the question is answered.
            guard prompts.savesAnyway(target.name, despite: hazards), !isReplacing, target == file else { return false }
            accepted.formUnion(hazards)
        }
        do {
            try target.write(documentController.text, accepting: accepted)
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
        file = target
        changes = .none
        savesMade += 1
        return true
    }
}
