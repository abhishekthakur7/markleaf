import MarkdownEditor

/// The outline as a list of rows, each placed under the section that contains it. An item's `id` is its
/// position among them.
struct OutlineRows {
    struct Row: Identifiable {
        let item: DocumentOutline.Item
        /// How many sections contain this one.
        let depth: Int
        fileprivate(set) var hasSubsections = false
        fileprivate let parent: Int?
        /// How many sections before this one, under the same parent, have its title.
        fileprivate let namesake: Int

        var id: DocumentOutline.Item.ID { item.id }
    }

    /// The only level 1 heading, when the document starts with it. It names the document, so the
    /// sections stand beside it rather than under it.
    private let title: DocumentOutline.Item?
    private let rows: [Row]

    init(_ items: [DocumentOutline.Item]) {
        let first = items.first
        title = first?.level == 1 && !items.dropFirst().contains { $0.level == 1 } ? first : nil

        var rows: [Row] = []
        var open: [Int] = []
        var namesakes: [Int?: [String: Int]] = [:]
        for item in items {
            while let last = open.last, rows[last].item.level >= item.level {
                open.removeLast()
            }
            if let parent = open.last {
                rows[parent].hasSubsections = true
            }
            let namesake = namesakes[open.last, default: [:]][item.title, default: 0]
            namesakes[open.last, default: [:]][item.title] = namesake + 1
            rows.append(Row(item: item, depth: open.count, parent: open.last, namesake: namesake))
            if item != title {
                open.append(rows.count - 1)
            }
        }
        self.rows = rows
    }

    /// The titles leading to a section, each told apart from its namesakes. Unlike its `id`, that stays
    /// when other headings come or go before it.
    func path(of id: DocumentOutline.Item.ID) -> String {
        let row = rows[id]
        let step = "\(row.namesake)\n\(row.item.title)"
        return row.parent.map { path(of: $0) + "\n" + step } ?? step
    }

    /// The rows left when what is under the sections at the `collapsed` paths is hidden.
    func visible(collapsed: Set<String>) -> [Row] {
        guard !collapsed.isEmpty else { return rows }
        /// Whether what each row contains is hidden.
        var hides: [Bool] = []
        return rows.filter { row in
            let isShown = row.parent.map { !hides[$0] } ?? true
            hides.append(!isShown || row.hasSubsections && collapsed.contains(path(of: row.id)))
            return isShown
        }
    }

    /// The sections up to `depth`, without the document's title.
    func sections(downTo depth: Int) -> [Row] {
        rows.filter { $0.depth <= depth && $0.item != title }
    }

    /// The row in `shown` that stands for a section: its own, or that of the nearest section containing it.
    func id(standingFor id: DocumentOutline.Item.ID?, in shown: [Row]) -> DocumentOutline.Item.ID? {
        var index = id.flatMap { rows.indices.contains($0) ? $0 : nil }
        while let current = index {
            if shown.position(of: current) != nil { return current }
            index = rows[current].parent
        }
        return nil
    }
}

extension [OutlineRows.Row] {
    /// Where a section's row is among these, which are in the document's order.
    func position(of id: DocumentOutline.Item.ID) -> Int? {
        var low = 0
        var high = count
        while low < high {
            let middle = (low + high) / 2
            if self[middle].id < id { low = middle + 1 } else { high = middle }
        }
        return low < count && self[low].id == id ? low : nil
    }
}
