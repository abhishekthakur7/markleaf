import CoreGraphics

/// Which run of tabs a row shows when the rest go into a menu.
enum TabFit {
    /// All of them if they fit in `room`, and else as many as fit beside the menu's `more`, the front one
    /// among them, starting as near `first` as that allows, so that the row moves no more than it must.
    static func shown(widths: [CGFloat], room: CGFloat, more: CGFloat, front: Int, first: Int) -> Range<Int> {
        guard widths.reduce(0, +) > room else { return widths.indices }
        func fits(_ range: Range<Int>) -> Bool {
            widths[range].reduce(0, +) <= room - more
        }
        var start = min(max(first, 0), front)
        var end = start
        while end < widths.count, fits(start..<end + 1) {
            end += 1
        }
        if end <= front {
            start = front
            end = front + 1
        }
        while start > 0, fits(start - 1..<end) {
            start -= 1
        }
        return start..<end
    }
}
