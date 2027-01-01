import AppKit
import SwiftUI

/// The open files as tabs in the toolbar. It takes no more room than its tabs do, so that the rest of
/// the toolbar still moves the window.
struct TabStrip: View {
    /// With less, the front tab's name cannot be read beside the menu of the others.
    static let leastRoom: CGFloat = 140

    let workspace: Workspace
    /// The most it may take.
    let room: CGFloat

    @State private var first = 0
    @State private var hovered: ObjectIdentifier?

    var body: some View {
        let tabs = workspace.tabs
        let front = tabs.firstIndex { $0 === workspace.front } ?? 0
        let folders = tabs.map(workspace.folderName)
        let fit = TabWidths(
            least: zip(tabs, folders).map(FileTab.leastWidth),
            front: front, first: first, room: room
        )
        HStack(spacing: 0) {
            ForEach(zip(fit.shown, fit.widths).map { (index: $0, width: $1, tab: tabs[$0]) }, id: \.tab.identity) {
                index, width, tab in
                FileTab(
                    tab: tab,
                    folder: folders[index],
                    isHovered: hovered == ObjectIdentifier(tab),
                    workspace: workspace
                )
                .frame(width: width)
                .overlay(alignment: .leading) {
                    // No line beside a tab that has a shape of its own.
                    if index > fit.shown.lowerBound, !isShaped(tab), !isShaped(tabs[index - 1]) {
                        Rectangle().fill(.separator).frame(width: 1, height: 14)
                    }
                }
                .onHover { isOver in
                    if isOver {
                        hovered = ObjectIdentifier(tab)
                    } else if hovered == ObjectIdentifier(tab) {
                        hovered = nil
                    }
                }
            }
            if fit.shown.count < tabs.count {
                overflow(tabs.indices.filter { !fit.shown.contains($0) }.map { tabs[$0] })
            }
        }
        .onChange(of: fit.shown.lowerBound, initial: true) { first = $1 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    private func isShaped(_ tab: DocumentSession) -> Bool {
        tab === workspace.front || hovered == ObjectIdentifier(tab)
    }

    private func overflow(_ hidden: [DocumentSession]) -> some View {
        Menu {
            ForEach(hidden, id: \.self.identity) { tab in
                Button {
                    workspace.select(tab)
                } label: {
                    Text((tab.hasUnsavedChanges ? "● " : "") + tab.tabName)
                    let folder = tab.targetURL?.deletingLastPathComponent().lastPathComponent ?? ""
                    Text(workspace.isPreview(tab) ? "Preview · \(folder)" : folder)
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text("\(hidden.count)").monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold))
            }
            .foregroundStyle(.secondary)
            .frame(width: TabWidths.menu, height: 30)
            .contentShape(.capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(HighlightingButtonStyle(shape: .capsule))
        .fixedSize()
        .accessibilityLabel("\(hidden.count) more tabs")
        .help("\(hidden.count) more tabs")
    }
}

private extension DocumentSession {
    var identity: ObjectIdentifier { ObjectIdentifier(self) }
    var tabName: String { name ?? title }
}

private struct FileTab: View {
    private static let nameSize: CGFloat = 13
    private static let folderSize: CGFloat = 11
    private static let spacing: CGFloat = 5
    /// Clear of the close button, which the front tab always shows.
    private static let sideMargin: CGFloat = 23

    let tab: DocumentSession
    /// Set where another tab has the same name.
    let folder: String?
    let isHovered: Bool
    let workspace: Workspace

    private var name: String { tab.tabName }
    private var isFront: Bool { tab === workspace.front }
    private var isPreview: Bool { workspace.isPreview(tab) }

    private var nameFont: Font { .system(size: Self.nameSize, weight: isFront ? .semibold : .regular) }

    /// What the tab needs to show its name, up to a bound that cuts a long one short.
    static func leastWidth(of tab: DocumentSession, folder: String?) -> CGFloat {
        func width(_ text: String, size: CGFloat, weight: NSFont.Weight) -> CGFloat {
            let font = NSFont.systemFont(ofSize: size, weight: weight)
            return (text as NSString).size(withAttributes: [.font: font]).width.rounded(.up)
        }
        let name = tab.tabName
        let needed = 2 * sideMargin + width(name, size: nameSize, weight: .semibold)
            + (folder.map { spacing + width($0, size: folderSize, weight: .regular) } ?? 0)
        return max(72, min(name.count > 20 ? 150 : TabWidths.most, needed))
    }

    var body: some View {
        Button { workspace.press(tab) } label: {
            HStack(spacing: Self.spacing) {
                Text(name)
                    .font(isPreview ? nameFont.italic() : nameFont)
                    .truncationMode(.middle)
                if let folder {
                    Text(folder)
                        .font(.system(size: Self.folderSize))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .foregroundStyle(isFront || isHovered ? .primary : .secondary)
            .padding(.horizontal, Self.sideMargin)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            ([name, folder, isPreview ? "preview" : nil, tab.hasUnsavedChanges ? "unsaved changes" : nil] as [String?])
                .compactMap(\.self).joined(separator: ", ")
        )
        .accessibilityAddTraits(isFront ? .isSelected : [])
        .accessibilityAction(named: "Keep Open") { workspace.keep(tab) }
        .help(help)
        .background {
            if isFront, isPreview {
                // Only an outline while it is not here to stay.
                Capsule().strokeBorder(.primary.opacity(0.22))
            } else if isFront {
                Capsule().fill(.primary.opacity(0.095))
            } else if isHovered {
                Capsule().fill(.primary.opacity(0.055))
            }
        }
        .overlay(alignment: .leading) { closeButton.padding(.leading, 5) }
    }

    /// Where the dot of unsaved changes is, which gives way to the cross under the pointer.
    private var closeButton: some View {
        let showsDot = tab.hasUnsavedChanges && !isHovered
        return Button {
            workspace.close(tab)
        } label: {
            Image(systemName: showsDot ? "circle.fill" : "xmark")
                .font(.system(size: showsDot ? 7 : 8, weight: .bold))
                .foregroundStyle(showsDot ? .primary : .secondary)
                .frame(width: 16, height: 16)
                .contentShape(.circle)
        }
        .buttonStyle(HighlightingButtonStyle(shape: .circle))
        .opacity(showsDot || isHovered || isFront ? 1 : 0)
        .accessibilityLabel("Close \(name)")
        .help("Close (⌘W)")
    }

    private var help: String {
        let path = ((tab.targetURL?.path ?? name) as NSString).abbreviatingWithTildeInPath
        return Workspace.toolTip(path, isPreview: isPreview)
    }
}
