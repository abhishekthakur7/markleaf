import SwiftUI

@main
struct MarkLeafApp: App {
    static let mainWindowID = "main"

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private var model: AppModel { appDelegate.model }

    init() {
        UserDefaults.standard.register(defaults: [
            // AppKit draws large views on the GPU by default, and the first such drawing reserves
            // about 100 MB until a second after the last. It reads this setting once, before the
            // first view is drawn.
            "NSViewCanUseGPUAcceleration": false,
            // AppKit takes an argument that no option claims for a document to open, and then
            // launches without the event at which SwiftUI shows the window. `LaunchArguments`
            // reads the arguments instead.
            "NSTreatUnknownArgumentsAsOpen": "NO",
        ])
    }

    var body: some Scene {
        Window("MarkLeaf", id: Self.mainWindowID) {
            DocumentWindowView(model: model)
        }
        .defaultSize(width: 1000, height: 760)
        .commands {
            ViewCommands(model: model)
            FindCommands(session: model.session)
            FileCommands(session: model.session)
        }
        Settings {
            SettingsView(model: model)
        }
    }
}
