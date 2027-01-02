import MarkdownEditor
import SwiftUI

struct ViewCommands: Commands {
    let model: AppModel

    private var settings: AppSettings { model.settings }
    private var workspace: Workspace { model.workspace }
    private var session: DocumentSession { workspace.front }

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Button(session.isEditing ? "Done Editing" : "Edit Document") { session.toggleEditing() }
                .keyboardShortcut("e")
                .disabled(!session.hasText)
            Divider()
            let kind = session.kind
            let step = TypeMeasure.textSize(for: kind).step
            Button("Bigger Text") { settings.changeTextSize(by: step, of: kind) }
                .keyboardShortcut("+")
                .disabled(!settings.canChangeTextSize(by: step, of: kind))
            Button("Smaller Text") { settings.changeTextSize(by: -step, of: kind) }
                .keyboardShortcut("-")
                .disabled(!settings.canChangeTextSize(by: -step, of: kind))
            Button("Default Text Size") { settings.restoreTextSize(of: kind) }
                .keyboardShortcut("0")
            Divider()
            if settings.design.hasSidebar || workspace.folder != nil {
                let name = settings.design.hasSidebar ? "Sidebar" : "Files and Contents"
                Button(settings.showsSidebar ? "Hide \(name)" : "Show \(name)") {
                    withAnimation { settings.showsSidebar.toggle() }
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
                .disabled(!settings.design.hasSidebar && session.leavesNoMargin)
                Divider()
            }
        }
        // ⇧⌘] and ⇧⌘[ do the same, from the window: a menu item has room for one shortcut.
        CommandGroup(before: .windowList) {
            Button("Show Next Tab") { workspace.selectNext() }
                .keyboardShortcut(.tab, modifiers: .control)
                .disabled(workspace.tabs.count < 2)
            Button("Show Previous Tab") { workspace.selectPrevious() }
                .keyboardShortcut(.tab, modifiers: [.control, .shift])
                .disabled(workspace.tabs.count < 2)
            Divider()
        }
    }
}

/// Edit ▸ Find. Use Selection for Find has no shortcut, as ⌘E is for editing the document.
struct FindCommands: Commands {
    let workspace: Workspace

    private var session: DocumentSession { workspace.front }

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
            .disabled(!session.hasText)
        }
    }

    private func item(_ title: String, _ action: NSTextFinder.Action) -> some View {
        Button(title) { session.documentController.performFind(action) }
    }
}
