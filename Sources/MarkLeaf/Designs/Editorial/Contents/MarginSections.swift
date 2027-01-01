import MarkdownEditor
import Observation

/// The sections the page's margin lists, and which of them the reader is under. They are worked out
/// again only when the headings change, not at each change of section.
@MainActor
@Observable
final class MarginSections {
    struct Entry: Equatable {
        let item: DocumentOutline.Item
        let isSubsection: Bool
    }

    private(set) var entries: [Entry] = []
    /// The place among the entries of the one that stands for the current section.
    private(set) var current: Int?

    @ObservationIgnored private var rows = OutlineRows([])
    @ObservationIgnored private var sections: [OutlineRows.Row] = []
    @ObservationIgnored private var currentItemID: DocumentOutline.Item.ID?

    init(_ outline: DocumentOutline) {
        follow({ [weak outline] in outline?.items ?? [] }, for: self) { $0.show($1) }
        follow({ [weak outline] in outline?.currentItemID }, for: self) { $0.mark($1) }
    }

    var currentEntry: Entry? {
        current.map { entries[$0] }
    }

    private func show(_ items: [DocumentOutline.Item]) {
        rows = OutlineRows(items)
        sections = rows.sections(downTo: 1)
        current = nil
        entries = sections.map { Entry(item: $0.item, isSubsection: $0.depth > 0) }
        mark(currentItemID)
    }

    private func mark(_ id: DocumentOutline.Item.ID?) {
        currentItemID = id
        let marked = rows.id(standingFor: id, in: sections).flatMap { sections.position(of: $0) }
        if marked != current {
            current = marked
        }
    }
}
