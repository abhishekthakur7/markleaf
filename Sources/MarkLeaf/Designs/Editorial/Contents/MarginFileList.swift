import AppKit
import MarkdownEditor
import SwiftUI

/// The folder's tree as a list, as tall as its rows up to the height it is offered. A click looks at a
/// file or folds a folder and a second click keeps the file. The arrow keys move through the rows, look
/// at the files they come to, fold folders and unfold and enter them, and Return keeps. Typing a name
/// goes to it.
struct MarginFileList: NSViewRepresentable {
    struct Actions {
        let preview: (URL) -> Void
        let keep: (URL) -> Void
        let toggle: (FolderTree.Entry) -> Void
    }

    let files: [MarginFile]
    /// The file of the front tab, whether or not it has a row.
    let front: URL?
    let font: FontFace
    let colors: PageColors
    let undoTarget: AnyObject
    let actions: Actions

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let list = context.coordinator
        list.actions = actions
        list.tableView.undoTarget = undoTarget
        list.show(files, front: front, font: font, colors: colors)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite else { return nil }
        let rows = CGFloat(files.count) * MarginMetrics.rowHeight
        return CGSize(width: width, height: min(rows, max(proposal.height ?? rows, 0)))
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        let scrollView: FadingScrollView
        let tableView = MarginTable()
        var actions: Actions?
        private var files: [MarginFile] = []
        private var font: FontFace?
        private var colors: PageColors?
        private var front: URL?
        /// The row the arrow keys move from, or nil for the front file's.
        private var cursor: URL?
        /// The file of the last single click. A second click keeps it, whatever has come under the
        /// pointer since.
        private var clicked: URL?
        private var isUpdating = false
        /// Set from when another file comes to the front until the reader does something in the list,
        /// as the height the list has for that file can arrive after it does.
        private var revealsFront = false

        override init() {
            scrollView = FadingScrollView(tableView)
            super.init()
            tableView.addTableColumn(NSTableColumn())
            tableView.rowHeight = MarginMetrics.rowHeight
            tableView.focusRingType = .none
            tableView.dataSource = self
            tableView.delegate = self
            tableView.target = self
            tableView.action = #selector(tableClicked)
            tableView.doubleAction = #selector(clickedAgain)
            tableView.keyCommand = { [weak self] key in self?.handle(key) ?? false }
            tableView.keyboardChanged = { [weak self] in self?.markKeyboardRow() }
            tableView.used = { [weak self] in self?.revealsFront = false }
            tableView.takesPress = { [weak self] row in self?.toggleFolder(atRow: row) ?? false }
            scrollView.heightChanged = { [weak self] in self?.revealFront() }
            tableView.setAccessibilityLabel("Files")
        }

        func show(_ files: [MarginFile], front: URL?, font: FontFace, colors: PageColors) {
            let isNewFront = front != self.front
            guard isNewFront || files != self.files || font != self.font || colors != self.colors else { return }
            self.files = files
            self.font = font
            self.colors = colors
            if isNewFront {
                self.front = front
                cursor = nil
            }
            updating {
                tableView.reloadData()
                selectCursor()
            }
            if isNewFront {
                revealsFront = true
                DispatchQueue.main.async { [weak self] in self?.revealFront() }
            }
        }

        private func revealFront() {
            // At no height, that of a folded section, it would only move the row to the top.
            if revealsFront, scrollView.bounds.height > 0, let row = frontRow {
                tableView.scrollRowToVisible(row)
            }
        }

        private func row(of url: URL?) -> Int? {
            url.flatMap { url in files.firstIndex { $0.entry.url == url } }
        }

        private var frontRow: Int? {
            front.flatMap { front in
                files.lazy.map(\.row).indexOfFront(front, among: files.indices) { files[$0].marks.isFront }
            }
        }

        private var cursorRow: Int? {
            row(of: cursor) ?? frontRow
        }

        private func selectCursor() {
            tableView.selectRowIndexes(cursorRow.map { [$0] } ?? [], byExtendingSelection: false)
        }

        private func updating(_ change: () -> Void) {
            isUpdating = true
            change()
            isUpdating = false
        }

        private func markKeyboardRow() {
            tableView.enumerateAvailableRowViews { _, row in
                (tableView.view(atColumn: 0, row: row, makeIfNecessary: false) as? MarginFileView)?
                    .hasKeyboardRing = hasRing(row)
            }
        }

        private func hasRing(_ row: Int) -> Bool {
            tableView.isKeyboardDriven && row == tableView.selectedRow
        }

        private func press(_ entry: FolderTree.Entry) {
            if entry.isFolder {
                actions?.toggle(entry)
            } else {
                actions?.preview(entry.url)
            }
        }

        @objc private func tableClicked() {
            click(row: tableView.clickedRow)
        }

        /// A press on a folder leaves the selection, and so where the arrows move from, as it is.
        private func toggleFolder(atRow row: Int) -> Bool {
            guard files.indices.contains(row), files[row].entry.isFolder else { return false }
            clicked = nil
            actions?.toggle(files[row].entry)
            return true
        }

        private func click(row: Int) {
            clicked = files.indices.contains(row) ? files[row].entry.url : nil
            if clicked != nil {
                press(files[row].entry)
            }
        }

        @objc private func clickedAgain() {
            if tableView.isSecondClick, let row = row(of: clicked) {
                settle(files[row].entry)
            }
        }

        /// What a second click or Return does.
        private func settle(_ entry: FolderTree.Entry) {
            if entry.isFolder {
                actions?.toggle(entry)
            } else {
                actions?.keep(entry.url)
            }
        }

        private func handle(_ key: MarginTable.Key) -> Bool {
            guard let row = cursorRow else { return false }
            let file = files[row]
            switch key {
            case .open:
                settle(file.entry)
            case .unfold:
                if file.entry.isFolder, !file.row.isExpanded {
                    actions?.toggle(file.entry)
                } else if file.entry.isFolder, let first = files.lazy.map(\.row).indexOfFirstInside(row) {
                    move(to: first)
                }
            case .fold:
                if file.entry.isFolder, file.row.isExpanded {
                    actions?.toggle(file.entry)
                } else if let parent = files.lazy.map(\.row).indexOfFolder(around: row) {
                    move(to: parent)
                }
            }
            return true
        }

        private func move(to row: Int) {
            tableView.selectRowIndexes([row], byExtendingSelection: false)
            tableView.scrollRowToVisible(row)
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isUpdating else { return }
            let row = tableView.selectedRow
            guard files.indices.contains(row) else {
                // A click below the last row.
                updating(selectCursor)
                return
            }
            let entry = files[row].entry
            cursor = entry.url
            markKeyboardRow()
            // A click selects too, and then does its own work.
            if tableView.isKeyboardDriven, !entry.isFolder {
                actions?.preview(entry.url)
            }
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            files.count
        }

        func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
            files.indices.contains(row) ? files[row].entry.name : nil
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let font, let colors else { return nil }
            let identifier = NSUserInterfaceItemIdentifier("file")
            let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? MarginFileView ?? MarginFileView()
            view.identifier = identifier
            let file = files[row]
            view.show(file, font: font.font(ofSize: MarginMetrics.textSize), colors: colors)
            view.hasKeyboardRing = hasRing(row)
            view.press = { [weak self] in self?.press(file.entry) }
            view.keep = { [weak self] in self?.actions?.keep(file.entry.url) }
            return view
        }
    }
}
