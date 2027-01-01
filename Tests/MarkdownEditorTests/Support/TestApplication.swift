import AppKit

/// Starts AppKit for a test with a window. With a mouse connected, AppKit changes the scroll bars from
/// overlay to ones that take room, and so the width of open documents, at some point during a run.
@MainActor
func startApplication() {
    var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    arguments["AppleShowScrollBars"] = "WhenScrolling"
    UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
    _ = NSApplication.shared
}
