import MarkdownEditor
import SwiftUI

/// The open files by name, where a single document has its own: the front one underlined, with dots if
/// it is the preview, whose name is in italics. Those there is no room for are in a menu.
struct EditorialTabs: View {
    let workspace: Workspace
    let font: FontFace
    let colors: PageColors
    let isForward: Bool
    /// The most the row may take.
    let room: CGFloat

    /// Where the run of tabs starts while some are in the menu.
    @State private var first = 0

    var body: some View {
        let tabs = workspace.tabs.map { EditorialTab.Item($0, in: workspace, face: font) }
        let menuFont = font.font(ofSize: EditorialTab.textSize)
        let menuText = "\(tabs.count) more" as NSString
        let row = EditorialTabRow(
            labels: tabs.map(\.width), gap: EditorialTab.gap,
            menu: ceil(menuText.size(withAttributes: [.font: menuFont]).width) + 1,
            front: tabs.firstIndex(where: \.isFront) ?? 0, first: first, room: room
        )
        let shown = zip(tabs[row.shown], row.widths).map { tab, width in
            var tab = tab
            tab.width = width
            return tab
        }
        let hidden = tabs.indices.filter { !row.shown.contains($0) }.map { tabs[$0] }
        HStack(spacing: 0) {
            Color.clear.frame(width: row.ends, height: 1)
            ForEach(shown) { tab in
                EditorialTab(
                    tab: tab,
                    workspace: workspace,
                    isAlone: tabs.count == 1,
                    isFollowed: tab.id != shown.last?.id,
                    colors: colors,
                    isForward: isForward
                )
            }
            if !hidden.isEmpty {
                menu(of: hidden).padding(.trailing, row.ends)
            }
        }
        .onChange(of: row.shown.lowerBound, initial: true) { first = row.shown.lowerBound }
        .animation(.easeOut(duration: TitlebarProximity.fadeDuration), value: isForward)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Open Files")
    }

    private func menu(of hidden: [EditorialTab.Item]) -> some View {
        Menu {
            ForEach(hidden) { tab in
                Button {
                    workspace.select(tab.session)
                } label: {
                    Text((tab.isEdited ? "• " : "") + tab.name)
                    if let detail = tab.menuDetail {
                        Text(detail)
                    }
                }
            }
        } label: {
            Text("\(hidden.count) more")
                .font(Font(font.font(ofSize: EditorialTab.textSize)))
                .foregroundStyle(colors.secondary)
                .frame(height: 28)
                .contentShape(.rect)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
    }
}
