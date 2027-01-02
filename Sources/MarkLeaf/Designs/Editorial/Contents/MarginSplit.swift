import SwiftUI

/// What a view in the margin is to `MarginSplit`, which places it. The upper section is 0, the lower 1.
enum MarginPart: LayoutValueKey, Equatable {
    case heading(Int)
    case list(Int)
    /// Lies over the lower section's rule, and has no height unless it can move.
    case divider

    static let defaultValue: MarginPart? = nil
}

extension View {
    func marginPart(_ part: MarginPart) -> some View {
        layoutValue(key: MarginPart.self, value: part)
    }
}

/// One section of the margin above another, each a heading over a list. The lists are as tall as what
/// they list while both fit. Otherwise `split` is the upper one's share, which leaves each list three
/// rows, and what one leaves the other has.
struct MarginSplit: Layout {
    let split: Double
    let gap: CGFloat
    let maxHeight: CGFloat

    private static let dividerReach: CGFloat = 7
    private static let leastList = 3 * MarginMetrics.rowHeight

    static func heights(upper: CGFloat, lower: CGFloat, room: CGFloat, split: Double) -> (upper: CGFloat, lower: CGFloat) {
        let room = max(room, 0)
        if upper + lower <= room { return (upper, lower) }
        // Half each where there are not three rows for both.
        let shared = room < 2 * leastList ? room / 2 : min(max(room * split, leastList), room - leastList)
        if upper < shared { return (upper, room - upper) }
        if lower < room - shared { return (room - lower, lower) }
        return (shared, room - shared)
    }

    /// The split that leaves the upper list `height` of the `room` the two have, or nil if that is too little
    /// to share.
    static func split(leavingUpper height: CGFloat, of room: CGFloat) -> Double? {
        guard room > 2 * leastList else { return nil }
        return min(max(height, leastList), room - leastList) / room
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let height = frames(width: width, subviews: subviews).map(\.maxY).max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(width: bounds.width, subviews: subviews)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(width: CGFloat, subviews: Subviews) -> [CGRect] {
        func subview(_ part: MarginPart) -> LayoutSubview? {
            subviews.first { $0[MarginPart.self] == part }
        }
        let headings = (0...1).map { subview(.heading($0))?.sizeThatFits(ProposedViewSize(width: width, height: nil)).height ?? 0 }
        let between = headings[0] > 0 && headings[1] > 0 ? gap : 0
        let room = max(maxHeight - headings[0] - headings[1] - between, 0)
        let natural = (0...1).map {
            subview(.list($0))?.sizeThatFits(ProposedViewSize(width: width, height: room)).height ?? 0
        }
        let lists = Self.heights(upper: natural[0], lower: natural[1], room: room, split: split)
        let lowerTop = headings[0] + lists.upper + between
        // A divider that cannot move is given no height, so that it is not there to be pointed at.
        let canMove = Self.heights(upper: natural[0], lower: natural[1], room: room, split: 0)
            != Self.heights(upper: natural[0], lower: natural[1], room: room, split: 1)

        return subviews.map { subview in
            let (y, height): (CGFloat, CGFloat) = switch subview[MarginPart.self] {
            case .heading(0): (0, headings[0])
            case .list(0): (headings[0], lists.upper)
            case .heading: (lowerTop, headings[1])
            case .list: (lowerTop + headings[1], lists.lower)
            case .divider: (lowerTop - Self.dividerReach, canMove ? 2 * Self.dividerReach : 0)
            case nil: (0, 0)
            }
            return CGRect(x: 0, y: y, width: width, height: height)
        }
    }
}
