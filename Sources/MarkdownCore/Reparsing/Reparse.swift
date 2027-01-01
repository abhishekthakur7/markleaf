import Foundation

/// How a document came out of a change to its text.
public struct Reparse: Sendable {
    public let change: TextChange
    public let document: ParsedDocument
    /// The part of the new text whose blocks the change touched or otherwise altered. Blocks outside
    /// it did no more than move; `nil` when that goes for all of them.
    public let changedRange: NSRange?
}

extension Reparse {
    /// What putting `document` in place of `shown` changes, when both describe the same text.
    public init(replacing shown: ParsedDocument, with document: ParsedDocument) {
        let differing = differingBlocks(shown.blocks[...], document.blocks[...], sameBefore: ==, sameAfter: ==)
        let changed = [differing.old, differing.new].filter { !$0.isEmpty }
        let start = changed.map { $0[$0.startIndex].range.location }.min()
        let end = changed.map { $0[$0.endIndex - 1].range.upperBound }.max()
        self.init(
            change: TextChange(range: NSRange(location: start ?? 0, length: 0), newLength: 0),
            document: document,
            changedRange: start.flatMap { start in end.map { NSRange(location: start, length: $0 - start) } }
        )
    }

    /// Where `new` differs from `old`, in the coordinates of `new`. `end` is where the compared
    /// blocks stop.
    ///
    /// Only blocks clear of the change count as the same. One that the change reaches into can come
    /// out looking like the block that used to be at its place while holding different text.
    static func changedRange(
        from old: ArraySlice<Block>,
        to new: ArraySlice<Block>,
        change: TextChange,
        end: Int
    ) -> NSRange? {
        let insertedEnd = change.range.location + change.newLength
        let differing = differingBlocks(
            old,
            new,
            sameBefore: { $1.range.upperBound <= change.range.location && $1 == $0 },
            sameAfter: { $1.range.location >= insertedEnd && $1.matches($0, movedBy: change.lengthDelta) }
        )
        if differing.old.isEmpty, differing.new.isEmpty {
            return nil
        }
        let newStart = differing.new.startIndex < new.endIndex ? new[differing.new.startIndex].range.location : end
        let oldStart = differing.old.startIndex < old.endIndex ? old[differing.old.startIndex].range.location : end
        let start = min(newStart, oldStart, end)
        let stop = differing.new.endIndex < new.endIndex ? new[differing.new.endIndex].range.location : end
        return stop > start ? NSRange(location: start, length: stop - start) : nil
    }

    /// Leaves out the blocks whose lines the change altered and moves those after it along. A block
    /// keeps its lines when the change is clear of them and they still begin and end where lines of
    /// `text` do. Whether it has grown or become something else, only a full parse will tell.
    fileprivate static func provisional(
        _ document: ParsedDocument, after change: TextChange, in text: NSString
    ) -> Reparse {
        let blocks = document.blocks
        let delta = change.lengthDelta
        let touched = blocks.partitioningIndex {
            $0.range.upperBound > change.range.location || !text.startsLine(at: $0.range.upperBound)
        }
        let following = max(touched, blocks.partitioningIndex {
            $0.range.location >= change.range.upperBound && text.startsLine(at: $0.range.location + delta)
        })
        var standIn = ParsedDocument(
            blocks: blocks[..<touched] + blocks[following...].lazy.map { $0.moved(by: delta) },
            linkDefinitions: nil
        )
        standIn.isProvisional = true
        var start = change.range.location
        var end = change.range.location + change.newLength
        if touched < following {
            start = min(start, blocks[touched].range.location)
            end = max(end, blocks[following - 1].range.upperBound + delta)
        }
        return Reparse(
            change: change,
            document: standIn,
            changedRange: end > start ? NSRange(location: start, length: end - start) : nil
        )
    }
}

extension MarkdownParser {
    /// Brings `document` up to date with `text`, which `change` produced from the text it describes.
    ///
    /// Only the surroundings of the change are parsed again when that is certain to give the same
    /// result as parsing everything, so the cost usually follows the size of the change rather than
    /// the size of the text.
    ///
    /// A change with far-reaching effect still takes parsing much of the text. `limit` is the most
    /// text, in UTF-16 units, that may be parsed here; when the change calls for more, the result
    /// is a provisional document, to be replaced by a parse of the whole text made elsewhere.
    public static func reparse(
        _ document: ParsedDocument,
        after change: TextChange,
        in text: NSString,
        parsingAtMost limit: Int = .max
    ) -> Reparse {
        var allowance = limit
        if !document.isProvisional {
            let attempt = PartialReparse(document: document, change: change, text: text)
            if let partial = attempt.run(allowance: &allowance) {
                return partial
            }
        }
        guard text.length <= allowance else { return .provisional(document, after: change, in: text) }
        let fresh = parse(text as String)
        return Reparse(
            change: change,
            document: fresh,
            changedRange: Reparse.changedRange(from: document.blocks[...], to: fresh.blocks[...], change: change, end: text.length)
        )
    }
}

private extension NSString {
    /// Whether a line starts at `location`, or would if text followed.
    func startsLine(at location: Int) -> Bool {
        guard location > 0 else { return true }
        let previous = character(at: location - 1)
        return previous == 0x0A || previous == 0x0D && (location == length || character(at: location) != 0x0A)
    }
}

/// What is left of `old` and `new` between the blocks they have in common at either end. The
/// predicates take a block of `old` and then one of `new`.
private func differingBlocks(
    _ old: ArraySlice<Block>,
    _ new: ArraySlice<Block>,
    sameBefore: (Block, Block) -> Bool,
    sameAfter: (Block, Block) -> Bool
) -> (old: ArraySlice<Block>, new: ArraySlice<Block>) {
    let limit = min(old.count, new.count)
    var prefix = 0
    while prefix < limit, sameBefore(old[old.startIndex + prefix], new[new.startIndex + prefix]) {
        prefix += 1
    }
    var suffix = 0
    while suffix < limit - prefix, sameAfter(old[old.endIndex - 1 - suffix], new[new.endIndex - 1 - suffix]) {
        suffix += 1
    }
    return (old.dropFirst(prefix).dropLast(suffix), new.dropFirst(prefix).dropLast(suffix))
}
