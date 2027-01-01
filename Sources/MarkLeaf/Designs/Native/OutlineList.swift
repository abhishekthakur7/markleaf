import AppKit
import MarkdownEditor
import SwiftUI

/// Which of a document's sections are collapsed. It outlives the lists that show it, so that each
/// tab finds its own as it was left.
final class OutlineFolds {
    fileprivate var collapsed: Set<String> = []
    /// The file `collapsed` was made in.
    fileprivate var documentURL: URL?
}

struct OutlineSidebar: NSViewRepresentable {
    let session: DocumentSession
    let folds: OutlineFolds
    let style: OutlineList.Style

    func makeCoordinator() -> OutlineList {
        let controller = session.documentController
        let outline = controller.outline
        let list = OutlineList(
            style: style, folds: folds, undoTarget: controller.undoTarget, open: controller.scroll(to:)
        )
        // Weakly, as what is followed keeps the closure, and a closed tab would never be let go.
        follow({ [weak outline] in outline?.items ?? [] }, for: list) { $0.show($1) }
        follow({ [weak outline] in outline?.currentItemID }, for: list) { $0.mark($1) }
        follow({ [weak session] in session?.fileURL }, for: list) { $0.belong(to: $1) }
        return list
    }

    func makeNSView(context: Context) -> NSScrollView {
        context.coordinator.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {}
}

/// The outline as a list of sections that collapse. It has views only for the rows on screen,
/// and a change of section touches only the two rows concerned, however long the document is.
@MainActor
final class OutlineList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    enum Style {
        /// The whole sidebar, under a heading of its own.
        case sidebar
        /// A part of the sidebar, whose heading is outside the list. The current section is told by
        /// its colour alone.
        case panel
    }

    let scrollView = NSScrollView()
    private let tableView = SectionTableView()
    private let open: (DocumentOutline.Item) -> Void
    private var rows = OutlineRows([])
    private let style: Style
    private let folds: OutlineFolds
    private var topLevel = 1
    /// The sections not hidden in a collapsed one. They follow the table's header row, if it has one.
    private var shown: [OutlineRows.Row] = []
    private var currentID: DocumentOutline.Item.ID?
    /// The section whose row stands for the current one.
    private var markedID: DocumentOutline.Item.ID?
    /// Set while the list changes its selection itself, which is not the reader asking for anything.
    private var isUpdating = false

    private var headerRows: Int { style == .sidebar ? 1 : 0 }

    init(
        style: Style,
        folds: OutlineFolds,
        undoTarget: AnyObject,
        open: @escaping (DocumentOutline.Item) -> Void
    ) {
        self.style = style
        self.folds = folds
        self.open = open
        super.init()
        tableView.undoTarget = undoTarget
        tableView.addTableColumn(NSTableColumn())
        tableView.headerView = nil
        tableView.style = style == .sidebar ? .sourceList : .plain
        tableView.floatsGroupRows = false
        if style == .panel {
            tableView.rowSizeStyle = .custom
            tableView.rowHeight = 25
            tableView.intercellSpacing = .zero
            tableView.backgroundColor = .clear
            tableView.selectionHighlightStyle = .none
            tableView.setAccessibilityLabel("Outline")
            scrollView.automaticallyAdjustsContentInsets = false
            scrollView.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 6, right: 0)
        }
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
        topLevel = items.map(\.level).min() ?? 1
        reload()
    }

    /// Another file's sections start expanded. Its headings can arrive before or after this does.
    func belong(to url: URL?) {
        guard url != folds.documentURL else { return }
        folds.documentURL = url
        folds.collapsed = []
        reload()
    }

    private func reload() {
        shown = rows.visible(collapsed: folds.collapsed)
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
        id.flatMap { shown.position(of: $0) }.map { $0 + headerRows }
    }

    private func section(atRow row: Int) -> OutlineRows.Row? {
        shown.indices.contains(row - headerRows) ? shown[row - headerRows] : nil
    }

    private func updating(_ change: () -> Void) {
        isUpdating = true
        change()
        isUpdating = false
    }

    @objc private func toggle(_ button: NSButton) {
        folds.collapsed.formSymmetricDifference([rows.path(of: button.tag)])
        let before = shown
        shown = rows.visible(collapsed: folds.collapsed)
        let gone = before.indices.filter { shown.position(of: before[$0].id) == nil }
        let new = shown.indices.filter { before.position(of: shown[$0].id) == nil }
        updating {
            tableView.beginUpdates()
            tableView.removeRows(at: IndexSet(gone.map { $0 + headerRows }), withAnimation: .effectFade)
            tableView.insertRows(at: IndexSet(new.map { $0 + headerRows }), withAnimation: .effectFade)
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
        shown.count + headerRows
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        row < headerRows
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        row >= headerRows
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        style == .panel && row >= headerRows ? HoverRowView() : nil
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
        let cell = tableView.makeView(withIdentifier: identifier, owner: nil) as? SectionCell
            ?? SectionCell(style: style)
        cell.identifier = identifier
        cell.chevron.target = self
        cell.chevron.action = #selector(toggle)
        cell.show(
            section,
            level: section.item.level - topLevel,
            isCollapsed: section.hasSubsections && folds.collapsed.contains(rows.path(of: section.id)),
            isCurrent: section.id == markedID
        )
        return cell
    }
}

private final class SectionCell: NSTableCellView, HoverAware {
    private static let indentation: CGFloat = 14
    private static let panelIndentation: CGFloat = 12

    let chevron = NSButton()
    private let label = NSTextField(labelWithString: "")
    private let style: OutlineList.Style
    private var indent: NSLayoutConstraint!
    private var isCollapsed = false
    private var isHovered = false

    init(style: OutlineList.Style) {
        self.style = style
        super.init(frame: .zero)
        chevron.isBordered = false
        chevron.imagePosition = .imageOnly
        chevron.contentTintColor = .secondaryLabelColor
        chevron.symbolConfiguration = NSImage.SymbolConfiguration(textStyle: .caption2)
            .applying(.init(pointSize: style == .sidebar ? 10 : 9, weight: .bold))
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        textField = label
        for view in [chevron, label] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
            view.centerYAnchor.constraint(equalTo: centerYAnchor).isActive = true
        }
        chevron.widthAnchor.constraint(equalToConstant: Self.indentation).isActive = true
        // The sidebar's chevrons stand before the titles. The panel's come after, out of the way.
        switch style {
        case .sidebar:
            indent = chevron.leadingAnchor.constraint(equalTo: leadingAnchor)
            NSLayoutConstraint.activate([
                indent,
                label.leadingAnchor.constraint(equalTo: chevron.trailingAnchor, constant: 4),
                label.trailingAnchor.constraint(equalTo: trailingAnchor),
            ])
        case .panel:
            indent = label.leadingAnchor.constraint(equalTo: leadingAnchor)
            NSLayoutConstraint.activate([
                indent,
                label.trailingAnchor.constraint(lessThanOrEqualTo: chevron.leadingAnchor, constant: -2),
                chevron.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            ])
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show(_ section: OutlineRows.Row, level: Int, isCollapsed: Bool, isCurrent: Bool) {
        self.isCollapsed = isCollapsed
        chevron.isHidden = !section.hasSubsections
        chevron.tag = section.id
        chevron.image = NSImage(
            systemSymbolName: isCollapsed ? "chevron.right" : "chevron.down",
            accessibilityDescription: "Subsections of \(section.item.title)"
        )
        label.stringValue = section.item.title
        toolTip = section.item.title
        switch style {
        case .sidebar:
            indent.constant = CGFloat(section.depth) * Self.indentation
            label.font = .systemFont(ofSize: NSFont.systemFontSize, weight: isCurrent ? .semibold : .regular)
        case .panel:
            indent.constant = 12 + CGFloat(level) * Self.panelIndentation
            label.font = .systemFont(ofSize: 12, weight: isCurrent || level == 0 ? .semibold : .regular)
            label.textColor = isCurrent ? .linkColor : level < 2 ? .labelColor : .secondaryLabelColor
            showChevron()
        }
    }

    func show(isHovered: Bool) {
        self.isHovered = isHovered
        showChevron()
    }

    /// Faded rather than hidden, so that it can still be pressed by accessibility.
    private func showChevron() {
        chevron.alphaValue = style == .sidebar || isCollapsed || isHovered ? 1 : 0
    }
}
