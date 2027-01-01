import SwiftUI

/// The outline in a sidebar, and the system toolbar over the document.
struct NativeLayout: View {
    @Bindable var model: AppModel

    private var session: DocumentSession { model.session }

    var body: some View {
        NavigationSplitView(columnVisibility: Binding(
            get: { model.settings.showsSidebar ? .all : .detailOnly },
            set: { model.settings.showsSidebar = $0 != .detailOnly }
        )) {
            OutlineSidebar(
                outline: session.documentController.outline,
                undoTarget: session.documentController.undoTarget
            ) {
                session.documentController.scroll(to: $0)
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 248, max: 360)
        } detail: {
            DocumentPage(model: model)
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Picker("Mode", selection: Binding(
                            get: { session.isEditing },
                            set: { editing in Task { await session.setEditing(editing) } }
                        )) {
                            Text("Read").tag(false)
                            Text("Edit").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .disabled(session.fileURL == nil)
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
                            TypePopover(settings: model.settings)
                        }
                    }
                }
        }
    }
}
