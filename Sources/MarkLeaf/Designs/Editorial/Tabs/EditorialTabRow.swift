import CoreGraphics

/// What goes into the row of tabs when it may be `room` wide. A toolbar drops whole items rather than
/// narrow them, so the row must never be wider than that.
struct EditorialTabRow {
    let shown: Range<Int>
    /// Of the names of the shown tabs, without the `gap` that follows each.
    let widths: [CGFloat]
    /// What is left free at both ends: before the first name, as much as follows the last, which keeps
    /// the names in the middle.
    let ends: CGFloat

    /// `labels` are the widths the tabs' names ask for, `menu` is that of the menu of the others, which a
    /// `gap` follows too, and `first` is where the run started last.
    init(labels: [CGFloat], gap: CGFloat, menu: CGFloat, front: Int, first: Int, room: CGFloat) {
        shown = TabFit.shown(
            widths: labels.map { $0 + gap }, room: room - gap, more: menu + gap, front: front, first: first
        )
        // Only the front tab can be shown without fitting. It gives up the ends and then is cut short.
        let hasMenu = shown.count < labels.count
        let isCramped = shown.count == 1 && labels[shown.lowerBound] > room - gap * (hasMenu ? 3 : 2) - (hasMenu ? menu : 0)
        ends = isCramped ? 0 : gap
        widths = isCramped
            ? [min(labels[shown.lowerBound], max(room - gap - (hasMenu ? menu : 0), 0))]
            : Array(labels[shown])
    }
}
