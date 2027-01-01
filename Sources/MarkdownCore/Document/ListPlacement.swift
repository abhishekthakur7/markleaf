import Foundation

/// How a block sits in the lists around it.
///
/// Hiding `markers` and `indentation`, along with the block's `hiddenRanges`, leaves each line with
/// just its text, to be drawn where the text of an item at `level` goes.
public struct ListPlacement: Sendable, Equatable {
    /// How many lists the block is in, so 1 for one that is not nested.
    public let level: Int
    /// Whether the innermost list sets its items without space between them.
    public let isTight: Bool
    /// The items that begin in this block, outermost first. `- 1. text` begins two on one line. An
    /// item with nothing after its marker has a paragraph for that line alone. A block without
    /// markers continues an item.
    public internal(set) var markers: [ListMarker]
    /// The blanks at the start of lines that place them in the item, in document order. In code and
    /// HTML, those beyond what the item calls for are content and not included, nor is a tab that
    /// is only partly called for.
    public internal(set) var indentation: [NSRange]
    /// For each quote around the block that is itself in a list, the level of the item it is in,
    /// outermost first. The rest of the block's `quoteDepth` lies outside the lists.
    let quoteLevels: [Int]

    public init(
        level: Int,
        isTight: Bool,
        markers: [ListMarker] = [],
        indentation: [NSRange] = [],
        quoteLevels: [Int] = []
    ) {
        self.level = level
        self.isTight = isTight
        self.markers = markers
        self.indentation = indentation
        self.quoteLevels = quoteLevels
    }
}
