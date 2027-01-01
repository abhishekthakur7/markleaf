import MarkdownEditor
import SwiftUI

/// What the page's left margin holds: the folder's files, if a folder is open, above the contents of
/// the file in front, each under a rule and a heading of its own. With no folder there are the contents
/// alone. A margin too narrow for the lists gets small marks that open into them under the pointer, and
/// one too narrow for those, or put away, opens them when the pointer comes to the window's edge.
struct MarginContents: View {
    let model: AppModel
    /// Of the file in front.
    let sections: MarginSections?
    /// The size of the page that nothing else covers.
    let page: CGSize
    let isPointerAtEdge: Bool

    @State private var isOpen = false
    /// Whether the front tab is empty, a moment late when a file arrives.
    @State private var isPageEmpty: Bool?
    @State private var filesHeight: CGFloat = 0
    @State private var contentsHeight: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private enum Placement: Equatable {
        /// There is nothing to list.
        case absent
        /// The lists stand in the margin.
        case standing(width: CGFloat)
        case marks
        /// The lists lie over the page.
        case card
        /// Nothing shows until the pointer comes to the window's edge, if there is a folder.
        case away
    }

    /// The least margin that has the lists standing in it, and the least that has their marks.
    private static let widthForTitles: CGFloat = 164
    private static let widthForTicks: CGFloat = 36
    private static let widestStanding: CGFloat = 250
    /// Between standing lists and the text.
    private static let textGap: CGFloat = 8
    private static let cardWidth: CGFloat = 230
    private static let cardWidthWithFiles: CGFloat = 270
    /// Between the card with files and the window's edge and toolbar.
    private static let cardMargin: CGFloat = 8
    /// How far from the window's leading edge the card with files reaches.
    static let cardReach = cardMargin + cardWidthWithFiles
    /// Contents alone start level with the page's text. Files above them start higher, and so do their
    /// marks, which lie clear of the toolbar.
    private static let textTop: CGFloat = 70
    private static let standingTopWithFiles: CGFloat = 54
    private static let marksTopWithFiles: CGFloat = 60
    /// What the lists leave free of the page's height, above and below them together.
    private static let heightLeftAlone: CGFloat = 110
    private static let heightLeftWithFiles: CGFloat = 84
    private static let heightLeftByCardWithFiles: CGFloat = 48
    fileprivate static let tickStart: CGFloat = 14
    private static let folderMarkHeight: CGFloat = 36

    private var workspace: Workspace { model.workspace }
    private var settings: AppSettings { model.settings }
    private var session: DocumentSession { workspace.front }
    private var folder: FolderTree? { workspace.folder }
    private var colors: PageColors { PageColors(settings.style.palette) }

    private var contents: MarginSections? {
        session.fileURL == nil || sections?.entries.isEmpty != false ? nil : sections
    }

    private var placement: Placement {
        if folder == nil, contents == nil { return .absent }
        // Without a folder there is no control to bring the lists back, so they are never put away.
        let isPutAway = folder != nil && !settings.showsSidebar
        let margin = session.documentController.leadingMargin(forWidth: page.width)
        // A page with nothing on it has room for the files whatever its margin. Without a folder there
        // may be nothing here for the task that sets `isPageEmpty` to be on.
        let isPageEmpty = session.isEmpty || folder != nil && self.isPageEmpty == true
        if !isPutAway, margin >= Self.widthForTitles || isPageEmpty {
            let hasOwnWidth = session.isEmpty || margin < Self.widthForTitles
            return .standing(width: hasOwnWidth ? Self.widestStanding : min(margin - Self.textGap, Self.widestStanding))
        }
        if isOpen || isPointerAtEdge && folder != nil { return .card }
        return !isPutAway && margin >= Self.widthForTicks ? .marks : .away
    }

    var body: some View {
        placed
            .followingAfterDoubleClick(session.isEmpty, into: $isPageEmpty, onlyFrom: true)
    }

    @ViewBuilder
    private var placed: some View {
        let placement = placement
        switch placement {
        case .absent:
            EmptyView()
        case .standing(let width):
            lists(isCard: false, maxHeight: page.height - (folder == nil ? Self.heightLeftAlone : Self.heightLeftWithFiles))
                .frame(width: width)
                .padding(.top, folder == nil ? Self.textTop : Self.standingTopWithFiles)
        case .marks, .card, .away:
            aside(placement)
        }
    }

    private func aside(_ placement: Placement) -> some View {
        let isCard = placement == .card
        let top = folder == nil ? Self.textTop : isCard ? Self.cardMargin : Self.marksTopWithFiles
        // Not a Group, whose modifiers would apply to each branch: opening would count as disappearing.
        return ZStack(alignment: .topLeading) {
            if isCard {
                card
            } else if placement == .marks {
                Button { isOpen = true } label: { marks }
                    .buttonStyle(.plain)
                    .accessibilityLabel(folder == nil ? "Show Contents" : "Show Files and Contents")
            }
        }
        .padding(.leading, isCard && folder != nil ? Self.cardMargin : 6)
        .onHover { isOpen = $0 }
        // No exit from hovering is sure to follow.
        .onDisappear { isOpen = false }
        .padding(.top, top)
    }

    private var card: some View {
        Group {
            if folder == nil {
                lists(isCard: true, maxHeight: page.height - Self.heightLeftAlone)
                    .frame(width: Self.cardWidth)
            } else {
                lists(isCard: true, maxHeight: page.height - Self.heightLeftByCardWithFiles)
                    .padding(.vertical, 10)
                    .padding(.trailing, 10)
                    .frame(width: Self.cardWidthWithFiles)
            }
        }
        .background(colors.raised(in: colorScheme), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(colors.separator) }
        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
    }

    private func lists(isCard: Bool, maxHeight: CGFloat) -> some View {
        MarginSplit(split: settings.sidebarSplit, gap: isCard ? 18 : 34, maxHeight: max(maxHeight, 0)) {
            if let folder {
                MarginHeading(
                    title: "Files", name: folder.name, isOpen: settings.showsFilesSection, hasRule: !isCard,
                    font: settings.style.bodyFont, colors: colors
                ) { settings.showsFilesSection.toggle() }
                .marginPart(.heading(0))
                if settings.showsFilesSection {
                    files(of: folder)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { filesHeight = $0 }
                        .marginPart(.list(0))
                }
            }
            if let contents {
                if folder != nil {
                    MarginHeading(
                        title: "Contents", name: session.name ?? "", isOpen: settings.showsOutlineSection, hasRule: true,
                        font: settings.style.bodyFont, colors: colors
                    ) { settings.showsOutlineSection.toggle() }
                    .marginPart(.heading(1))
                }
                if folder == nil || settings.showsOutlineSection {
                    list(contents)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentsHeight = $0 }
                        .marginPart(.list(1))
                }
            }
            if folder != nil, contents != nil, settings.showsFilesSection, settings.showsOutlineSection {
                MarginDivider(settings: settings, lists: (filesHeight, contentsHeight), color: colors.accent)
                    .marginPart(.divider)
            }
        }
        .animation(
            reducesMotion ? nil : .smooth(duration: 0.3),
            value: [settings.showsFilesSection, settings.showsOutlineSection]
        )
    }

    private func files(of folder: FolderTree) -> some View {
        MarginFileList(
            files: MarginFile.rows(of: folder, in: workspace),
            front: session.targetURL,
            font: settings.style.bodyFont,
            colors: colors,
            undoTarget: session.documentController.undoTarget,
            actions: MarginFileList.Actions(
                preview: { [workspace] url in Task { await workspace.preview(url) } },
                keep: { [workspace] url in Task { await workspace.keep(url) } },
                toggle: folder.toggle
            )
        )
    }

    private func list(_ sections: MarginSections) -> some View {
        MarginList(
            sections: sections,
            entries: sections.entries,
            font: settings.style.bodyFont,
            colors: colors,
            undoTarget: session.documentController.undoTarget
        ) { [controller = session.documentController] item in
            controller.scroll(to: item)
            isOpen = false
        }
        // The list follows the sections it was made with.
        .id(ObjectIdentifier(sections))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Contents")
    }

    private var marks: some View {
        VStack(alignment: .leading, spacing: 0) {
            if folder != nil {
                Image(systemName: "folder")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(colors.secondary)
                    .frame(height: Self.folderMarkHeight, alignment: .top)
                    .padding(.leading, Self.tickStart - 1)
            }
            if let contents {
                ticks(contents)
            }
        }
        .frame(width: Self.widthForTicks, alignment: .leading)
        .contentShape(.rect)
    }

    private func ticks(_ sections: MarginSections) -> some View {
        let count = sections.entries.count
        let pitch: CGFloat = 27.5
        let room = page.height - Self.heightLeftAlone - (folder == nil ? 0 : Self.folderMarkHeight)
        let tall = max(min(CGFloat(count) * pitch, room), 0)
        let spacing = min(pitch, tall / CGFloat(count))
        return Canvas { [colors] context, _ in
            for index in 0..<count {
                let y = (CGFloat(index) + 0.5) * spacing
                context.fill(Path(CGRect(x: Self.tickStart, y: y, width: 12, height: 1)), with: .color(colors.secondary.opacity(0.6)))
            }
        }
        .frame(width: Self.widthForTicks, height: tall)
        .overlay(alignment: .topLeading) { CurrentTick(sections: sections, spacing: spacing, color: colors.accent) }
    }
}

private struct CurrentTick: View {
    let sections: MarginSections
    let spacing: CGFloat
    let color: Color

    var body: some View {
        if let current = sections.current {
            color
                .frame(width: 18, height: 2)
                .offset(x: MarginContents.tickStart, y: (CGFloat(current) + 0.5) * spacing)
        }
    }
}
