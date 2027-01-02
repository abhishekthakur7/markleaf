import Foundation
import MarkdownCore

struct TextEdit: Sendable {
    /// The replaced range, in the text as it was before this edit.
    let range: NSRange
    let replacement: String

    var change: TextChange {
        TextChange(range: range, newLength: (replacement as NSString).length)
    }

    /// Where the line holding `location` of `text`, which is as it was before this edit, is after it.
    func newLocation(ofLineAt location: Int, in text: NSString) -> Int {
        guard location > range.location, location < range.upperBound else { return change.newLocation(of: location) }
        // One edit can stand for many, as with Replace All, and have lines in it that it did not change.
        // Those are as many lines into the replacement, or as far into it if the count of lines differs.
        let old = Self.lineStarts(in: text.substring(with: range) as NSString)
        let new = Self.lineStarts(in: replacement as NSString)
        let line = old.partitioningIndex { $0 > location - range.location } - 1
        return range.location + new[line * (new.count - 1) / max(old.count - 1, 1)]
    }

    private static func lineStarts(in text: NSString) -> [Int] {
        text.lines(in: NSRange(location: 0, length: text.length)).map(\.location)
    }
}

extension TextChange {
    /// Where what was at `range` is once the change is made.
    func newRange(of range: NSRange) -> NSRange {
        let start = newLocation(of: range.location)
        return NSRange(location: start, length: newLocation(of: range.upperBound) - start)
    }
}

extension [TextEdit] {
    /// Where what the edits wrote is, once all of them are made in order.
    var writtenRanges: [NSRange] {
        reduce(into: []) { ranges, edit in
            let change = edit.change
            ranges = ranges.map(change.newRange(of:))
            ranges.append(NSRange(location: edit.range.location, length: change.newLength))
        }
    }
}
