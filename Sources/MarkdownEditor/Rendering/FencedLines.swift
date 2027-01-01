import Foundation
import MarkdownCore

/// Tells whether a line of source is inside a fenced code block, for when there is no parse to ask.
///
/// Only the lines that look like fences are kept, as far down as has been asked about, so that an edit
/// reads no more than the lines it touches. Of containers only a list marker in front of a fence is
/// understood, for the fence that closes that one would otherwise count as opening a block.
struct FencedLines {
    private struct Fence: Equatable {
        /// How far into its line it starts.
        let column: Int
        let isInListItem: Bool
        let character: unichar
        let length: Int
        /// Whether only spaces follow, as they have to for it to close a block.
        let isBare: Bool
        let canOpen: Bool

        init?(line: NSRange, of text: NSString) {
            var index = line.location
            func next() -> unichar { index < line.upperBound ? text.character(at: index) : 0 }
            func skip(atMost limit: Int = .max, where matches: (unichar) -> Bool) -> Int {
                let start = index
                while index - start < limit, matches(next()) { index += 1 }
                return index - start
            }
            func skip(_ character: Character, atMost limit: Int = .max) -> Int {
                skip(atMost: limit) { $0 == character.utf16.first }
            }

            _ = skip(" ", atMost: 3)
            let indent = index
            let isBullet = skip(atMost: 1) { "-+*".utf16.contains($0) } == 1
            let isNumber = !isBullet && skip(atMost: 9) { (0x30...0x39).contains($0) } > 0
                && skip(atMost: 1) { ".)".utf16.contains($0) } == 1
            isInListItem = (isBullet || isNumber) && skip(" ", atMost: 4) > 0
            if !isInListItem { index = indent }

            column = index - line.location
            let character = next()
            guard character == 0x60 || character == 0x7E else { return nil }
            length = skip { $0 == character }
            guard length >= 3 else { return nil }
            self.character = character

            var isBare = true
            var hasBacktick = false
            while index < line.upperBound, !next().isLineEnd {
                isBare = isBare && (next() == 0x20 || next() == 0x09)
                hasBacktick = hasBacktick || next() == 0x60
                index += 1
            }
            self.isBare = isBare
            canOpen = character == 0x7E || !hasBacktick
        }

        /// The fence of the block that is open below this line, if `open` is the one above it.
        func fenceOpen(after open: Fence?) -> Fence? {
            // Less indented than the list item, it is past the end of that item and of its block.
            if let open, !(open.isInListItem && column < open.column) {
                let closes = !isInListItem && character == open.character && length >= open.length && isBare
                return closes ? nil : open
            }
            return canOpen ? self : nil
        }
    }

    private struct FenceLine {
        var location: Int
        let fence: Fence
        var openBelow: Fence?
    }

    private var fenceLines: [FenceLine] = []
    /// Where the lowest line that has been asked about starts, up to which the text has been read.
    private var reach: Int?

    /// `location` is where the line starts.
    mutating func contains(lineAt location: Int, in text: NSString) -> Bool {
        let read = reach ?? 0
        if location > read {
            let count = fenceLines.count
            fenceLines += Self.fenceLines(in: NSRange(location: read, length: location - read), of: text)
            pairFences(from: count)
        }
        reach = max(read, location)
        return openFence(before: index(ofFirstFrom: location)).map { !$0.isInListItem } ?? false
    }

    /// Call right after every change to the text. Returns where the lines start that may now have
    /// another answer than before, if any do.
    mutating func textDidChange(_ change: TextChange, in text: NSString) -> Int? {
        guard let reach else { return nil }
        let start = text.paragraphRange(for: NSRange(location: change.range.location, length: 0)).location
        let newEnd = text.paragraphRange(
            for: NSRange(location: change.range.location + change.newLength, length: 0)
        ).upperBound
        let first = index(ofFirstFrom: start)
        // With the start of that lowest line replaced, nothing below the change was built from what is kept.
        guard change.range.upperBound <= reach else {
            fenceLines.removeSubrange(first...)
            self.reach = min(reach, start)
            return nil
        }
        let last = index(ofFirstFrom: newEnd - change.lengthDelta)
        let openBelowBefore = openFence(before: last)
        let found = Self.fenceLines(in: NSRange(location: start, length: newEnd - start), of: text)
        fenceLines.replaceSubrange(first..<last, with: found)
        for index in first + found.count..<fenceLines.count {
            fenceLines[index].location += change.lengthDelta
        }
        self.reach = max(reach + change.lengthDelta, newEnd)
        pairFences(from: first)
        return openFence(before: first + found.count) == openBelowBefore ? nil : start
    }

    private static func fenceLines(in range: NSRange, of text: NSString) -> [FenceLine] {
        text.lines(in: range).compactMap { line in
            Fence(line: line, of: text).map { FenceLine(location: line.location, fence: $0) }
        }
    }

    private mutating func pairFences(from first: Int) {
        var open = openFence(before: first)
        for index in first..<fenceLines.count {
            open = fenceLines[index].fence.fenceOpen(after: open)
            fenceLines[index].openBelow = open
        }
    }

    private func openFence(before index: Int) -> Fence? {
        index > 0 ? fenceLines[index - 1].openBelow : nil
    }

    private func index(ofFirstFrom location: Int) -> Int {
        var low = 0
        var high = fenceLines.count
        while low < high {
            let middle = (low + high) / 2
            if fenceLines[middle].location < location {
                low = middle + 1
            } else {
                high = middle
            }
        }
        return low
    }
}
