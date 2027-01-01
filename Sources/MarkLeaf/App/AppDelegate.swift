import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launch = LaunchArguments(CommandLine.arguments)
    /// Made at first use, which comes after the app has registered its defaults.
    private(set) lazy var model = AppModel(settings: AppSettings(launch: launch))

    func applicationWillFinishLaunching(_ notification: Notification) {
        model.applySettings()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        if let file = launch.file {
            Task { await model.session.open(file) }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        Task { await model.session.open(url) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.session.mayDiscardDocument() ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
