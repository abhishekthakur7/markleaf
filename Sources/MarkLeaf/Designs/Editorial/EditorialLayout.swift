import MarkdownEditor
import SwiftUI

/// Nothing but the page: its colour fills the window, the contents sit in its margin, and the
/// toolbar stays faint until the pointer comes near.
struct EditorialLayout: View {
    let model: AppModel
    /// Made when the layout appears, as an initial value would be made anew at each update.
    @State private var sections: MarginSections?
    @State private var isPointerNearToolbar = false
    @State private var sheetHeight: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private var session: DocumentSession { model.session }

    /// How far the fade at the top of the document reaches below the toolbar, or the find bar.
    private static let fade: CGFloat = 22
    private static let contentsTop: CGFloat = 70
    /// What the contents leave free of the window's height, above and below them together.
    private static let contentsVerticalInset: CGFloat = 110

    private var isToolbarForward: Bool { isPointerNearToolbar || model.showsTypeControls }

    var body: some View {
        let style = model.settings.style
        let colors = PageColors(style.palette)

        GeometryReader { window in
            DocumentPage(model: model)
                .overlay(alignment: .topLeading) {
                    if session.fileURL != nil, let sections, !sections.entries.isEmpty {
                        MarginContents(
                            sections: sections,
                            font: style.bodyFont,
                            colors: colors,
                            margin: session.documentController.leadingMargin(forWidth: window.size.width),
                            maxHeight: window.size.height - Self.contentsVerticalInset - (model.showsTypeControls ? sheetHeight : 0),
                            undoTarget: session.documentController.undoTarget,
                            open: session.documentController.scroll(to:)
                        )
                        .padding(.top, Self.contentsTop)
                    }
                }
                .overlay(alignment: .bottom) {
                    if model.showsTypeControls {
                        TypeSheet(settings: model.settings, colors: colors) { model.showsTypeControls = false }
                            .onGeometryChange(for: CGFloat.self, of: \.size.height) { sheetHeight = $0 }
                            .transition(reducesMotion ? .opacity : .offset(y: 28).combined(with: .opacity))
                    }
                }
                .animation(.smooth(duration: 0.3), value: model.showsTypeControls)
        }
        .background {
            TitlebarProximity(isForward: isToolbarForward) { isPointerNearToolbar = $0 }
                .ignoresSafeArea()
        }
        .onAppear {
            sections = sections ?? MarginSections(session.documentController.outline)
            session.documentController.topFadeHeight = Self.fade
        }
        .onDisappear { session.documentController.topFadeHeight = 0 }
        .containerBackground(colors.page, for: .window)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Heading(session: session, sections: sections, style: style, colors: colors, isForward: isToolbarForward)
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
        .font(Font(style.bodyFont.font(ofSize: 13.5)))
        .lineLimit(1)
        .animation(.easeOut(duration: TitlebarProximity.fadeDuration), value: isForward)
    }
}

/// The toolbar's two buttons, on a capsule of their own only while the toolbar is forward.
private struct EditorialTools: View {
    let model: AppModel
    let colors: PageColors
    let isForward: Bool

    @Environment(\.colorScheme) private var colorScheme

    private var session: DocumentSession { model.session }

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
            .disabled(session.fileURL == nil)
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
