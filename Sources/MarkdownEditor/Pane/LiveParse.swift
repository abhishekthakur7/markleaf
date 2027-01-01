import AppKit
import MarkdownCore

/// A new parse and what follows from it for the heights of lines.
struct ParseUpdate {
    let reparse: Reparse
    /// The part of the text whose lines may now be of another height than was estimated or measured
    /// for them, if any.
    let reshaped: NSRange?
}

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
    var onCorrection: ((ParseUpdate) -> Void)?

    /// The most text, in UTF-16 units, that is parsed before an edit is drawn.
    private static let synchronousLimit = 100_000

    private let storage: NSTextStorage
    private var settling: Task<Void, Never>?
    private var changeWhileSettling: TextChange?
    /// While `document` is provisional, the last one that was not and how the text has changed since.
    /// Lines of blocks that a provisional document leaves out keep their heights, so they are to be
    /// compared with that one rather than with it.
    private var complete: (document: ParsedDocument, change: TextChange)?

    init(of storage: NSTextStorage) {
        self.storage = storage
    }

    func replace(with newDocument: ParsedDocument) {
        stopSettling()
        document = newDocument
        isOutdated = false
        complete = nil
    }

    /// Call when the heights of all lines have just been estimated from `document`.
    func heightsWereEstimated() {
        complete = nil
    }

    /// Takes in a parse that was made elsewhere of the text as `reparse.change` leaves it.
    func take(_ reparse: Reparse) -> ParseUpdate {
        let previous = document
        replace(with: reparse.document)
        return ParseUpdate(reparse: reparse, reshaped: Self.reshaped(by: reparse, from: previous, after: reparse.change))
    }

    /// Accounts for a change that was just made to the text.
    func follow(_ change: TextChange) -> ParseUpdate {
        let reparse = reparse(document, after: change)
        let reshaped = reshaped(by: reparse, after: change)
        document = reparse.document
        isOutdated = false
        if !document.isProvisional {
            stopSettling()
        } else if settling == nil {
            settle()
        } else {
            changeWhileSettling = changeWhileSettling?.followed(by: change) ?? change
        }
        return ParseUpdate(reparse: reparse, reshaped: reshaped)
    }

    func markOutdated() {
        stopSettling()
        isOutdated = true
        complete = nil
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
        let reshaped = reshaped(by: correction, after: nil)
        stopSettling()
        document = current
        isOutdated = false
        if current.isProvisional {
            settle()
        }
        onCorrection?(ParseUpdate(reparse: correction, reshaped: reshaped))
    }

    /// Call before `document` becomes that of `reparse`. `change` is the one to the text that led to
    /// it, if the text did not stay as it was.
    private func reshaped(by reparse: Reparse, after change: TextChange?) -> NSRange? {
        var since = change
        if let earlier = complete?.change {
            since = change.map(earlier.followed(by:)) ?? earlier
        }
        if reparse.document.isProvisional {
            // It only tells which blocks were not looked at, not what they are now.
            complete = since.map { (complete?.document ?? document, $0) }
            return nil
        }
        guard let complete, let since else {
            guard let change else { return reparse.changedRange }
            return Self.reshaped(by: reparse, from: document, after: change)
        }
        self.complete = nil
        // Lines typed in the meantime were estimated without the block they are in.
        let typed = NSRange(location: since.range.location, length: since.newLength)
        let reshaped = Self.reshaped(by: reparse, from: complete.document, after: since)
        return reshaped.map { NSUnionRange($0, typed) } ?? typed
    }

    /// `reparse.changedRange`, unless its blocks are of the same shape as those that were there in
    /// `previous`, which `change` led from: then only typed lines can differ in height, and those are
    /// estimated as the text changes. So typing in a long block does not estimate all of it again.
    private static func reshaped(by reparse: Reparse, from previous: ParsedDocument, after change: TextChange) -> NSRange? {
        guard let changed = reparse.changedRange else { return nil }
        let start = change.oldLocation(of: changed.location, else: change.range.location)
        let end = change.oldLocation(of: changed.upperBound, else: change.range.upperBound)
        let before = previous.blocks(overlapping: NSRange(location: start, length: end - start))
        let after = reparse.document.blocks(overlapping: changed)
        let isSameShape = before.count == after.count && zip(before, after).allSatisfy { $0.isShaped(like: $1) }
        return isSameShape ? nil : changed
    }

    private func reparse(_ document: ParsedDocument, after change: TextChange) -> Reparse {
        MarkdownParser.reparse(document, after: change, in: storage.mutableString, parsingAtMost: Self.synchronousLimit)
    }
}

private extension TextChange {
    /// Where `location`, in the new text, was before the change, or `inside` for one that it brought.
    func oldLocation(of location: Int, else inside: Int) -> Int {
        if location <= range.location { return location }
        return location >= range.location + newLength ? location - lengthDelta : inside
    }
}

private extension Block {
    /// Whether the lines of the two blocks are set alike, wherever the blocks are and however long.
    func isShaped(like other: Block) -> Bool {
        let isSameKind = switch (kind, other.kind) {
        case (.codeBlock(let code), .codeBlock(let otherCode)): code.language == otherCode.language
        default: kind == other.kind
        }
        return isSameKind && quoteLevels == other.quoteLevels && list?.level == other.list?.level
    }
}
