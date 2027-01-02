import Foundation
import MarkdownCore

/// Owns the attachments for a document's embed blocks and keeps each one alive across edits.
///
/// An attachment stays with its block for as long as the block makes the same embed, so typing
/// elsewhere in the document does not recreate a rendered diagram or interrupt a playing video. A
/// document has one set of them, which goes with whichever pane shows it rendered.
@MainActor
final class EmbedStore {
    private var context = EmbedContext()
    var look: EmbedLook
    var onChange: ((NSRange) -> Void)?
    /// The part of the text that is in view, as it was last laid out, if embeds are shown at all.
    var visibleRange: () -> NSRange? = { nil }

    /// What makes two blocks the same embed: their markdown, and what it says, which for a reference
    /// link depends on a definition anywhere in the text.
    private struct Identity {
        let source: String
        /// With its positions counted from the start of the block, as blocks move.
        let kind: BlockKind

        init(of block: Block, source: String) {
            self.source = source
            if case .codeBlock(let code) = block.kind {
                let content = NSRange(
                    location: code.contentRange.location - block.range.location, length: code.contentRange.length
                )
                kind = .codeBlock(CodeContent(language: code.language, contentRange: content))
            } else {
                kind = block.kind
            }
        }
    }

    private struct Entry {
        var range: NSRange
        let identity: Identity
        let attachment: EmbedAttachment

        /// Keeps to the same text, or for what was replaced, to where that was.
        mutating func follow(_ change: TextChange) {
            guard range.upperBound > change.range.location else { return }
            let start = change.newLocation(of: range.location)
            range = NSRange(location: start, length: change.newLocation(of: range.upperBound) - start)
        }
    }

    private let providers: [any EmbedProvider]
    /// In document order.
    private var entries: [Entry] = [] {
        didSet { releaseDropped() }
    }
    /// Entries whose blocks a provisional document leaves out, which the parse of the whole text may
    /// well bring back.
    private var missing: [Entry] = []
    private var nearby: [EmbedAttachment] = []
    private var lastVisibleRange = NSRange(location: 0, length: 0)
    private var isLookAheadScheduled = false

    init(look: EmbedLook, youTube: YouTubeAccess) {
        self.look = look
        providers = [MermaidEmbedProvider(), TableEmbedProvider(), MediaEmbedProvider(youTube: youTube)]
    }

    /// How tall a line of `block` is taken to be before it is laid out, or `nil` when the block is not
    /// one to embed. The attachment stands on the block's first line, and the others take no room.
    func estimatedHeight(of block: Block, beginsBlock: Bool, in theme: Theme, pageWidth: CGFloat) -> CGFloat? {
        // One that is shown as source takes the room of its text.
        guard let provider = provider(for: block),
              entry(startingAt: block.range.location)?.attachment.isUnavailable != true
        else { return nil }
        return beginsBlock ? provider.estimatedHeight(of: block, in: theme, pageWidth: pageWidth) : 0
    }

    /// Call before another document is shown. No attachment is carried over to it, as files can have
    /// changed since theirs were made.
    func reset(to context: EmbedContext) {
        self.context = context
        entries = []
        missing = []
    }

    /// Moves the attachments of `other` here, for a pane that takes over showing its document.
    func takeAttachments(from other: EmbedStore) {
        context = other.context
        entries = other.entries
        missing = other.missing
        other.entries = []
        other.missing = []
        for entry in entries + missing {
            observe(entry.attachment)
        }
        viewDidMove()
    }

    /// Matches attachments to a whole document, keeping those whose blocks are still in it.
    func update(for document: ParsedDocument, text: NSString) {
        match(document.blocks[...], text: text, to: missing + entries, beside: [], isProvisional: document.isProvisional)
    }

    /// Follows a reparse. Attachments of blocks that only moved move along; only the changed part
    /// of the document is matched again.
    func update(for reparse: Reparse, text: NSString) {
        let change = reparse.change
        var kept: [Entry] = []
        var dropped = missing
        for index in dropped.indices {
            dropped[index].follow(change)
        }
        for var entry in entries {
            let isTouched = entry.range.location < change.range.upperBound && entry.range.upperBound > change.range.location
            entry.follow(change)
            if isTouched || reparse.changedRange.map({ NSIntersectionRange($0, entry.range).length > 0 }) == true {
                dropped.append(entry)
            } else {
                kept.append(entry)
            }
        }
        let blocks = reparse.changedRange.map { reparse.document.blocks(overlapping: $0) } ?? []
        match(blocks, text: text, to: dropped, beside: kept, isProvisional: reparse.document.isProvisional)
    }

    /// The attachment to display for the block starting at `location`, if it has one that is usable.
    func attachment(forBlockAt location: Int) -> EmbedAttachment? {
        guard let attachment = entry(startingAt: location)?.attachment, !attachment.isUnavailable else { return nil }
        attachment.prepare(in: look)
        return attachment
    }

    private func entry(startingAt location: Int) -> Entry? {
        let index = firstEntry(startingAtOrAfter: location)
        return index < entries.count && entries[index].range.location == location ? entries[index] : nil
    }

    private func firstEntry(startingAtOrAfter location: Int) -> Int {
        entries.partitioningIndex { $0.range.location >= location }
    }

    /// TextKit lays out exactly what is in view and first asks for an embed in the frame that shows
    /// it, which is too late to decode a picture. So the next few in the direction of travel are told
    /// ahead of that.
    private enum LookAhead {
        /// In UTF-16 units; at least a third of a screen of dense text, which brisk scrolling takes
        /// several frames to cover. Each picture held ahead of time is memory in use.
        static let distance = 1_500
        /// Together with what is in view, no more pictures than `ImageCache` has room for.
        static let count = 2
        /// Lets the scrolling be laid out first. Shorter than a frame.
        static let delay: DispatchTimeInterval = .milliseconds(8)
    }

    /// Call when other text may have come into view.
    func viewDidMove() {
        guard !isLookAheadScheduled else { return }
        isLookAheadScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + LookAhead.delay) { [weak self] in
            self?.isLookAheadScheduled = false
            self?.lookAhead()
        }
    }

    private func lookAhead() {
        let visible = visibleRange()
        let upcoming = visible.map(entriesAhead) ?? []
        for attachment in nearby where !upcoming.contains(where: { $0 === attachment }) {
            attachment.viewIsFar()
        }
        for attachment in upcoming where !nearby.contains(where: { $0 === attachment }) {
            attachment.prepare(in: look)
            attachment.viewIsNear()
        }
        nearby = upcoming
        lastVisibleRange = visible ?? lastVisibleRange
    }

    private func releaseDropped() {
        nearby.removeAll { attachment in
            guard !entries.contains(where: { $0.attachment === attachment }) else { return false }
            attachment.viewIsFar()
            return true
        }
    }

    private func entriesAhead(of visible: NSRange) -> [EmbedAttachment] {
        let isMovingBack = visible.location < lastVisibleRange.location
        let start = firstEntry(startingAtOrAfter: visible.location)
        let end = firstEntry(startingAtOrAfter: visible.upperBound)
        let ahead = isMovingBack
            ? entries[..<start].suffix(LookAhead.count).filter { visible.location - $0.range.upperBound < LookAhead.distance }
            : entries[end...].prefix(LookAhead.count).filter { $0.range.location - visible.upperBound < LookAhead.distance }
        // One that was told and has since come into view must not lose its content before its view asks for it.
        let arrived = entries[start..<end].filter { entry in nearby.contains { $0 === entry.attachment } }
        return (arrived + ahead).map(\.attachment)
    }

    /// Attachments without a block, to be handed to blocks that make the same embed.
    private struct Spare {
        private var entries: [String: [Entry]]

        init(_ entries: [Entry]) {
            let inOrder = entries.sorted { $0.range.location < $1.range.location }
            self.entries = Dictionary(grouping: inOrder, by: \.identity.source)
        }

        /// In document order.
        var remaining: [Entry] {
            entries.values.joined().sorted { $0.range.location < $1.range.location }
        }

        mutating func take(_ identity: Identity) -> EmbedAttachment? {
            guard let index = entries[identity.source]?.firstIndex(where: { $0.identity.kind == identity.kind })
            else { return nil }
            return entries[identity.source]?.remove(at: index).attachment
        }
    }

    private func provider(for block: Block) -> (any EmbedProvider)? {
        providers.first { $0.canEmbed(block) }
    }

    /// Makes the entries `kept` and those of `blocks`, giving the latter what they can have of the
    /// attachments of `former` entries.
    private func match(
        _ blocks: ArraySlice<Block>, text: NSString, to former: [Entry], beside kept: [Entry], isProvisional: Bool
    ) {
        var spare = Spare(former)
        var matched: [Entry] = []
        var new: [Entry] = []
        for block in blocks {
            guard block.range.upperBound <= text.length,
                  let provider = provider(for: block)
            else { continue }
            let source = text.substring(with: block.range)
            let identity = Identity(of: block, source: source)
            if let attachment = spare.take(identity) {
                matched.append(Entry(range: block.range, identity: identity, attachment: attachment))
            } else if let attachment = makeAttachment(with: provider, block: block, source: source) {
                new.append(Entry(range: block.range, identity: identity, attachment: attachment))
            }
        }
        // Only once every block that has its own back is known what is left to be replaced.
        let replaced = spare.remaining
        for entry in new {
            if let former = replaced.first(where: {
                NSIntersectionRange($0.range, entry.range).length > 0 && !$0.attachment.isUnavailable
                    && type(of: $0.attachment) == type(of: entry.attachment)
            }) {
                entry.attachment.takeOver(from: former.attachment)
            }
        }
        missing = isProvisional ? replaced : []
        entries = (kept + matched + new).sorted { $0.range.location < $1.range.location }
    }

    private func makeAttachment(with provider: any EmbedProvider, block: Block, source: String) -> EmbedAttachment? {
        guard let attachment = provider.makeAttachment(for: block, source: source, context: context) else { return nil }
        observe(attachment)
        return attachment
    }

    private func observe(_ attachment: EmbedAttachment) {
        attachment.onChange = { [weak self, weak attachment] in
            guard let self, let attachment,
                  let entry = entries.first(where: { $0.attachment === attachment })
            else { return }
            onChange?(entry.range)
        }
    }
}
