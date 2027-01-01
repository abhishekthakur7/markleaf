import MarkdownEditor
import SwiftUI

/// The open files by name, where a single document has its own: the front one underlined, with dots if
/// it is the preview, whose name is in italics. Those there is no room for are in a menu.
struct EditorialTabs: View {
    let workspace: Workspace
    let font: FontFace
    let colors: PageColors
    let isForward: Bool
    let room: CGFloat

    /// Where the run of tabs starts while some are in the menu.
    @State private var first = 0

    private static let menuRoom: CGFloat = 90

    var body: some View {
        let tabs = workspace.tabs.map { EditorialTab.Item($0, in: workspace, face: font) }
        let shown = TabFit.shown(
            widths: tabs.map { $0.width + EditorialTab.gap }, room: room, more: Self.menuRoom,
            front: tabs.firstIndex(where: \.isFront) ?? 0, first: first
        )
        let hidden = tabs.indices.filter { !shown.contains($0) }.map { tabs[$0] }
        HStack(spacing: 0) {
            // As much as follows the last name, which keeps the names in the middle.
            Color.clear.frame(width: EditorialTab.gap, height: 1)
            ForEach(tabs[shown]) { tab in
                EditorialTab(
                    tab: tab,
                    workspace: workspace,
                    isAlone: tabs.count == 1,
                    isFollowed: tab.id != tabs[shown].last?.id,
                    colors: colors,
                    isForward: isForward
                )
            }
            if !hidden.isEmpty {
                menu(of: hidden)
            }
        }
        .onChange(of: shown.lowerBound, initial: true) { first = shown.lowerBound }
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
                    if let qualifier = tab.qualifier {
                        Text(qualifier)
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
        .padding(.trailing, EditorialTab.gap)
    }
}
