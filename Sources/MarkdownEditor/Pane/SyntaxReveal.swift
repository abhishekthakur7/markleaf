import Foundation
import MarkdownCore

/// Which blocks show their syntax: those that the selection touches, and those holding the match
/// that the finder showed last.
struct SyntaxReveal {
    /// The match, which the finder does not select while its bar is open.
    var match: NSRange?
    /// The text that those blocks take up.
    private var ranges: [NSRange] = []

    func includes(_ block: Block) -> Bool {
        ranges.contains { NSIntersectionRange($0, block.range).length > 0 }
    }

    /// Whether `selection` touches none of the blocks of the match, if there is one.
    func isMatchLeft(by selection: NSRange, in text: NSString, parsedAs document: ParsedDocument) -> Bool {
        guard let match, let shown = Self.target(of: match, in: text, parsedAs: document) else { return false }
        guard let selected = Self.target(of: selection, in: text, parsedAs: document) else { return true }
        return NSIntersectionRange(selected, shown).length == 0
    }

    /// Reveals the blocks at `selection` and at the match, if any, and returns what has to be drawn
    /// again for that.
    mutating func move(to selection: NSRange?, in text: NSString, parsedAs document: ParsedDocument) -> [NSRange] {
        let targets = [selection, match].compactMap { $0.flatMap { Self.target(of: $0, in: text, parsedAs: document) } }
        guard targets != ranges else { return [] }
        let previous = ranges
        ranges = targets
        return previous + targets
    }

    mutating func textDidChange(_ change: TextChange) {
        match = nil
        ranges = ranges.map { Self.adjusting($0, for: change) }
    }

    private static func target(of selection: NSRange, in text: NSString, parsedAs document: ParsedDocument) -> NSRange? {
        guard selection.length == 0, selection.location == text.length, text.length > 0 else {
            return document.rangeOfBlocks(intersecting: selection)
        }
        if [0x0A, 0x0D].contains(text.character(at: text.length - 1)) {
            return document.blockOpen(atEndOf: text)?.range
        }
        return document.rangeOfBlocks(intersecting: NSRange(location: text.length - 1, length: 0))
    }

    private static func adjusting(_ range: NSRange, for change: TextChange) -> NSRange {
        let replaced = change.range
        if replaced.location > range.upperBound {
            return range
        }
        if replaced.upperBound <= range.location {
            return NSRange(location: range.location + change.lengthDelta, length: range.length)
        }
        let start = min(range.location, replaced.location)
        let end = max(range.upperBound, replaced.upperBound) + change.lengthDelta
        return NSRange(location: start, length: max(end - start, 0))
    }
}
