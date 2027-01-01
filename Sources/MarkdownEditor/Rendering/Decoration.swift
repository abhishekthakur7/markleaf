import AppKit
import MarkdownCore

/// What a line has drawn behind its text.
struct Decoration: Equatable {
    /// The part of a code block's box that is behind one of its lines.
    struct BoxPart: Equatable {
        var isTop: Bool
        var isBottom: Bool
        /// How far it is from either side of the page.
        var leading: CGFloat
        var trailing: CGFloat
    }

    /// The part of a quote's bar that is beside one of its lines.
    struct BarPart: Equatable {
        /// From the side of the column that the text starts at.
        var x: CGFloat
        var isTop: Bool
        var isBottom: Bool
    }

    /// The marker of a list item, drawn beside its text.
    struct Marker: Equatable {
        var kind: ListMarker.Kind
        /// Takes the place of the bullet or number. Its range is from the start of the line.
        var checkbox: Checkbox?
        /// From the side of the column that the text starts at to the text of the item.
        var textStart: CGFloat
    }

    var box: BoxPart?
    var quoteBars: [BarPart] = []
    /// Whether the text starts at the right, so that bars and markers are on that side of it.
    var isRightToLeft = false
    var markers: [Marker] = []
    /// Whether the line shows an embed or the edge of a box, so that there is no text to set markers beside.
    var hasNoText = false
    var isRule = false
    /// From the side of the column to what the line shows.
    var indent: CGFloat = 0
    var hasInlineCode = false
    /// Kept free above the line, outside of what is drawn.
    var spaceAbove: CGFloat = 0
    /// What the line's own height has above and below it in place of paragraph spacing.
    var marginAbove: CGFloat = 0
    var marginBelow: CGFloat = 0
    /// How far the column of text is from the sides of the page.
    var outset: CGFloat = 0
    /// How much lower the text is than in the middle of its lines.
    var drop: CGFloat = 0

    var isEmpty: Bool { box == nil && quoteBars.isEmpty && markers.isEmpty && !isRule && !hasInlineCode }
}

extension NSAttributedString.Key {
    /// On inline code, the `Theme.Box` to draw behind it.
    static let inlineCode = NSAttributedString.Key("MarkLeaf.inlineCode")
}
