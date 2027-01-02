import AppKit
import MarkdownCore

final class TableView: NSView {
    private let layout: TableLayout

    init(layout: TableLayout) {
        self.layout = layout
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let measurement = layout.measure(fitting: bounds.width)
        let size = measurement.size
        let style = layout.style
        let lastRow = layout.rows.count - 1

        func draw(_ line: TableStyle.Line, bottom: CGFloat) {
            line.color.setFill()
            backingAlignedRect(
                NSRect(x: 0, y: bottom - line.width, width: size.width, height: line.width), options: .alignAllEdgesNearest
            ).fill(using: .sourceOver)
        }

        // Only the rows to be redrawn, as a table can be thousands of them long. Text can reach a little out
        // of its row, so one more is drawn on each side.
        let first = max(measurement.rowBottoms.partitioningIndex { $0 > dirtyRect.minY } - 1, 0)
        var y = first > 0 ? measurement.rowBottoms[first - 1] : 0
        for row in first..<layout.rows.count {
            let cells = layout.rows[row]
            let isPast = y >= dirtyRect.maxY
            let height = measurement.rowHeights[row]
            let text = row == 0 ? style.header : style.cell
            let padding = style.padding(ofRow: row - 1, of: lastRow)
            let top = y + padding.top - text.drop
            var x: CGFloat = 0
            for (column, cell) in cells.enumerated() {
                let width = measurement.columnWidths[column]
                let gap = measurement.gap(before: column)
                // Headers that take fewer lines than others stand at the bottom, by their column.
                let space = row == 0
                    ? height - padding.top - padding.bottom - TableLayout.height(of: cell, in: width - gap)
                    : 0
                cell.draw(
                    with: NSRect(x: x + gap, y: top + max(space, 0).rounded(.down), width: max(width - gap, 1), height: height),
                    options: [.usesLineFragmentOrigin, .usesFontLeading]
                )
                x += width
            }
            y += height
            // The header is underlined even with no rows below, or one with nothing in it would not show.
            if row < lastRow || row == 0 {
                draw(row == 0 ? style.headerLine : style.rowLine, bottom: y)
            }
            if isPast { break }
        }
        if let frame = style.frame {
            draw(frame, bottom: frame.width)
            draw(frame, bottom: size.height)
        }
    }
}
