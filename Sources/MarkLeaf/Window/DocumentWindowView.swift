import MarkdownEditor
import SwiftUI

/// The document window, laid out as the chosen design has it.
struct DocumentWindowView: View {
    let model: AppModel

    private var session: DocumentSession { model.session }

    var body: some View {
        Group {
            switch model.settings.design {
            case .native: NativeLayout(model: model)
            case .editorial: EditorialLayout(model: model)
            }
        }
        .navigationTitle(session.title)
        .frame(minWidth: 480, minHeight: 360)
        .background(WindowCloseGuard { session.mayCloseWindow() })
        .alert("Something went wrong", isPresented: Binding(
            get: { session.errorMessage != nil },
            set: { if !$0 { session.errorMessage = nil } }
        )) {
            Button("OK") {}
        } message: {
            Text(session.errorMessage ?? "")
        }
    }
}
