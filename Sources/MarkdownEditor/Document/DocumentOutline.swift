import Foundation
import MarkdownCore
import Observation

/// The headings of the open document, and which of them the reader is under.
@MainActor
@Observable
public final class DocumentOutline {
    public struct Item: Identifiable, Equatable, Sendable {
        /// The heading's position among the document's headings.
        public internal(set) var id: Int
        public let level: Int
        /// The heading as it reads, without its markdown syntax.
        public let title: String
        /// Where the heading's line starts in the text, in UTF-16 code units.
        var location: Int
    }

    /// Reading this gives the headings as of the last reparse, which beside a preview comes a moment
    /// after an edit. Observers are told when a heading was added, removed or reworded, shortly after
    /// the fact, and not when headings only moved.
    public var items: [Item] {
        access(keyPath: \.items)
        return headings
    }

    /// The heading whose section is at the top of the view, or the one the reader chose to go to when
    /// the end of the document keeps it from getting there.
    public private(set) var currentItemID: Item.ID?

    private static let noticeDelay: Duration = .milliseconds(150)

    @ObservationIgnored private var headings: [Item] = []
    /// Where, since the document became provisional, headings may differ from `headings`.
    @ObservationIgnored private var unsettled: Range<Int>?
    /// Changes to the text that no reparse has covered yet, oldest first.
    @ObservationIgnored private var changesAhead: [TextChange] = []
    /// The item that was gone to, for as long as the line at `top` is at the top of the view.
    @ObservationIgnored private var chosen: (id: Item.ID, top: Int)?
    @ObservationIgnored private var notice: Task<Void, Never>?

    /// The heading that `item` stands for, which may have been read before others came or went, and
    /// where it is in the text as it is now, even when no reparse has caught up with that.
    func find(_ item: Item) -> (id: Item.ID, location: Int)? {
        let namesakes = headings.filter { $0.level == item.level && $0.title == item.title }
        let heading = namesakes.min { abs($0.location - item.location) < abs($1.location - item.location) }
            // It may have been reworded.
            ?? headings.first { $0.location == item.location }
        return heading.map { ($0.id, currentLocation(of: $0)) }
    }

    // MARK: Changes

    func replace(with items: [Item]) {
        headings = items
        unsettled = nil
        changesAhead = []
        chosen = nil
        tellObservers()
        setCurrent(nil)
    }

    /// Call when the text changed and the reparse is to come later.
    func textRanAhead(by change: TextChange) {
        changesAhead.append(change)
    }

    /// Takes in a reparse that covers the oldest `edits` of the changes the text ran ahead by.
    func follow(_ reparse: Reparse, covering edits: Int, in text: NSString) {
        changesAhead.removeFirst(min(edits, changesAhead.count))
        let change = reparse.change
        let delta = change.lengthDelta

        // In the old text. It holds all of the change, so its end moves by `delta` and its start not at all.
        var affected = change.range.location..<change.range.upperBound
        if let changed = reparse.changedRange {
            affected = affected.union(changed.location..<max(changed.upperBound - delta, changed.location))
        }
        if let unsettled {
            affected = affected.union(unsettled)
        }
        let affectedNow = affected.lowerBound..<(affected.upperBound + delta)

        guard !reparse.document.isProvisional else {
            // It lacks every block that was touched, though most of those are still there. Only headings
            // whose start is gone are let go. An edit can be reported from the start of its line.
            unsettled = affectedNow
            let firstGone = change.newLength > 0
                ? min(change.range.location + 1, change.range.upperBound)
                : change.range.location
            replaceHeadings(in: indices(of: firstGone..<change.range.upperBound), with: [], movingRestBy: delta)
            return
        }
        unsettled = nil
        // A reparse does not always report a block that disappeared right after the change.
        let blocks = reparse.document.blocks
        let next = blocks.partitioningIndex { $0.range.location >= affectedNow.upperBound }
        let end = next < blocks.count ? blocks[next].range.location : max(text.length, affectedNow.upperBound)
        affected = affected.lowerBound..<(end - delta)

        let outdated = indices(of: affected)
        let found = HeadingReader(text: text).items(
            among: blocks[blocks.partitioningIndex { $0.range.location >= affected.lowerBound }..<next],
            firstID: outdated.lowerBound
        )
        replaceHeadings(in: outdated, with: found, movingRestBy: delta)
    }

    private func replaceHeadings(in outdated: Range<Int>, with found: [Item], movingRestBy delta: Int) {
        let readsTheSame = headings[outdated].elementsEqual(found) { $0.level == $1.level && $0.title == $1.title }
        let countDelta = found.count - outdated.count
        if delta != 0 || countDelta != 0 {
            for index in outdated.upperBound..<headings.count {
                headings[index].id += countDelta
                headings[index].location += delta
            }
        }
        headings.replaceSubrange(outdated, with: found)
        if countDelta != 0 {
            chosen = nil
        }
        if !readsTheSame {
            tellObserversSoon()
        }
    }

    // MARK: Current section

    /// `top` is where the line at the top of the view starts.
    func topDidMove(to top: Int) {
        if let chosen, chosen.top == top {
            setCurrent(chosen.id)
            return
        }
        chosen = nil
        let following = headings.partitioningIndex { currentLocation(of: $0) > top }
        setCurrent(following > 0 ? following - 1 : nil)
    }

    /// Call once the view went to an item and has the line at `top` at its top.
    func choose(_ id: Item.ID, top: Int) {
        chosen = (id, top)
        setCurrent(id)
    }

    private func setCurrent(_ id: Item.ID?) {
        guard id != currentItemID else { return }
        // The new position may only make sense among the new headings.
        if notice != nil {
            tellObservers()
        }
        currentItemID = id
    }

    // MARK: Helpers

    private func currentLocation(of item: Item) -> Int {
        changesAhead.reduce(item.location) { $1.newLocation(of: $0) }
    }

    private func indices(of locations: Range<Int>) -> Range<Int> {
        headings.partitioningIndex { $0.location >= locations.lowerBound }
            ..< headings.partitioningIndex { $0.location >= locations.upperBound }
    }

    /// Typing in a heading rewords it with every keystroke, which is not worth drawing a long outline
    /// again for each time.
    private func tellObserversSoon() {
        guard notice == nil else { return }
        notice = Task { [weak self] in
            try? await Task.sleep(for: Self.noticeDelay)
            guard !Task.isCancelled else { return }
            self?.tellObservers()
        }
    }

    private func tellObservers() {
        notice?.cancel()
        notice = nil
        withMutation(keyPath: \.items) {}
    }
}

extension Range<Int> {
    fileprivate func union(_ other: Range<Int>) -> Range<Int> {
        Swift.min(lowerBound, other.lowerBound)..<Swift.max(upperBound, other.upperBound)
    }
}
