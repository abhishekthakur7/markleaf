import AppKit
import MarkdownCore

/// How tables are set. All distances are in points.
struct TableStyle {
    typealias Line = (color: NSColor, width: CGFloat)

    let cell: TextStyle
    let header: TextStyle
    let columnGap: CGFloat
    let headerPadding: (top: CGFloat, bottom: CGFloat)
    let cellPadding: (top: CGFloat, bottom: CGFloat)
    /// Added above the first row and below the last.
    let edgePadding: (top: CGFloat, bottom: CGFloat)
    /// Drawn above and below the table.
    let frame: Line?
    let headerLine: Line
    let rowLine: Line

    /// When no line is too long for its column.
    func height(of content: TableContent) -> CGFloat {
        ([content.header] + content.rows).enumerated().reduce(0) { total, row in
            let lines = row.element.map(Self.lineCount).max() ?? 0
            let lineHeight = (row.offset == 0 ? header : cell).lineHeight
            return total + rowHeight(ofContent: CGFloat(lines) * lineHeight, row: row.offset - 1, of: content.rows.count)
        }
    }

    private static func lineCount(of cell: String) -> Int {
        // TextKit, which sets the text, does not break at a vertical tab.
        cell.isEmpty ? 0 : 1 + cell.count { $0.isNewline && $0 != "\u{B}" }
    }

    /// Row -1 is the header.
    func rowHeight(ofContent height: CGFloat, row: Int, of count: Int) -> CGFloat {
        let padding = padding(ofRow: row, of: count)
        return (height + padding.top + padding.bottom).rounded(.up)
    }

    func padding(ofRow row: Int, of count: Int) -> (top: CGFloat, bottom: CGFloat) {
        guard row >= 0 else { return headerPadding }
        return (
            cellPadding.top + (row == 0 ? edgePadding.top : 0),
            cellPadding.bottom + (row == count - 1 ? edgePadding.bottom : 0)
        )
    }
}
