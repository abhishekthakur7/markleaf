import Foundation

/// Which run of the toolbar's tabs shows, and how wide each of those is: they share what room is
/// left over, up to `most` each.
struct TabWidths {
    static let most: CGFloat = 180
    /// The room the menu of the others takes.
    static let menu: CGFloat = 44

    let shown: Range<Int>
    let widths: [CGFloat]

    /// `least` is the width each tab needs, and `first` where the run started last.
    init(least: [CGFloat], front: Int, first: Int, room: CGFloat) {
        shown = TabFit.shown(widths: least, room: room, more: Self.menu, front: front, first: first)
        let room = shown.count < least.count ? room - Self.menu : room
        let extra = max(0, (room - least[shown].reduce(0, +)) / CGFloat(max(shown.count, 1)))
        widths = least[shown].map { min(Self.most, $0 + extra, max(room, 0)) }
    }
}
