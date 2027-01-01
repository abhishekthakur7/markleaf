import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let launch = LaunchArguments(CommandLine.arguments)
    /// Made at first use, which comes after the app has registered its defaults.
    private(set) lazy var model = AppModel(settings: AppSettings(launch: launch))

    func applicationWillFinishLaunching(_ notification: Notification) {
        // The app has tabs of its own, and the system's would be a second row of them.
        NSWindow.allowsAutomaticWindowTabbing = false
        model.applySettings()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        if let file = launch.file {
            Task { await model.workspace.open([file]) }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        Task { await model.workspace.open(urls) }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.workspace.folder?.refresh()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        model.workspace.mayCloseWindow() ? .terminateNow : .terminateCancel
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
