import SwiftUI

/// File ▸ Open, Open Folder, Close and Save.
struct FileCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    private var workspace: Workspace { model.workspace }

    var body: some Commands {
        let _ = (model.openWindow = openWindow)
        CommandGroup(replacing: .newItem) {
            Button("Open…") { presentOpenPanel(choosingFiles: true) }
                .keyboardShortcut("o")
            Button("Open Folder…") { presentOpenPanel(choosingFiles: false) }
                .keyboardShortcut("o", modifiers: [.command, .shift])
        }
        // The group's own items include Close All, which closes without pressing the close button.
        CommandGroup(replacing: .saveItem) {
            Button("Close") { close() }
                .keyboardShortcut("w")
            Button("Save") { workspace.front.save() }
                .keyboardShortcut("s")
                .disabled(!workspace.front.hasUnsavedChanges)
        }
    }

    private func close() {
        let window = NSApp.keyWindow
        if WindowCloseGuard.isGuarding(window), !workspace.closingFrontTabClosesWindow {
            workspace.close(workspace.front)
        } else {
            window?.performClose(nil)
        }
    }

    /// Folders can always be chosen. With `choosingFiles`, so can files of any type, several at once.
    private func presentOpenPanel(choosingFiles: Bool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = choosingFiles
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = choosingFiles
        guard panel.runModal() == .OK else { return }
        Task { await workspace.open(panel.urls) }
    }
}
