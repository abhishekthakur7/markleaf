import AppKit

/// What both designs do about the double click that keeps a preview.
extension Workspace {
    /// A press of a tab. The first click of a double click has brought it forward already, and the
    /// second keeps it.
    func press(_ tab: DocumentSession) {
        // Only a mouse event has a count of clicks, and a tab is pressed from the keyboard too.
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.clickCount == 2 {
            keep(tab)
        } else {
            select(tab)
        }
    }

    static func toolTip(_ file: String, isPreview: Bool) -> String {
        isPreview ? "\(file)\nPreview. Double-click to keep it open." : file
    }
}
