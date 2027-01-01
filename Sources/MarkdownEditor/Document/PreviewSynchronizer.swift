import Foundation
import MarkdownCore

/// Keeps a preview in step with the source it mirrors.
///
/// A change with far-reaching effect makes a very large document take too long to parse for that
/// to run on every keystroke, so edits are collected and replayed onto the preview together with a
/// reparse made in the background. A provisional parse taken over from the source is corrected the
/// same way.
@MainActor
final class PreviewSynchronizer {
    private static let delay: Duration = .milliseconds(150)

    let preview: MarkdownPane
    private let source: MarkdownPane
    private var pending: [TextEdit] = []
    /// Set for as long as the preview lacks edits or a full parse. Only `drain` clears it, without
    /// suspending after it finds nothing left to do.
    private var worker: Task<Void, Never>?
    private var latest: ParsedDocument
    private let scrollSync = OncePerTurn()
    /// Whether the source was scrolled while the preview lacked edits, which leaves offsets in the one
    /// meaning nothing in the other.
    private var isScrollSyncHeld = false

    /// Makes `preview`, which shows what `source` does now and has its embeds until `finish`. The
    /// caller puts it on screen.
    init(source: MarkdownPane, style: DocumentStyle) {
        self.source = source
        preview = MarkdownPane(mode: .read, style: style, history: source.history, youTube: source.youTube)
        preview.setContent(takingOver: source)
        latest = preview.document
        if latest.isProvisional {
            startWorker()
        }
    }

    func record(_ edit: TextEdit) {
        pending.append(edit)
        startWorker()
    }

    func syncScroll() {
        scrollSync.schedule { [weak self] in
            guard let self else { return }
            guard worker == nil else {
                isScrollSyncHeld = true
                return
            }
            preview.viewport.show(source.viewport.place)
        }
    }

    /// Brings the preview fully up to date, hands the embeds back to the source and returns the parse
    /// of the current text, which is never provisional.
    func finish() async -> ParsedDocument {
        // An edit made after a worker ends and before this resumes starts another one.
        while let worker {
            worker.cancel()
            await worker.value
        }
        source.takeEmbeds(from: preview)
        return latest
    }

    private func startWorker() {
        guard worker == nil else { return }
        worker = Task { [weak self] in
            try? await Task.sleep(for: Self.delay)
            await self?.drain()
        }
    }

    private func drain() async {
        while !pending.isEmpty || latest.isProvisional {
            let edits = pending
            pending = []
            let unchanged = TextChange(range: NSRange(location: 0, length: 0), newLength: 0)
            let change = edits.dropFirst().reduce(edits.first?.change ?? unchanged) { $0.followed(by: $1.change) }
            let reparse = await Self.reparse(latest, after: change, in: source.text)
            preview.apply(edits, reparse: reparse)
            latest = reparse.document
        }
        worker = nil
        if isScrollSyncHeld {
            isScrollSyncHeld = false
            syncScroll()
        }
    }

    private static func reparse(_ document: ParsedDocument, after change: TextChange, in text: String) async -> Reparse {
        await Task.detached(priority: .userInitiated) {
            MarkdownParser.reparse(document, after: change, in: text as NSString)
        }.value
    }
}
