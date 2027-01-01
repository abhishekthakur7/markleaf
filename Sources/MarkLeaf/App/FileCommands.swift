import SwiftUI
import UniformTypeIdentifiers

/// File ▸ Open, Close and Save.
struct FileCommands: Commands {
    let session: DocumentSession

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Open…") { presentOpenPanel() }
                .keyboardShortcut("o")
        }
        // The group's own items include Close All, which closes without pressing the close button.
        CommandGroup(replacing: .saveItem) {
            Button("Close") { NSApp.keyWindow?.performClose(nil) }
                .keyboardShortcut("w")
            Button("Save") { session.save() }
                .keyboardShortcut("s")
                .disabled(session.fileURL == nil)
        }
    }

    private func presentOpenPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md"), .plainText].compactMap { $0 }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await session.open(url) }
    }
}
