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
    typealias Read = @Sendable (URL) async throws -> (file: DocumentFile, text: String)

    let documentController = DocumentViewController()
    private var file: DocumentFile?
    private(set) var isEditing = false
    private(set) var hasUnsavedChanges = false
    var errorMessage: String?
    /// The file asked for last, until it is shown or given up.
    private var pendingOpen: (name: String, isSlow: Bool)?
    private let prompts: any ReaderPrompts
    private let read: Read
    /// How long an open goes unremarked, so that a quick one does not flash a notice.
    private let patience: Duration
    @ObservationIgnored private var waiting: Task<Void, Never>?
    @ObservationIgnored private var isAsking = false
    @ObservationIgnored private var requestedURL: URL?
    @ObservationIgnored private var opening: Task<Void, Never>?
    /// From here until it ends, the text on screen may be the next file's while `fileURL` still names
    /// the last one.
    @ObservationIgnored private var isReplacing = false
    /// Set while the text on screen holds edits that the reader has given up.
    @ObservationIgnored private var showsGivenUpEdits = false

    init(
        prompts: any ReaderPrompts = AlertPrompts(),
        patience: Duration = .milliseconds(500),
        read: @escaping Read = { url in try await Task.detached { try DocumentFile.read(url) }.value }
    ) {
        self.prompts = prompts
        self.patience = patience
        self.read = read
        documentController.onChange = { [weak self] in
            self?.hasUnsavedChanges = true
        }
    }

    var fileURL: URL? { file?.url }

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

    /// Shows the file at `url`, unless another is asked for before it is shown.
    func open(_ url: URL) async {
        requestedURL = url
        pendingOpen = (url.lastPathComponent, pendingOpen?.isSlow ?? false)
        if opening == nil {
            startWaiting()
            opening = Task {
                while let url = requestedURL {
                    requestedURL = nil
                    await replaceDocument(with: url)
                }
                opening = nil
                waiting?.cancel()
                pendingOpen = nil
            }
        }
        await opening?.value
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
        let isEdited = hasUnsavedChanges
        let choice = settleUnsavedChanges()
        if isEdited, choice == .discard, let fileURL {
            showsGivenUpEdits = true
            // A file already being opened takes those edits with it.
            if opening == nil {
                Task { await open(fileURL) }
            }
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
                hasUnsavedChanges = false
                return .discard
            }
        }
    }

    /// Quitting, opening or saving can be asked for while a question is up, and is refused.
    private func askingAlone<Answer>(otherwise refusal: Answer, _ ask: () -> Answer) -> Answer {
        guard !isAsking else { return refusal }
        isAsking = true
        defer {
            isAsking = false
            // The time the reader took to answer is not time the open has kept them waiting.
            if opening != nil {
                startWaiting()
            }
        }
        return ask()
    }

    private func replaceDocument(with url: URL) async {
        let next: (file: DocumentFile, text: String)
        do {
            next = try await read(url)
        } catch {
            errorMessage = error.localizedDescription
            // Better no document than one that passes given up edits off as its own.
            if showsGivenUpEdits {
                await closeDocument()
            }
            return
        }
        guard requestedURL == nil else { return }
        switch settleUnsavedChanges() {
        case .cancel:
            return
        case .save:
            // Saving may have written to the file that was read.
            requestedURL = requestedURL ?? url
            return
        case .discard:
            break
        }
        isReplacing = true
        defer { isReplacing = false }
        // A long document takes a while to leave editing, and can be typed into until it has.
        await documentController.setPresentation(.reading)
        guard !hasUnsavedChanges else {
            await documentController.setPresentation(isEditing ? .editing : .reading)
            requestedURL = requestedURL ?? url
            return
        }
        isEditing = false
        await documentController.load(text: next.text, baseURL: url.deletingLastPathComponent())
        file = next.file
        showsGivenUpEdits = false
    }

    private func closeDocument() async {
        file = nil
        isEditing = false
        showsGivenUpEdits = false
        await documentController.load(text: "", baseURL: nil)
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
        guard !isReplacing else { return }
        _ = askingAlone(otherwise: false, write)
    }

    private func write() -> Bool {
        guard var target = file else { return false }
        var accepted: DocumentFile.Hazards = []
        // The file can meet with another hazard while the question is up.
        while case let hazards = target.hazards, !hazards.isSubset(of: accepted) {
            // A file that was already being read can replace the document while the question is up.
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
        hasUnsavedChanges = false
        return true
    }
}
