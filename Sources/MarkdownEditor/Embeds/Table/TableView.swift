import AppKit
import MarkdownCore

/// A table as it stands in the text, as wide as the page. One that is wider than that is drawn by a second
/// of these, as wide as the table, which this one scrolls.
final class TableView: NSView {
    private let layout: TableLayout
    /// The width the table was set for, in the one that is scrolled.
    private var pageWidth: CGFloat?
    private var scrollView: SidewaysScrollView?

    init(layout: TableLayout, pageWidth: CGFloat? = nil) {
        self.layout = layout
        self.pageWidth = pageWidth
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    // One that scrolls draws nothing, and is to keep neither memory nor an earlier drawing for that.
    override var wantsUpdateLayer: Bool { scrollView != nil }
    override func updateLayer() { layer?.contents = nil }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        if pageWidth == nil, newSize.width > 0 {
            scrollIfWider()
        }
    }

    private func scrollIfWider() {
        let size = layout.measure(fitting: bounds.width).size
        guard size.width - bounds.width > 0.5 else {
            if let scrollView {
                scrollView.removeFromSuperview()
                self.scrollView = nil
                needsDisplay = true
            }
            return
        }
        let table = scrollView?.documentView as? TableView ?? TableView(layout: layout, pageWidth: bounds.width)
        table.pageWidth = bounds.width
        table.setFrameSize(size)
        table.needsDisplay = true
        let scrollView = scrollView ?? SidewaysScrollView(content: table)
        scrollView.frame = bounds
        if self.scrollView == nil {
            addSubview(scrollView)
            self.scrollView = scrollView
            needsDisplay = true
        }
        // A wider page, or a narrower table, may leave less to the side than was scrolled past.
        let clipView = scrollView.contentView
        clipView.scroll(to: clipView.constrainBoundsRect(clipView.bounds).origin)
        scrollView.reflectScrolledClipView(clipView)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard scrollView == nil else { return }
        let measurement = layout.measure(fitting: pageWidth ?? bounds.width)
        let size = measurement.size
        let style = layout.style
        let lastRow = layout.rows.count - 1

        func draw(_ line: TableStyle.Line, bottom: CGFloat) {
            line.color.setFill()
            backingAlignedRect(
                NSRect(x: 0, y: bottom - line.width, width: size.width, height: line.width), options: .alignAllEdgesNearest
            ).fill(using: .sourceOver)
        }

        // Only the rows and columns to be redrawn, as a table can be thousands of rows long. Text can reach a
        // little out of its cell, so one more row is drawn on each side, and columns are taken to be wider.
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
                defer { x += width }
                let reach = text.font.pointSize
                guard x - reach < dirtyRect.maxX, x + width + reach > dirtyRect.minX else { continue }
                // Headers that take fewer lines than others stand at the bottom, by their column.
                let space = row == 0
                    ? height - padding.top - padding.bottom - TableLayout.height(of: cell, in: width - gap)
                    : 0
                cell.draw(
                    with: NSRect(x: x + gap, y: top + max(space, 0).rounded(.down), width: max(width - gap, 1), height: height),
                    options: [.usesLineFragmentOrigin, .usesFontLeading]
                )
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
