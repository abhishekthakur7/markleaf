import MarkdownEditor
import SwiftUI

struct ViewCommands: Commands {
    let model: AppModel

    private var settings: AppSettings { model.settings }
    private var session: DocumentSession { model.session }

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button(session.isEditing ? "Done Editing" : "Edit Document") { session.toggleEditing() }
                .keyboardShortcut("e")
                .disabled(session.fileURL == nil)
            Divider()
            Button("Bigger Text") { settings.changeTextSize(by: TypeMeasure.textSize.step) }
                .keyboardShortcut("+")
                .disabled(!settings.canEnlargeText)
            Button("Smaller Text") { settings.changeTextSize(by: -TypeMeasure.textSize.step) }
                .keyboardShortcut("-")
                .disabled(!settings.canShrinkText)
            Button("Default Text Size") { settings.restoreTextSize() }
                .keyboardShortcut("0")
            Divider()
            if settings.design.hasSidebar {
                Button(settings.showsSidebar ? "Hide Sidebar" : "Show Sidebar") {
                    withAnimation { settings.showsSidebar.toggle() }
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
                Divider()
            }
        }
    }
}

/// Edit ▸ Find. Use Selection for Find has no shortcut, as ⌘E is for editing the document.
struct FindCommands: Commands {
    let session: DocumentSession

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Menu("Find") {
                item("Find…", .showFindInterface)
                    .keyboardShortcut("f")
                item("Find and Replace…", .showReplaceInterface)
                    .keyboardShortcut("f", modifiers: [.command, .option])
                    .disabled(!session.isEditing)
                item("Find Next", .nextMatch)
                    .keyboardShortcut("g")
                item("Find Previous", .previousMatch)
                    .keyboardShortcut("g", modifiers: [.command, .shift])
                item("Use Selection for Find", .setSearchString)
            }
            .disabled(session.fileURL == nil)
        }
    }

    private func item(_ title: String, _ action: NSTextFinder.Action) -> some View {
        Button(title) { session.documentController.performFind(action) }
    }
}
