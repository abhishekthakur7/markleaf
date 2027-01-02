import AppKit
import MarkdownEditor
import SwiftUI

/// The margin's sections as a list, as tall as they are up to the height it is offered, that keeps the
/// current one in view. A click or the arrows go to a section. It is a table because a lazy stack searches
/// and rebuilds its rows at every change of section.
struct MarginList: NSViewRepresentable {
    let sections: MarginSections
    let entries: [MarginSections.Entry]
    let font: FontFace
    let colors: PageColors
    let undoTarget: AnyObject
    let open: (DocumentOutline.Item) -> Void
    /// A section was clicked, and not merely come to with the arrows.
    let chose: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        let list = context.coordinator
        follow({ [weak sections] in sections?.current }, for: list) { $0.mark($1) }
        return list.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.show(entries, font: font, colors: colors)
        context.coordinator.open = open
        context.coordinator.chose = chose
        context.coordinator.tableView.undoTarget = undoTarget
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0, width.isFinite else { return nil }
        let limit = max(proposal.height ?? .infinity, 0)
        return CGSize(width: width, height: context.coordinator.height(atWidth: width, upTo: limit))
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let scrollView: NSScrollView
        var open: (DocumentOutline.Item) -> Void = { _ in }
        var chose: () -> Void = {}
        let tableView = MarginTable()
        private let column = NSTableColumn()
        private let sizer = MarginEntryView()
        private var entries: [MarginSections.Entry] = []
        private var font: FontFace?
        private var colors: PageColors?
        private var current: Int?
        /// Set while the list changes its selection itself, which is not the reader asking for anything.
        private var isUpdating = false
        /// The list cannot scroll to the current section before it has a size.
        private var isSized = false

        private static var inset: CGFloat { 4 }

        /// Rows are measured in the face they are drawn in.
        private var rowFont: NSFont? { font?.font(ofSize: MarginMetrics.textSize) }

        override init() {
            scrollView = FadingScrollView(tableView)
            super.init()
            tableView.addTableColumn(column)
            tableView.dataSource = self
            tableView.delegate = self
            tableView.target = self
            tableView.action = #selector(clicked)
            // The current section is the selected row, which its own view already tells apart.
            tableView.selectionHighlightStyle = .none
            scrollView.contentInsets = NSEdgeInsets(top: Self.inset, left: 0, bottom: Self.inset, right: 0)
        }

        func show(_ entries: [MarginSections.Entry], font: FontFace, colors: PageColors) {
            guard entries != self.entries || font != self.font || colors != self.colors else { return }
            self.entries = entries
            self.font = font
            self.colors = colors
            updating {
                tableView.reloadData()
                selectCurrent()
            }
        }

        private func selectCurrent() {
            let row = current.flatMap { entries.indices.contains($0) ? $0 : nil }
            tableView.selectRowIndexes(row.map { [$0] } ?? [], byExtendingSelection: false)
        }

        private func updating(_ change: () -> Void) {
            isUpdating = true
            change()
            isUpdating = false
        }

        func height(atWidth width: CGFloat, upTo limit: CGFloat) -> CGFloat {
            if column.width != width {
                column.width = width
                if isSized {
                    // Reloading measures hundreds of rows, at each step of a window resize.
                    refit(IndexSet(integersIn: Range(tableView.rows(in: tableView.preparedContentRect)) ?? 0..<0))
                } else {
                    tableView.reloadData()
                }
            }
            var height = 2 * Self.inset
            for index in entries.indices where height < limit {
                height += tableView(tableView, heightOfRow: index)
            }
            if !isSized {
                isSized = true
                DispatchQueue.main.async { [weak self] in self?.mark(self?.current) }
            }
            return min(height, limit)
        }

        func mark(_ index: Int?) {
            let previous = current
            current = index
            for row in [previous, index].compactMap({ $0 }) where row < tableView.numberOfRows {
                (tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? MarginEntryView)?
                    .setCurrent(row == index, animated: true)
            }
            updating(selectCurrent)
            if let index, index < tableView.numberOfRows {
                tableView.scrollRowToVisible(index)
            }
        }

        private func refit(_ rows: IndexSet) {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                tableView.noteHeightOfRows(withIndexesChanged: rows)
            }
        }

        func tableView(_ tableView: NSTableView, didAdd rowView: NSTableRowView, forRow row: Int) {
            // A row that was out of sight while the width changed still has the height it had.
            guard abs(rowView.frame.height - self.tableView(tableView, heightOfRow: row)) > 0.5 else { return }
            DispatchQueue.main.async { [weak self] in
                if let self, row < tableView.numberOfRows {
                    refit([row])
                }
            }
        }

        @objc private func clicked() {
            if entries.indices.contains(tableView.clickedRow) {
                choose(entries[tableView.clickedRow].item)
            }
        }

        private func choose(_ item: DocumentOutline.Item) {
            open(item)
            chose()
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdating else { return }
            let row = tableView.selectedRow
            if !entries.indices.contains(row) {
                // A click below the last row.
                updating(selectCurrent)
            } else if tableView.isKeyboardDriven {
                // A click selects too, and then does its own work.
                open(entries[row].item)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            entries.count
        }

        func tableView(_ tableView: NSTableView, heightOfRow index: Int) -> CGFloat {
            guard let rowFont else { return 0 }
            return sizer.height(of: entries[index], font: rowFont, atWidth: column.width)
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
            let identifier = NSUserInterfaceItemIdentifier("entry")
            let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? MarginEntryView ?? MarginEntryView()
            view.identifier = identifier
            style(view, index)
            return view
        }

        private func style(_ view: MarginEntryView, _ index: Int) {
            guard let rowFont, let colors else { return }
            let entry = entries[index]
            view.show(entry, font: rowFont, colors: colors)
            view.setCurrent(index == current, animated: false)
            view.press = { [weak self] in self?.choose(entry.item) }
        }
    }
}
