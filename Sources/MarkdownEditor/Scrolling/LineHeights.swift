import Foundation

/// How tall every line of a text is, as far as is known: measured for lines that were laid out,
/// estimated for the others.
struct LineHeights {
    struct Line: Equatable {
        /// In UTF-16 units, including the line end.
        var length: Int
        var height: CGFloat
    }

    /// Half the size of `Line`, as a long text has tens of thousands of them.
    private struct Entry {
        var length: Int32
        var height: Float

        init(_ line: Line) {
            length = Int32(line.length)
            height = Float(line.height)
        }
    }

    private struct Sum {
        var length = 0
        var height = 0.0

        mutating func add(_ entry: Entry) {
            length += Int(entry.length)
            height += Double(entry.height)
        }
    }

    private static let entriesPerSum = 256
    private var entries: [Entry] = []
    /// One for every `entriesPerSum` entries, so that finding a line does not go over all of them.
    private var sums: [Sum] = []
    private(set) var total: CGFloat = 0

    var count: Int { entries.count }

    /// How far down the text the line holding `offset` starts.
    func top(ofLineAt offset: Int) -> CGFloat {
        find { $0.length <= offset }.start.height
    }

    /// The line that is `y` down the text, or the nearest there is.
    func line(at y: CGFloat) -> (offset: Int, length: Int, top: CGFloat) {
        let (index, start) = find { $0.height <= y }
        return (start.length, index < entries.count ? Int(entries[index].length) : 0, start.height)
    }

    mutating func setHeight(_ height: CGFloat, ofLineAt offset: Int) {
        let index = find { $0.length <= offset }.index
        guard entries.indices.contains(index) else { return }
        setHeight(height, at: index)
    }

    private mutating func setHeight(_ height: CGFloat, at index: Int) {
        let change = Double(Float(height)) - Double(entries[index].height)
        entries[index].height = Float(height)
        sums[index / Self.entriesPerSum].height += change
        total += change
    }

    /// Gives the lines that `range` touches the heights that `estimate` has for them, in place of what
    /// was known. `estimate` gets the whole range of those lines.
    mutating func estimateAgain(_ range: NSRange, with estimate: (NSRange) -> [Line]) {
        let first = find { $0.length <= range.location }
        let last = find { $0.length <= range.upperBound }
        guard entries.indices.contains(last.index) else { return }
        let end = last.start.length + Int(entries[last.index].length)
        let lines = estimate(NSRange(location: first.start.length, length: end - first.start.length))
        for (index, line) in zip(first.index..<entries.count, lines) {
            setHeight(line.height, at: index)
        }
    }

    /// Replaces the lines that `range` touches. `makeLines` gets the whole range that those lines
    /// take up in the text as it was, and returns what is there now.
    mutating func replaceLines(touching range: NSRange, with makeLines: (NSRange) -> [Line]) {
        // A line feed put after a carriage return belongs to the line before.
        let first = find { $0.length <= range.location - 1 }
        let last = find { $0.length <= range.upperBound }
        var end = min(last.index + 1, entries.count)
        let endOffset = last.start.length + (last.index < end ? Int(entries[last.index].length) : 0)
        if end == entries.count - 1, entries[end].length == 0 {
            end += 1
        }
        let replaced = min(first.index, end)..<end
        let lines = makeLines(NSRange(location: first.start.length, length: endOffset - first.start.length))
        if replaced.count == 1, let line = lines.first, lines.count == 1 {
            // Typing within a line. It is usually still as tall as it was, and that was measured.
            let index = replaced.lowerBound
            sums[index / Self.entriesPerSum].length += line.length - Int(entries[index].length)
            entries[index].length = Int32(line.length)
            return
        }
        entries.replaceSubrange(replaced, with: lines.map(Entry.init))
        sums = stride(from: 0, to: entries.count, by: Self.entriesPerSum).map { start in
            entries[start..<min(start + Self.entriesPerSum, entries.count)].reduce(into: Sum()) { $0.add($1) }
        }
        total = sums.reduce(0) { $0 + $1.height }
    }

    /// The first line for which everything up to its end does not satisfy `isBefore`, or the last line.
    private func find(isBefore: (Sum) -> Bool) -> (index: Int, start: Sum) {
        var start = Sum()
        var chunk = 0
        while chunk + 1 < sums.count {
            let end = Sum(length: start.length + sums[chunk].length, height: start.height + sums[chunk].height)
            guard isBefore(end) else { break }
            start = end
            chunk += 1
        }
        var index = chunk * Self.entriesPerSum
        while index + 1 < entries.count {
            var end = start
            end.add(entries[index])
            guard isBefore(end) else { break }
            start = end
            index += 1
        }
        return (index, start)
    }
}
