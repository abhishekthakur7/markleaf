import AppKit
import MarkdownCore

/// The parse of a text that is being edited.
///
/// Following an edit never takes long: one that calls for parsing a lot of text leaves a provisional
/// document, and a parse of the whole text made in the background then corrects it.
@MainActor
final class LiveParse {
    private(set) var document = ParsedDocument()
    /// Whether the text was edited without `document` following.
    private(set) var isOutdated = false
    /// Called when `document` changed without the text changing.
    var onCorrection: ((Reparse) -> Void)?

    /// The most text, in UTF-16 units, that is parsed before an edit is drawn.
    private static let synchronousLimit = 100_000

    private let storage: NSTextStorage
    private var settling: Task<Void, Never>?
    private var changeWhileSettling: TextChange?

    init(of storage: NSTextStorage) {
        self.storage = storage
    }

    func replace(with newDocument: ParsedDocument) {
        stopSettling()
        document = newDocument
        isOutdated = false
    }

    /// Accounts for a change that was just made to the text.
    func follow(_ change: TextChange) -> Reparse {
        let reparse = reparse(document, after: change)
        document = reparse.document
        isOutdated = false
        if !document.isProvisional {
            stopSettling()
        } else if settling == nil {
            settle()
        } else {
            changeWhileSettling = changeWhileSettling?.followed(by: change) ?? change
        }
        return reparse
    }

    func markOutdated() {
        stopSettling()
        isOutdated = true
    }

    private func settle() {
        let snapshot = storage.string
        settling = Task { [weak self] in
            let parsed = await Task.detached(priority: .userInitiated) { MarkdownParser.parse(snapshot) }.value
            guard !Task.isCancelled else { return }
            self?.adopt(parsed)
        }
    }

    private func stopSettling() {
        settling?.cancel()
        settling = nil
        changeWhileSettling = nil
    }

    /// `parsed` describes the text as it was when settling began; edits made since are applied to
    /// it, which can leave it provisional once more.
    private func adopt(_ parsed: ParsedDocument) {
        let current = changeWhileSettling.map { reparse(parsed, after: $0).document } ?? parsed
        let correction = Reparse(replacing: document, with: current)
        replace(with: current)
        if current.isProvisional {
            settle()
        }
        onCorrection?(correction)
    }

    private func reparse(_ document: ParsedDocument, after change: TextChange) -> Reparse {
        MarkdownParser.reparse(document, after: change, in: storage.mutableString, parsingAtMost: Self.synchronousLimit)
    }
}
