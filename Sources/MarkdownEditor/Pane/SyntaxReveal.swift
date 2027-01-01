import Foundation
import MarkdownCore

/// Which blocks show their syntax: those that the selection touches.
struct SyntaxReveal {
    /// The text that those blocks take up.
    private var range: NSRange?

    func includes(_ block: Block) -> Bool {
        guard let range else { return false }
        return NSIntersectionRange(range, block.range).length > 0
    }

    /// Reveals the blocks at `selection`, or none, and returns what has to be drawn again for that.
    mutating func move(to selection: NSRange?, in text: NSString, parsedAs document: ParsedDocument) -> [NSRange] {
        let target = selection.flatMap { Self.target(of: $0, in: text, parsedAs: document) }
        guard target != range else { return [] }
        let previous = range
        range = target
        return [previous, target].compactMap { $0 }
    }

    mutating func textDidChange(_ change: TextChange) {
        guard let range else { return }
        self.range = Self.adjusting(range, for: change)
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
