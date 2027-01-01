import AppKit
import SwiftUI

/// The open folder as a tree of rows. A click or the arrows preview a file, a double click or Return
/// keeps it, and a folder is unfolded and folded.
struct FileList: View {
    nonisolated static let rowHeight: CGFloat = 26

    let workspace: Workspace

    var body: some View {
        FileTable(
            workspace: workspace,
            rows: workspace.folder?.rows ?? [],
            front: workspace.front.targetURL,
            open: workspace.tabs.compactMap { tab in
                tab.targetURL.map {
                    OpenFile(url: $0, isPreview: workspace.isPreview(tab), isUnsaved: tab.hasUnsavedChanges)
                }
            }
        )
    }
}

/// What rows show of a tab, so that they are drawn again when it changes.
private struct OpenFile: Equatable {
    let url: URL
    let isPreview: Bool
    let isUnsaved: Bool
}

private struct FileTable: NSViewRepresentable {
    let workspace: Workspace
    let rows: [FolderTree.Row]
    let front: URL?
    let open: [OpenFile]

    func makeCoordinator() -> FileRows {
        FileRows(workspace: workspace)
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        context.coordinator.show(rows, open: open, front: front)
    }
}

/// An AppKit table, which has views only for the rows on screen and tells a first click from a
/// second without waiting for the second.
@MainActor
private final class FileRows: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scrollView = NSScrollView()
    private let tableView = FileTableView()
    private let workspace: Workspace
    private var rows: [FolderTree.Row] = []
    /// The rows of each name, so that finding one does not go through them all.
    private var named: [String: [Int]] = [:]
    private var open: [OpenFile] = []
    private var front: URL?
    /// The folder the keyboard is on. Otherwise the front file's row is selected.
    private var cursor: URL?
    /// Set while the list changes its selection itself, which is not the reader asking for anything.
    private var isUpdating = false

    init(workspace: Workspace) {
        self.workspace = workspace
        super.init()
        tableView.addTableColumn(NSTableColumn())
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.rowSizeStyle = .custom
        tableView.rowHeight = FileList.rowHeight
        tableView.intercellSpacing = .zero
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(clicked)
        tableView.doubleAction = #selector(doubleClicked)
        tableView.files = self
        tableView.setAccessibilityLabel("Files")
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
    }

    func show(_ rows: [FolderTree.Row], open: [OpenFile], front: URL?) {
        tableView.undoTarget = workspace.front.documentController.undoTarget
        let frontMoved = front != self.front
        if frontMoved {
            cursor = nil
        }
        let sameRows = rows == self.rows
        guard !sameRows || open != self.open || frontMoved else { return }
        self.rows = rows
        if !sameRows {
            named = Dictionary(grouping: rows.indices) { rows[$0].entry.name }
        }
        self.open = open
        self.front = front
        updating {
            if sameRows {
                let visible = Range(tableView.rows(in: tableView.visibleRect)) ?? 0..<0
                tableView.reloadData(forRowIndexes: IndexSet(integersIn: visible), columnIndexes: [0])
                tableView.enumerateAvailableRowViews { view, row in style(view, atRow: row) }
            } else {
                tableView.reloadData()
            }
        }
        selectCurrent()
        if frontMoved, let row = frontRow {
            tableView.scrollRowToVisible(row)
        }
    }

    private var frontRow: Int? {
        guard let front else { return nil }
        let files = named[front.lastPathComponent, default: []].filter { !rows[$0].entry.isFolder }
        // The row of that very path, if there is one, before one that leads to the same file.
        return files.first { rows[$0].entry.url.path == front.path }
            ?? files.first { marks(atRow: $0).isFront }
    }

    private func selectCurrent() {
        let row = cursor.flatMap { url in named[url.lastPathComponent]?.first { rows[$0].entry.url == url } }
            ?? frontRow
        updating {
            tableView.selectRowIndexes(row.map { [$0] } ?? [], byExtendingSelection: false)
        }
    }

    private func updating(_ change: () -> Void) {
        isUpdating = true
        change()
        isUpdating = false
    }

    private func entry(atRow row: Int) -> FolderTree.Entry? {
        rows.indices.contains(row) ? rows[row].entry : nil
    }

    private func marks(atRow row: Int) -> FileMarks {
        entry(atRow: row).map { workspace.marks(of: $0) } ?? FileMarks()
    }

    private func preview(_ entry: FolderTree.Entry) {
        guard !entry.isFolder else { return }
        Task {
            await workspace.preview(entry.url)
            // A file that did not arrive leaves the front one where it was.
            if workspace.front.targetURL == front {
                selectCurrent()
            }
        }
    }

    private func keep(_ entry: FolderTree.Entry) {
        guard !entry.isFolder else { return }
        Task { await workspace.keep(entry.url) }
    }

    func toggle(atRow row: Int) {
        if let entry = entry(atRow: row) {
            workspace.folder?.toggle(entry)
        }
    }

    @objc private func toggle(_ button: NSButton) {
        toggle(atRow: tableView.row(for: button))
    }

    @objc private func clicked() {
        // A click on the row that is selected already changes no selection.
        if let entry = entry(atRow: tableView.clickedRow) {
            preview(entry)
        }
    }

    @objc private func doubleClicked() {
        if let entry = entry(atRow: tableView.clickedRow) {
            keep(entry)
        }
    }

    func isFolder(atRow row: Int) -> Bool {
        entry(atRow: row)?.isFolder == true
    }

    func keepSelection() {
        guard let entry = entry(atRow: tableView.selectedRow) else { return }
        if entry.isFolder {
            workspace.folder?.toggle(entry)
        } else {
            keep(entry)
        }
    }

    /// The right arrow unfolds a folder, and then goes into it.
    func stepIn() {
        let row = tableView.selectedRow
        guard rows.indices.contains(row), rows[row].entry.isFolder else { return }
        if !rows[row].isExpanded {
            cursor = rows[row].entry.url
            toggle(atRow: row)
        } else if rows.indices.contains(row + 1), rows[row + 1].depth > rows[row].depth {
            move(to: row + 1)
        }
    }

    /// The left arrow folds a folder, and otherwise goes to the folder around.
    func stepOut() {
        let row = tableView.selectedRow
        guard rows.indices.contains(row) else { return }
        if rows[row].isExpanded {
            cursor = rows[row].entry.url
            toggle(atRow: row)
        } else if let parent = rows.indexOfFolder(around: row) {
            move(to: parent)
        }
    }

    private func move(to row: Int) {
        tableView.selectRowIndexes([row], byExtendingSelection: false)
        tableView.scrollRowToVisible(row)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdating else { return }
        guard let entry = entry(atRow: tableView.selectedRow) else {
            // A click below the last row.
            selectCurrent()
            return
        }
        cursor = entry.isFolder ? entry.url : nil
        preview(entry)
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        rows.count
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        entry(atRow: row)?.name
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = HoverRowView()
        style(view, atRow: row)
        return view
    }

    private func style(_ view: NSTableRowView, atRow row: Int) {
        (view as? HoverRowView)?.isHollow = marks(atRow: row).isPreview
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row) else { return nil }
        let identifier = NSUserInterfaceItemIdentifier("file")
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? FileCell ?? FileCell()
        cell.identifier = identifier
        cell.chevron.target = self
        cell.chevron.action = #selector(toggle(_:))
        cell.show(rows[row], marks: marks(atRow: row))
        return cell
    }
}

/// Right, left and Return act on the tree, and a click on a folder unfolds it without taking the
/// selection from the front file.
private final class FileTableView: SectionTableView {
    weak var files: FileRows?

    override func mouseDown(with event: NSEvent) {
        let row = row(at: convert(event.locationInWindow, from: nil))
        guard let files, files.isFolder(atRow: row) else { return super.mouseDown(with: event) }
        window?.makeFirstResponder(self)
        files.toggle(atRow: row)
    }

    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard modifiers.isEmpty, let files else { return super.keyDown(with: event) }
        switch event.specialKey {
        case .rightArrow: files.stepIn()
        case .leftArrow: files.stepOut()
        case .carriageReturn, .enter: files.keepSelection()
        default: super.keyDown(with: event)
        }
    }
}

private final class FileCell: NSTableCellView {
    private static let indentation: CGFloat = 16

    let chevron = NSButton()
    private let icon = NSImageView()
    private let label = NSTextField(labelWithString: "")
    private let dot = NSImageView()
    private lazy var indent = chevron.leadingAnchor.constraint(equalTo: leadingAnchor)

    init() {
        super.init(frame: .zero)
        chevron.isBordered = false
        chevron.imagePosition = .imageOnly
        chevron.symbolConfiguration = .init(pointSize: 9, weight: .bold)
        chevron.refusesFirstResponder = true
        icon.symbolConfiguration = .init(pointSize: 13, weight: .regular)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        dot.symbolConfiguration = .init(pointSize: 7, weight: .regular)
        dot.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: "Unsaved changes")
        dot.toolTip = "Unsaved changes"
        textField = label
        for view in [chevron, icon, label, dot] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        let labelEnd = label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2)
        labelEnd.priority = .defaultHigh
        NSLayoutConstraint.activate([
            indent,
            chevron.widthAnchor.constraint(equalToConstant: 12),
            icon.centerXAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 13),
            label.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 26),
            labelEnd,
            label.trailingAnchor.constraint(lessThanOrEqualTo: dot.leadingAnchor, constant: -4),
            dot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { tint() }
    }

    private func tint() {
        let isEmphasized = backgroundStyle == .emphasized
        for view in [icon, dot] {
            view.contentTintColor = isEmphasized ? .alternateSelectedControlTextColor
                : view === dot ? .labelColor : .secondaryLabelColor
        }
        chevron.contentTintColor = isEmphasized ? .alternateSelectedControlTextColor : .secondaryLabelColor
    }

    func show(_ row: FolderTree.Row, marks: FileMarks) {
        let entry = row.entry
        indent.constant = CGFloat(row.depth) * Self.indentation
        chevron.isHidden = !entry.isFolder
        chevron.image = NSImage(
            systemSymbolName: row.isExpanded ? "chevron.down" : "chevron.right",
            accessibilityDescription: "\(row.isExpanded ? "Fold" : "Unfold") \(entry.name)"
        )
        let glyph = FileGlyph(entry)
        let kind = switch glyph {
        case .folder: "Folder"
        case .markdown: "Markdown file"
        case .plainText: "File"
        }
        icon.image = NSImage(
            systemSymbolName: glyph.symbolName(isKept: marks.isKept),
            accessibilityDescription: marks.isPreview ? "\(kind), preview" : kind
        )
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: marks.isFront ? .semibold : .regular)
        label.font = marks.isPreview ? font.adding(.italic) : font
        label.stringValue = entry.name
        dot.isHidden = !marks.isUnsaved
        toolTip = entry.name
        tint()
    }
}
