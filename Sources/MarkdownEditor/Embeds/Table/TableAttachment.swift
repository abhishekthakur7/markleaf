import AppKit
import MarkdownCore

final class TableAttachment: EmbedAttachment {
    private let content: TableContent
    /// Made when first asked for, as measuring text is too slow to do for every table in a long
    /// document up front.
    private var layout: TableLayout?
    private var theme: Theme?
    /// Where it was scrolled to sideways, for the next view made of it.
    private var place = SidewaysScrollView.Place()

    init(content: TableContent) {
        self.content = content
        super.init()
    }

    @MainActor override func lookDidChange(to look: EmbedLook) {
        // The colours of a theme follow light and dark by themselves, so only another theme calls for
        // another layout.
        guard look.theme !== theme else { return }
        theme = look.theme
        layout = TableLayout(content: content, style: look.theme.table)
    }

    override func takeOver(from former: EmbedAttachment) {
        place = (former as? TableAttachment)?.place ?? place
    }

    override func size(fitting width: CGFloat) -> CGSize {
        guard let size = layout?.measure(fitting: width).size else { return .zero }
        // A table wider than the page is scrolled sideways in that much of it.
        return CGSize(width: min(size.width, width), height: size.height)
    }

    @MainActor override func makeView() -> NSView? {
        layout.map { TableView(layout: $0, place: place) }
    }
}
