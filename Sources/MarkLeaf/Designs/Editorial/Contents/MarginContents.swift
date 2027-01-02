import MarkdownEditor
import SwiftUI

extension DocumentSession {
    /// A long document is edited as source beside its preview, which leaves the page's margin no room in
    /// a window of any width. Putting the margin's lists away or bringing them back would then not show.
    var leavesNoMargin: Bool {
        documentController.leadingMargin(forWidth: 100_000) == 0
    }
}

/// What the page's left margin holds: the folder's files, if a folder is open, above the contents of
/// the file in front, each under a rule and a heading of its own. With no folder there are the contents
/// alone. A margin too narrow for the lists gets small marks that open into them under the pointer, and
/// one too narrow for those, or put away, opens them when the pointer comes to the window's edge.
///
/// The lists are one view wherever they are, and stay when there is nothing to see of them, so that
/// they keep their place and the keyboard.
struct MarginContents: View {
    let model: AppModel
    /// Of the file in front.
    let sections: MarginSections?
    /// The size of the page that nothing else covers.
    let page: CGSize
    let isPointerAtEdge: Bool

    @State private var isOpen = false
    /// Whether a section was chosen from the card the window's edge opened, which closes it.
    @State private var isEdgeSpent = false
    /// What the margin goes by instead of the front file, just after a file was asked for from the list.
    @State private var held: Front?
    @State private var holds = 0
    @State private var filesHeight: CGFloat = 0
    @State private var contentsHeight: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    /// What the margin goes by of the file in front.
    private struct Front {
        let isEmpty: Bool
        /// The page's, at the leading edge.
        let margin: CGFloat
        let contents: Contents?
    }

    private struct Contents {
        let sections: MarginSections
        let entries: [MarginSections.Entry]
        /// Of the file.
        let name: String
    }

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
    /// What the message on an empty page takes of the middle of it.
    private static let messageWidth: CGFloat = 230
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

    private var isPutAway: Bool {
        // Without a folder there is no control to bring the lists back, so they are never put away.
        folder != nil && !settings.showsSidebar
    }

    private var front: Front {
        var contents: Contents?
        if session.fileURL != nil, let sections, !sections.entries.isEmpty {
            contents = Contents(sections: sections, entries: sections.entries, name: session.name ?? "")
        }
        return Front(
            isEmpty: session.isEmpty,
            margin: session.documentController.leadingMargin(forWidth: page.width),
            contents: contents
        )
    }

    /// Keeps the margin as it is for a double click's interval, so that the second click finds the row
    /// the first one was on: the file that arrives can give or take the contents, and the room to stand
    /// in. The contents also stay while the file is on its way.
    private func hold(_ front: Front) {
        held = front
        holds += 1
    }

    private func placement(beside front: Front) -> Placement {
        if folder == nil, front.contents == nil { return .absent }
        // A page with nothing on it has room for the files beside its message, whatever its margin.
        let room = front.isEmpty ? (page.width - Self.messageWidth) / 2 : front.margin
        if !isPutAway, room >= Self.widthForTitles {
            return .standing(width: min(front.isEmpty ? room : room - Self.textGap, Self.widestStanding))
        }
        if isOpen || isPointerAtEdge && !isEdgeSpent && folder != nil { return .card }
        return !isPutAway && front.margin >= Self.widthForTicks ? .marks : .away
    }

    var body: some View {
        let front = held ?? self.front
        let placement = placement(beside: front)
        ZStack {
            if placement != .absent {
                column(placement, front)
            }
        }
        .task(id: holds) {
            try? await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            if !Task.isCancelled {
                held = nil
            }
        }
        .onChange(of: placement) {
            // No exit from hovering is sure to follow.
            if placement != .card, placement != .marks {
                isOpen = false
            }
        }
        .onChange(of: isPointerAtEdge) {
            if !isPointerAtEdge {
                isEdgeSpent = false
            }
        }
        .onChange(of: isPutAway) {
            // The list would go on taking the arrows out of sight.
            if isPutAway {
                session.documentController.takeKeyboard()
            }
        }
    }

    private func column(_ placement: Placement, _ front: Front) -> some View {
        let standingWidth: CGFloat? = if case .standing(let width) = placement { width } else { nil }
        let isStanding = standingWidth != nil
        let isShown = isStanding || placement == .card
        let top = if folder == nil {
            Self.textTop
        } else if isStanding {
            Self.standingTopWithFiles
        } else {
            placement == .card ? Self.cardMargin : Self.marksTopWithFiles
        }
        return ZStack(alignment: .topLeading) {
            // Out of the window rather than unseen, as its rows have tooltips and hover of their own.
            leaf(front, standingWidth: standingWidth)
                .frame(width: isShown ? nil : 0, height: isShown ? nil : 0, alignment: .topLeading)
                .offset(x: isShown ? 0 : -2 * Self.cardReach)
                .accessibilityHidden(!isShown)
            if placement == .marks {
                Button { isOpen = true } label: { marks(front.contents) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(folder == nil ? "Show Contents" : "Show Files and Contents")
            }
        }
        .padding(.leading, isStanding ? 0 : placement == .card && folder != nil ? Self.cardMargin : 6)
        .onHover { isOpen = !isStanding && $0 }
        .padding(.top, top)
    }

    /// The lists as they stand in the margin, or else as the card over the page.
    private func leaf(_ front: Front, standingWidth: CGFloat?) -> some View {
        let isCard = standingWidth == nil
        let isPadded = isCard && folder != nil
        let heightLeft = folder == nil ? Self.heightLeftAlone
            : isCard ? Self.heightLeftByCardWithFiles : Self.heightLeftWithFiles
        let shape = RoundedRectangle(cornerRadius: 12)
        return lists(front, isCard: isCard, maxHeight: page.height - heightLeft)
            .padding(.vertical, isPadded ? 10 : 0)
            .padding(.trailing, isPadded ? 10 : 0)
            .frame(width: standingWidth ?? (folder == nil ? Self.cardWidth : Self.cardWidthWithFiles))
            .background {
                if isCard {
                    shape.fill(colors.raised(in: colorScheme)).shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                }
            }
            .overlay {
                if isCard {
                    shape.strokeBorder(colors.separator)
                }
            }
    }

    private func lists(_ front: Front, isCard: Bool, maxHeight: CGFloat) -> some View {
        MarginSplit(split: settings.sidebarSplit, gap: isCard ? 18 : 34, maxHeight: max(maxHeight, 0)) {
            if let folder {
                MarginHeading(
                    title: "Files", name: folder.name, isOpen: settings.showsFilesSection, hasRule: !isCard,
                    font: settings.style.bodyFont, colors: colors
                ) { settings.showsFilesSection.toggle() }
                .marginPart(.heading(0))
                // Folded away, the list keeps its place at no height.
                VStack(alignment: .leading, spacing: 0) {
                    if let problem = folder.problem {
                        note(problem)
                    }
                    files(of: folder, front)
                }
                    .id(ObjectIdentifier(folder))
                    .frame(height: settings.showsFilesSection ? nil : 0)
                    .clipped()
                    .accessibilityHidden(!settings.showsFilesSection)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { filesHeight = $0 }
                    .marginPart(.list(0))
            }
            if let contents = front.contents {
                if folder != nil {
                    MarginHeading(
                        title: "Contents", name: contents.name, isOpen: settings.showsOutlineSection, hasRule: true,
                        font: settings.style.bodyFont, colors: colors
                    ) { settings.showsOutlineSection.toggle() }
                    .marginPart(.heading(1))
                }
                let isOpen = folder == nil || settings.showsOutlineSection
                list(contents, isCard: isCard)
                    .frame(height: isOpen ? nil : 0)
                    .clipped()
                    .accessibilityHidden(!isOpen)
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentsHeight = $0 }
                    .marginPart(.list(1))
            }
            if folder != nil, front.contents != nil, settings.showsFilesSection, settings.showsOutlineSection {
                MarginDivider(settings: settings, lists: (filesHeight, contentsHeight), color: colors.accent)
                    .marginPart(.divider)
            }
        }
        .animation(
            reducesMotion ? nil : .smooth(duration: 0.3),
            value: [settings.showsFilesSection, settings.showsOutlineSection]
        )
    }

    private func files(of folder: FolderTree, _ shown: Front) -> some View {
        MarginFileList(
            files: MarginFile.rows(of: folder, in: workspace),
            front: session.targetURL,
            font: settings.style.bodyFont,
            colors: colors,
            undoTarget: session.documentController.undoTarget,
            actions: MarginFileList.Actions(
                preview: { [workspace] url in
                    hold(shown)
                    Task { await workspace.preview(url) }
                },
                keep: { [workspace] url in Task { await workspace.keep(url) } },
                toggle: folder.toggle
            )
        )
    }

    /// In place of rows that cannot be had.
    private func note(_ text: String) -> some View {
        Text(text)
            .font(Font(settings.style.bodyFont.font(ofSize: MarginMetrics.textSize - 1)))
            .foregroundStyle(colors.secondary)
            .padding(.leading, MarginMetrics.leading + 14)
            .padding(.trailing, MarginMetrics.trailing)
    }

    private func list(_ contents: Contents, isCard: Bool) -> some View {
        MarginList(
            sections: contents.sections,
            entries: contents.entries,
            font: settings.style.bodyFont,
            colors: colors,
            undoTarget: session.documentController.undoTarget,
            open: { [controller = session.documentController] item in
                // A held list can be of another document than the one in front, whose headings go by other ids.
                if contents.entries == sections?.entries {
                    controller.scroll(to: item)
                }
            },
            chose: { [controller = session.documentController] in
                isOpen = false
                isEdgeSpent = isPointerAtEdge
                // The card closes, and the arrows are not to act on a list that is out of sight.
                if isCard {
                    controller.takeKeyboard()
                }
            }
        )
        // The list follows the sections it was made with.
        .id(ObjectIdentifier(contents.sections))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Contents")
    }

    private func marks(_ contents: Contents?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if folder != nil {
                Image(systemName: "folder")
                    .font(.system(size: 13, weight: .light))
                    .foregroundStyle(colors.secondary)
                    .frame(height: Self.folderMarkHeight, alignment: .top)
                    .padding(.leading, Self.tickStart - 1)
            }
            // No taller than the card they open, which has no sections while they are folded.
            if let contents, folder == nil || settings.showsOutlineSection {
                ticks(contents.sections, count: contents.entries.count)
            }
        }
        .frame(width: Self.widthForTicks, alignment: .leading)
        .contentShape(.rect)
    }

    private func ticks(_ sections: MarginSections, count: Int) -> some View {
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
