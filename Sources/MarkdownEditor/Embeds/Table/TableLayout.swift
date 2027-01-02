import AppKit
import MarkdownCore

/// Column widths and row heights for a table at a given width.
final class TableLayout {
    struct Measurement {
        /// Each with the gap before it.
        let columnWidths: [CGFloat]
        let gap: CGFloat
        let rowHeights: [CGFloat]
        /// From the top of the table.
        let rowBottoms: [CGFloat]
        /// Exactly the width asked for where the table fits in it, which the columns added up can miss by a
        /// rounding error.
        let width: CGFloat

        var size: CGSize {
            CGSize(width: width, height: rowBottoms.last ?? 0)
        }

        func gap(before column: Int) -> CGFloat {
            column == 0 ? 0 : gap
        }
    }

    let style: TableStyle
    /// The first is the header.
    let rows: [[NSAttributedString]]
    /// Of each cell with no line wrapped.
    private let unwrappedSizes: [[CGSize]]
    /// Of what is in the columns, without the gaps.
    private let naturalWidths: [CGFloat]
    /// What they take with every word whole and none too narrow to read.
    private let leastWidths: [CGFloat]
    /// A few characters. Text in a narrower column goes down it a letter or two at a time.
    private let readableWidth: CGFloat
    private var cached: (width: CGFloat, measurement: Measurement)?

    init(content: TableContent, style: TableStyle) {
        self.style = style
        let columnCount = max(content.header.count, content.rows.map(\.count).max() ?? 0)

        func cells(_ texts: [String], _ text: TextStyle) -> [NSAttributedString] {
            (0..<columnCount).map { column in
                let alignment: NSTextAlignment = switch column < content.alignments.count ? content.alignments[column] : .leading {
                case .leading: .left
                case .center: .center
                case .trailing: .right
                }
                return NSAttributedString(
                    string: column < texts.count ? texts[column] : "", attributes: text.drawingAttributes(alignment: alignment)
                )
            }
        }

        let rows = [cells(content.header, style.header)] + content.rows.map { cells($0, style.cell) }
        self.rows = rows
        let unwrappedSizes = rows.map { $0.map { $0.size() } }
        self.unwrappedSizes = unwrappedSizes
        let readableWidth = 2.5 * style.cell.font.pointSize
        self.readableWidth = readableWidth
        // Longer text wraps, so that one column does not take the room of all others. So does a longer word,
        // which is then read without scrolling from one end of it to the other.
        let widestColumn = 20 * style.cell.font.pointSize
        naturalWidths = (0..<columnCount).map { column in
            let widest = unwrappedSizes.map { ceil($0[column].width) }.max() ?? 0
            return min(widest, widestColumn)
        }
        leastWidths = zip(naturalWidths, 0...).map { natural, column in
            let widestWord = rows.map { Self.widestWord(in: $0[column]) }.max() ?? 0
            return min(max(ceil(widestWord), readableWidth), natural)
        }
    }

    private static func widestWord(in cell: NSAttributedString) -> CGFloat {
        guard cell.length > 0 else { return 0 }
        let attributes = cell.attributes(at: 0, effectiveRange: nil)
        return cell.string.split(separator: " ").map { ($0 as NSString).size(withAttributes: attributes).width }.max() ?? 0
    }

    /// The gaps give way before a column gets too narrow to read, down to a third of what they are, or less
    /// where even that would take half the width.
    private func gap(fitting width: CGFloat) -> CGFloat {
        let count = naturalWidths.count
        let readable = naturalWidths.reduce(0) { $0 + min($1, readableWidth) }
        let spare = (width - readable) / CGFloat(max(count - 1, 1))
        return max(min(spare, style.columnGap), min(style.columnGap / 3, width / CGFloat(2 * count)))
    }

    /// The columns share the whole width in proportion to what is in them. Where that is not enough for
    /// all of it, the widest give way first and their text wraps. None gets narrower than its least width,
    /// so where those do not fit, the columns add up to more than `width`.
    private func columnWidths(fitting width: CGFloat, gap: CGFloat) -> [CGFloat] {
        let gaps = naturalWidths.indices.map { $0 == 0 ? 0 : gap }
        let whole = zip(naturalWidths, gaps).map(+)
        let natural = whole.reduce(0, +)
        let room = width - gaps.reduce(0, +)
        if natural <= width {
            // Only a single column with nothing in it takes no room at all.
            return natural > 0 ? whole.map { $0 * width / natural } : [width]
        }
        let contents = Self.levelled(naturalWidths, above: leastWidths, to: max(room, leastWidths.reduce(0, +)))
        return zip(contents, gaps).map(+)
    }

    /// `widths` brought down to add up to `total` by cutting the widest to one level, none below its floor.
    /// The floors must add up to no more than that.
    private static func levelled(_ widths: [CGFloat], above floors: [CGFloat], to total: CGFloat) -> [CGFloat] {
        func cut(at level: CGFloat) -> [CGFloat] {
            zip(widths, floors).map { max($1, min($0, level)) }
        }
        // Between two of these the sum grows evenly with the level.
        var below: CGFloat = 0
        for level in (widths + floors).sorted() {
            let sum = cut(at: level).reduce(0, +)
            if sum > total {
                let sumBelow = cut(at: below).reduce(0, +)
                return cut(at: below + (level - below) * (total - sumBelow) / (sum - sumBelow))
            }
            below = level
        }
        return widths
    }

    func measure(fitting width: CGFloat) -> Measurement {
        // A view's bounds can be a hair off the width it was made for, which is not worth measuring every
        // row again.
        if let cached, abs(cached.width - width) < 0.5 {
            return cached.measurement
        }
        let gap = gap(fitting: width)
        let columnWidths = columnWidths(fitting: width, gap: gap)
        let rowHeights = rows.enumerated().map { row, cells in
            let tallest = cells.enumerated().map { column, cell in
                let available = columnWidths[column] - (column == 0 ? 0 : gap)
                // A cell with no line to wrap is as tall at any width, which spares measuring it again.
                let unwrapped = unwrappedSizes[row][column]
                return cell.length > 0 && unwrapped.width <= available
                    ? unwrapped.height : Self.height(of: cell, in: available)
            }.max() ?? 0
            return style.rowHeight(ofContent: tallest, row: row - 1, of: rows.count - 1)
        }
        let measurement = Measurement(
            columnWidths: columnWidths, gap: gap, rowHeights: rowHeights,
            rowBottoms: rowHeights.reduce(into: []) { $0.append(($0.last ?? 0) + $1) },
            width: max(width, leastWidths.reduce(0, +) + gap * CGFloat(leastWidths.count - 1))
        )
        cached = (width, measurement)
        return measurement
    }

    static func height(of cell: NSAttributedString, in width: CGFloat) -> CGFloat {
        // An empty string carries no attributes and would measure as a line of the default font.
        guard cell.length > 0 else { return 0 }
        let available = CGSize(width: max(width, 1), height: .greatestFiniteMagnitude)
        return cell.boundingRect(with: available, options: [.usesLineFragmentOrigin, .usesFontLeading]).height
    }
}
