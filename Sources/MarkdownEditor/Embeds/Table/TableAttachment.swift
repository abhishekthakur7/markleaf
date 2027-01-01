import AppKit
import MarkdownCore

final class TableAttachment: EmbedAttachment {
    private let content: TableContent
    /// Made when first asked for, as measuring text is too slow to do for every table in a long
    /// document up front.
    private var layout: TableLayout?

    init(content: TableContent) {
        self.content = content
        super.init()
    }

    @MainActor override func lookDidChange(to look: EmbedLook) {
        layout = TableLayout(content: content, style: look.theme.table)
    }

    override func size(fitting width: CGFloat) -> CGSize {
        layout?.measure(fitting: width).size ?? .zero
    }

    @MainActor override func makeView() -> NSView? {
        layout.map(TableView.init)
    }
}
