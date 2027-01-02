import AppKit
import SwiftUI

/// The sidebar: the front file's outline, and above it the open folder's files, if there is one.
struct NativeSidebar: View {
    let model: AppModel
    @State private var folds = NSMapTable<DocumentSession, OutlineFolds>.weakToStrongObjects()
    /// `hasOutline`, a moment late.
    @State private var showsOutline: Bool?
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.colorScheme) private var colorScheme

    private var session: DocumentSession { model.workspace.front }
    private var hasOutline: Bool { session.hasText && !session.documentController.outline.items.isEmpty }

    var body: some View {
        if let folder = model.workspace.folder {
            stack(folder)
        } else {
            outline(.sidebar)
        }
    }

    private func outline(_ style: OutlineList.Style) -> some View {
        let folds = folds.object(forKey: session) ?? {
            let new = OutlineFolds()
            self.folds.setObject(new, forKey: session)
            return new
        }()
        return OutlineSidebar(session: session, folds: folds, style: style)
            // The list is made for one document.
            .id(ObjectIdentifier(session))
    }

    private func stack(_ folder: FolderTree) -> some View {
        @Bindable var settings = model.settings
        let hasOutline = showsOutline ?? hasOutline
        return GeometryReader { area in
            let heights = SidebarHeights(
                total: area.size.height,
                filesShare: settings.sidebarSplit,
                showsFiles: settings.showsFilesSection,
                showsOutline: settings.showsOutlineSection,
                hasOutline: hasOutline
            )
            VStack(spacing: 0) {
                SidebarHeading(title: "Files", detail: folder.name, isExpanded: $settings.showsFilesSection)
                    .padding(.leading, 18)
                    .padding(.trailing, 14)
                    .frame(height: SidebarHeights.filesHeading)
                FileList(workspace: model.workspace)
                    .id(ObjectIdentifier(folder))
                    .frame(height: heights.files)
                    .overlay(alignment: .topLeading) {
                        // No rows to be had is not the same as an empty folder.
                        if let problem = folder.problem {
                            Text(problem)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 18)
                                .padding(.top, 4)
                        }
                    }
                    .clipped()
                    .accessibilityHidden(!settings.showsFilesSection)
                Spacer(minLength: 0)
                if hasOutline {
                    SidebarDivider(heights: heights, filesShare: $settings.sidebarSplit)
                    panel(height: heights.outline)
                        .padding([.horizontal, .bottom], SidebarHeights.panelMargin)
                }
            }
            .animation(
                reducesMotion ? nil : .smooth(duration: 0.25),
                value: [settings.showsFilesSection, settings.showsOutlineSection, hasOutline]
            )
        }
        .followingAfterDoubleClick(self.hasOutline, into: $showsOutline)
    }

    /// The front file's headings on a leaf of the page's colour, as they belong to the page.
    private func panel(height: CGFloat) -> some View {
        @Bindable var settings = model.settings
        let colors = PageColors(settings.style.palette)
        let shape = RoundedRectangle(cornerRadius: 12)
        return VStack(spacing: 0) {
            SidebarHeading(title: "Outline", detail: session.name ?? "", isExpanded: $settings.showsOutlineSection)
                .padding(.leading, 12)
                .padding(.trailing, 8)
                .frame(height: SidebarHeights.outlineHeading)
            if settings.showsOutlineSection {
                outline(.panel)
            }
        }
        .frame(height: height, alignment: .top)
        .background(colors.page)
        .clipShape(shape)
        .overlay { shape.stroke(.primary.opacity(0.13), lineWidth: 0.5) }
        .background {
            if colorScheme == .light {
                shape.fill(colors.page).shadow(color: .black.opacity(0.07), radius: 2, y: 1)
            }
        }
    }
}

/// The gap between the files and the outline. While they share the height, it holds a line that shows
/// itself under the pointer, is dragged to share it anew and double-clicked to share it as at first.
private struct SidebarDivider: View {
    let heights: SidebarHeights
    @Binding var filesShare: Double
    @State private var draggedFrom: CGFloat?
    @State private var isHovered = false

    var body: some View {
        if heights.shared > 0 {
            Capsule()
                .fill(.secondary)
                .frame(width: 32, height: 4)
                .opacity(isHovered ? 0.6 : 0)
                .frame(maxWidth: .infinity)
                .frame(height: SidebarHeights.gap)
                .contentShape(.rect)
                .pointerStyle(.rowResize)
                .onHover { isHovered = $0 }
                .help("Drag to share the height. Double-click to reset.")
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag in
                            let from = draggedFrom ?? heights.files
                            draggedFrom = from
                            filesShare = heights.share(leavingFiles: from + drag.translation.height)
                        }
                        .onEnded { _ in draggedFrom = nil }
                )
                .onTapGesture(count: 2) { filesShare = AppSettings.defaultSidebarSplit }
                .accessibilityElement()
                .accessibilityLabel("Height of the files")
                .accessibilityValue(filesShare.formatted(.percent.precision(.fractionLength(0))))
                .accessibilityAdjustableAction { direction in
                    let step = direction == .increment ? FileList.rowHeight : -FileList.rowHeight
                    filesShare = heights.share(leavingFiles: heights.files + step)
                }
        } else {
            Color.clear.frame(height: SidebarHeights.gap)
        }
    }
}
