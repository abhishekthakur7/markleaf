import AppKit
import MarkdownEditor
import SwiftUI

struct OutlineSidebar: NSViewRepresentable {
    let session: DocumentSession

    func makeCoordinator() -> OutlineList {
        let controller = session.documentController
        let outline = controller.outline
        let list = OutlineList(undoTarget: controller.undoTarget, open: controller.scroll(to:))
        follow({ outline.items }, for: list) { $0.show($1) }
        follow({ outline.currentItemID }, for: list) { $0.mark($1) }
        follow({ [session] in session.fileURL }, for: list) { $0.belong(to: $1) }
        return list
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}

/// The outline as a sidebar list of sections that collapse. It has views only for the rows on screen,
/// and a change of section touches only the two rows concerned, however long the document is.
@MainActor
final class OutlineList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let scrollView = NSScrollView()
    private let tableView = SectionTableView()
    private let open: (DocumentOutline.Item) -> Void
    private var rows = OutlineRows([])
    /// The sections not hidden in a collapsed one. They follow the table's header row.
    private var shown: [OutlineRows.Row] = []
    private var collapsed: Set<String> = []
    /// The file `collapsed` was made in.
    private var documentURL: URL?
    private var currentID: DocumentOutline.Item.ID?
    /// The section whose row stands for the current one.
    private var markedID: DocumentOutline.Item.ID?
    /// Set while the list changes its selection itself, which is not the reader asking for anything.
    private var isUpdating = false

    init(undoTarget: AnyObject, open: @escaping (DocumentOutline.Item) -> Void) {
        self.open = open
        super.init()
        tableView.undoTarget = undoTarget
        tableView.addTableColumn(NSTableColumn())
        tableView.headerView = nil
        tableView.style = .sourceList
        tableView.floatsGroupRows = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(clicked)
        scrollView.documentView = tableView
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
    }

    func show(_ items: [DocumentOutline.Item]) {
        rows = OutlineRows(items)
        reload()
    }

    /// Another file's sections start expanded. Its headings can arrive before or after this does.
    func belong(to url: URL?) {
        guard url != documentURL else { return }
        documentURL = url
        collapsed = []
        reload()
    }

    private func reload() {
        shown = rows.visible(collapsed: collapsed)
        updating { tableView.reloadData() }
        mark(currentID)
    }

    /// Marks the section's row, or that of the nearest section containing it that shows.
    func mark(_ id: DocumentOutline.Item.ID?) {
        currentID = id
        let previous = markedID
        markedID = rows.id(standingFor: id, in: shown)
        let row = tableRow(of: markedID)
        updating {
            tableView.selectRowIndexes(row.map { [$0] } ?? [], byExtendingSelection: false)
            // The current row is set apart by its weight too.
            let restyled = [tableRow(of: previous), row].compactMap { $0 }
            tableView.reloadData(forRowIndexes: IndexSet(restyled), columnIndexes: [0])
        }
        if let row, markedID != previous {
            tableView.scrollRowToVisible(row)
        }
    }

    private func tableRow(of id: DocumentOutline.Item.ID?) -> Int? {
        id.flatMap { shown.position(of: $0) }.map { $0 + 1 }
    }

    private func section(atRow row: Int) -> OutlineRows.Row? {
        shown.indices.contains(row - 1) ? shown[row - 1] : nil
    }

    private func updating(_ change: () -> Void) {
        isUpdating = true
        change()
        isUpdating = false
    }

    @objc private func toggle(_ button: NSButton) {
        collapsed.formSymmetricDifference([rows.path(of: button.tag)])
        let before = shown
        shown = rows.visible(collapsed: collapsed)
        let gone = before.indices.filter { shown.position(of: before[$0].id) == nil }
        let new = shown.indices.filter { before.position(of: shown[$0].id) == nil }
        updating {
            tableView.beginUpdates()
            tableView.removeRows(at: IndexSet(gone.map { $0 + 1 }), withAnimation: .effectFade)
            tableView.insertRows(at: IndexSet(new.map { $0 + 1 }), withAnimation: .effectFade)
            tableView.endUpdates()
            // For the chevrons.
            tableView.reloadData(
                forRowIndexes: IndexSet(integersIn: Range(tableView.rows(in: tableView.visibleRect)) ?? 0..<0),
                columnIndexes: [0]
            )
        }
        mark(currentID)
    }

    @objc private func clicked() {
        // A click on the row that is selected already changes no selection.
        openSection(atRow: tableView.clickedRow)
    }

    private func openSection(atRow row: Int) {
        if let section = section(atRow: row) {
            open(section.item)
        }
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdating else { return }
        if tableView.selectedRow < 0 {
            // A click below the last row.
            mark(currentID)
        } else {
            openSection(atRow: tableView.selectedRow)
        }
    }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int {
        shown.count + 1
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        row == 0
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        row > 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let section = section(atRow: row) else {
            let header = NSTableCellView()
            let label = NSTextField(labelWithString: "Outline")
            header.addSubview(label)
            header.textField = label
            return header
        }
        let identifier = NSUserInterfaceItemIdentifier("section")
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? SectionCell ?? SectionCell()
        cell.identifier = identifier
        cell.chevron.target = self
        cell.chevron.action = #selector(toggle)
        cell.show(
            section,
            isCollapsed: section.hasSubsections && collapsed.contains(rows.path(of: section.id)),
            isCurrent: section.id == markedID
        )
        return cell
    }
}

private final class SectionCell: NSTableCellView {
    private static let indentation: CGFloat = 14

    let chevron = NSButton()
    private let label = NSTextField(labelWithString: "")
    private lazy var indent = chevron.leadingAnchor.constraint(equalTo: leadingAnchor)

    init() {
        super.init(frame: .zero)
        chevron.isBordered = false
        chevron.imagePosition = .imageOnly
        chevron.contentTintColor = .secondaryLabelColor
        chevron.symbolConfiguration = NSImage.SymbolConfiguration(textStyle: .caption2)
            .applying(.init(pointSize: 10, weight: .bold))
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = label
        for view in [chevron, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            indent,
            chevron.widthAnchor.constraint(equalToConstant: Self.indentation),
            label.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ section: OutlineRows.Row, isCollapsed: Bool, isCurrent: Bool) {
        indent.constant = CGFloat(section.depth) * Self.indentation
        chevron.isHidden = !section.hasSubsections
        chevron.tag = section.id
        chevron.image = NSImage(
            systemSymbolName: isCollapsed ? "chevron.right" : "chevron.down",
            accessibilityDescription: "Subsections of \(section.item.title)"
        )
        label.stringValue = section.item.title
        label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: isCurrent ? .semibold : .regular)
        toolTip = section.item.title
    }
}
