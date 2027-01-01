import AppKit

enum UnsavedChangesChoice {
    case save, cancel, discard
}

/// The questions only the reader can answer.
@MainActor
protocol ReaderPrompts {
    func unsavedChanges(in fileName: String) -> UnsavedChangesChoice
    func savesAnyway(_ fileName: String, despite hazards: DocumentFile.Hazards) -> Bool
}

/// Asks with standard alerts.
struct AlertPrompts: ReaderPrompts {
    func unsavedChanges(in fileName: String) -> UnsavedChangesChoice {
        let response = ask(
            "Do you want to save the changes made to “\(fileName)”?",
            detail: "Your changes will be lost if you don’t save them.",
            buttons: ["Save", "Cancel", "Don’t Save"]
        )
        return switch response {
        case .alertFirstButtonReturn: .save
        case .alertThirdButtonReturn: .discard
        default: .cancel
        }
    }

    func savesAnyway(_ fileName: String, despite hazards: DocumentFile.Hazards) -> Bool {
        let (state, consequence) = switch hazards {
        case .changedOutside:
            ("has been changed by another application", "Saving will replace those changes.")
        case .readOnly:
            ("is read-only", "Saving will replace it. The file will stay read-only.")
        default:
            (
                "is read-only and has been changed by another application",
                "Saving will replace those changes. The file will stay read-only."
            )
        }
        return ask(
            "The file “\(fileName)” \(state).",
            detail: consequence,
            buttons: ["Cancel", "Save Anyway"]
        ) == .alertSecondButtonReturn
    }

    /// The first button is the default.
    private func ask(_ message: String, detail: String, buttons: [String]) -> NSApplication.ModalResponse {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        for button in buttons {
            alert.addButton(withTitle: button)
        }
        let escape = alert.buttons.first.flatMap(makeDefaultKeepingEscape)
        defer { escape.map(NSEvent.removeMonitor) }
        // Quitting from the Dock and opening from the Finder can come while the app is in the back.
        NSApp.activate()
        return alert.runModal()
    }

    /// AppKit gives a button titled Cancel the Escape key, and a button has room for one key. So
    /// Return goes to the button, and Escape is passed on to it by the returned event monitor.
    private func makeDefaultKeepingEscape(_ button: NSButton) -> Any? {
        guard button.keyEquivalent == "\u{1b}" else { return nil }
        button.keyEquivalent = "\r"
        return NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.charactersIgnoringModifiers == "\u{1b}" else { return event }
            button.performClick(nil)
            return nil
        }
    }
}
