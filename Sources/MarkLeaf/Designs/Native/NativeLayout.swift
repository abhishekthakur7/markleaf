import SwiftUI

/// The files and the outline in a sidebar, and the system toolbar over the document, with the tabs in it.
struct NativeLayout: View {
    @Bindable var model: AppModel
    @State private var width: CGFloat = 0

    /// What Read, Edit and the text button take of the toolbar over the document.
    private static let otherItemsWidth: CGFloat = 220
    /// What the window's buttons and the sidebar's take of it too while the sidebar is away.
    private static let windowButtonsWidth: CGFloat = 120

    private var session: DocumentSession { model.workspace.front }

    /// One file and no folder needs no tabs, and the window's title says which it is. It says so too in
    /// a window too narrow for a tab beside Read and Edit.
    private var showsTabs: Bool {
        model.workspace.showsTabs && tabRoom >= TabStrip.leastRoom
    }

    private var tabRoom: CGFloat {
        width - Self.otherItemsWidth - (model.settings.showsSidebar ? 0 : Self.windowButtonsWidth)
    }

    var body: some View {
        NavigationSplitView(columnVisibility: Binding(
            get: { model.settings.showsSidebar ? .all : .detailOnly },
            set: { model.settings.showsSidebar = $0 != .detailOnly }
        )) {
            NativeSidebar(model: model)
                .navigationSplitViewColumnWidth(min: 180, ideal: 248, max: 360)
        } detail: {
            DocumentPage(model: model)
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
                .toolbar(removing: showsTabs ? .title : nil)
                .toolbar {
                    if showsTabs {
                        ToolbarItem(placement: .navigation) {
                            TabStrip(workspace: model.workspace, room: tabRoom)
                        }
                        ToolbarSpacer(.flexible)
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Picker("Mode", selection: Binding(
                            get: { session.isEditing },
                            set: { editing in Task { await session.setEditing(editing) } }
                        )) {
                            Text("Read").tag(false)
                            Text("Edit").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .disabled(!session.hasText)
                        .help("Switch between Read and Edit (⌘E)")
                    }
                    ToolbarSpacer(.fixed, placement: .primaryAction)
                    ToolbarItem(placement: .primaryAction) {
                        Button {
                            model.showsTypeControls.toggle()
                        } label: {
                            Label("Text and Appearance", systemImage: "textformat.size")
                        }
                        .help("Text and Appearance")
                        .popover(isPresented: $model.showsTypeControls, arrowEdge: .bottom) {
                            TypePopover(settings: model.settings, frontKind: session.kind)
                        }
                    }
                }
        }
    }
}
