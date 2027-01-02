import MarkdownEditor
import SwiftUI

/// Nothing but the page: its colour fills the window, the folder's files and the document's contents
/// sit in its margin, and the toolbar stays faint until the pointer comes near.
struct EditorialLayout: View {
    let model: AppModel
    /// Made when the layout appears, as an initial value would be made anew at each update.
    @State private var sections: MarginSections?
    @State private var isPointerNearToolbar = false
    @State private var isPointerAtEdge = false
    @State private var sheetHeight: CGFloat = 0
    @State private var windowWidth: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var workspace: Workspace { model.workspace }
    private var session: DocumentSession { workspace.front }

    /// How far the fade at the top of the document reaches below the toolbar, or the find bar.
    private static let fade: CGFloat = 22
    /// The page the type sheet leaves uncovered, however short the window.
    private static let leastPageAboveSheet: CGFloat = 80
    /// What of the window's width the toolbar's ends take from its middle, with "Done" on its button.
    private static let toolbarEnds: CGFloat = 270

    private var isToolbarForward: Bool { isPointerNearToolbar || model.showsTypeControls }

    var body: some View {
        let style = model.settings.style
        let colors = PageColors(style.palette)

        let sheetCover = model.showsTypeControls ? sheetHeight : 0

        GeometryReader { window in
            DocumentPage(model: model, coveredBottom: sheetCover)
                .overlay(alignment: .topLeading) {
                    MarginContents(
                        model: model,
                        sections: sections,
                        page: CGSize(
                            width: window.size.width,
                            height: window.size.height - sheetCover
                        ),
                        isPointerAtEdge: isPointerAtEdge
                    )
                }
                .overlay(alignment: .bottom) {
                    if model.showsTypeControls {
                        TypeSheet(settings: model.settings, colors: colors, kind: session.kind) { model.showsTypeControls = false }
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { sheetHeight = $0 }
                            .padding(.top, Self.leastPageAboveSheet)
                            .transition(reducesMotion ? .opacity : .offset(y: 28).combined(with: .opacity))
                    }
                }
                .animation(.smooth(duration: 0.3), value: model.showsTypeControls)
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { windowWidth = $0 }
        .background {
            TitlebarProximity(isForward: isToolbarForward) { isPointerNearToolbar = $0 }
                .ignoresSafeArea()
        }
        .background {
            EdgePointer { isPointerAtEdge = $0 }
                .ignoresSafeArea()
        }
        .onChange(of: ObjectIdentifier(session), initial: true) {
            sections = MarginSections(session.documentController.outline)
        }
        .onAppear { model.workspace.topFadeHeight = Self.fade }
        .onDisappear { model.workspace.topFadeHeight = 0 }
        .containerBackground(colors.page, for: .window)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar(removing: .title)
        .toolbar {
            if workspace.folder != nil {
                ToolbarItem(placement: .navigation) {
                    MarginButton(settings: model.settings, colors: colors, isForward: isToolbarForward)
                        .disabled(session.leavesNoMargin)
                }
                .sharedBackgroundVisibility(.hidden)
            }
            ToolbarItem(placement: .principal) {
                // A document that is alone has its name and section here instead.
                if workspace.showsTabs {
                    EditorialTabs(
                        workspace: workspace, font: style.bodyFont, colors: colors, isForward: isToolbarForward,
                        room: windowWidth - Self.toolbarEnds
                    )
                } else {
                    Heading(session: session, sections: sections, style: style, colors: colors, isForward: isToolbarForward)
                        .frame(maxWidth: max(windowWidth - Self.toolbarEnds, 0))
                }
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .primaryAction) {
                EditorialTools(model: model, colors: colors, isForward: isToolbarForward)
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .tint(colors.accent)
    }
}

/// The document's name and the section the reader is under.
private struct Heading: View {
    let session: DocumentSession
    let sections: MarginSections?
    let style: DocumentStyle
    let colors: PageColors
    let isForward: Bool

    var body: some View {
        HStack(spacing: 0) {
            Text(session.title)
                .foregroundStyle(isForward ? colors.text : colors.secondary)
            if let section = sections?.currentEntry?.item.title {
                Text("  ·  ").foregroundStyle(colors.secondary)
                Text(section).italic().foregroundStyle(colors.secondary)
            }
        }
        .font(Font(style.bodyFont.font(ofSize: EditorialTab.textSize)))
        .lineLimit(1)
        .animation(.easeOut(duration: TitlebarProximity.fadeDuration), value: isForward)
    }
}

/// Puts the lists in the margin away, or brings them back. It shows only while the toolbar is forward.
private struct MarginButton: View {
    let settings: AppSettings
    let colors: PageColors
    let isForward: Bool

    var body: some View {
        Button {
            settings.showsSidebar.toggle()
        } label: {
            Image(systemName: "list.bullet.indent")
                .font(.system(size: 13))
                .foregroundStyle(colors.secondary)
                // Only the glyph fades: a button that is not seen at all is not there for VoiceOver.
                .opacity(isForward ? 1 : 0)
                .frame(width: 34, height: 28)
                .contentShape(.capsule)
        }
        .buttonStyle(HighlightingButtonStyle(shape: .capsule))
        .accessibilityLabel(settings.showsSidebar ? "Hide Files and Contents" : "Show Files and Contents")
        .help("Show or Hide Files and Contents (⌃⌘S)")
        .animation(.easeOut(duration: TitlebarProximity.fadeDuration), value: isForward)
    }
}

/// The toolbar's two buttons, on a capsule of their own only while the toolbar is forward.
private struct EditorialTools: View {
    let model: AppModel
    let colors: PageColors
    let isForward: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var session: DocumentSession { model.workspace.front }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                model.showsTypeControls.toggle()
            } label: {
                Image(systemName: "textformat.size")
                    .frame(width: 40, height: 28)
                    .background(colors.text.opacity(model.showsTypeControls ? 0.1 : 0), in: .capsule)
                    .contentShape(.capsule)
            }
            .accessibilityLabel("Typography")
            .help("Typography")
            .opacity(isForward ? 1 : 0.6)
            Button {
                session.toggleEditing()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "pencil")
                    Text(session.isEditing ? "Done" : "Edit")
                }
                .padding(.horizontal, 11)
                .frame(height: 28)
                .foregroundStyle(session.isEditing ? colors.page : colors.text)
                .background(colors.accent.opacity(session.isEditing ? 1 : 0), in: .capsule)
                .contentShape(.capsule)
            }
            .disabled(!session.hasText)
            .help(session.isEditing ? "Done Editing (⌘E)" : "Edit (⌘E)")
            .opacity(isForward || session.isEditing ? 1 : 0.6)
        }
        .font(.system(size: 13))
        .foregroundStyle(colors.text)
        .buttonStyle(HighlightingButtonStyle(shape: .capsule))
        .padding(3)
        .background {
            Capsule()
                .fill(colors.raised(in: colorScheme))
                .stroke(colors.separator, lineWidth: 0.5)
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                .opacity(isForward ? 1 : 0)
        }
        .animation(.easeOut(duration: TitlebarProximity.fadeDuration), value: isForward)
    }
}
