import MarkdownEditor
import SwiftUI

/// The document window, laid out as the chosen design has it.
struct DocumentWindowView: View {
    let model: AppModel

    private var workspace: Workspace { model.workspace }

    var body: some View {
        Group {
            switch model.settings.design {
            case .native: NativeLayout(model: model)
            case .editorial: EditorialLayout(model: model)
            }
        }
        .navigationTitle(workspace.front.title)
        .frame(minWidth: 480, minHeight: 360)
        .background(WindowCloseGuard { workspace.mayCloseWindow() })
        .background { tabShortcuts }
        .alert("Something went wrong", isPresented: Binding(
            get: { workspace.errorMessage != nil },
            set: { if !$0 { workspace.dismissError() } }
        )) {
            Button("OK") {}
        } message: {
            Text(workspace.errorMessage ?? "")
        }
    }

    /// The second pair of shortcuts for the Window menu's tab items. The buttons are never seen.
    private var tabShortcuts: some View {
        Group {
            Button("Show Next Tab") { workspace.selectNext() }
                .keyboardShortcut("]", modifiers: [.command, .shift])
            Button("Show Previous Tab") { workspace.selectPrevious() }
                .keyboardShortcut("[", modifiers: [.command, .shift])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }
}
