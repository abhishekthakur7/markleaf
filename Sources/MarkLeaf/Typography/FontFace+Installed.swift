import AppKit
import MarkdownEditor

extension FontFace {
    var isInstalled: Bool {
        switch self {
        case .system: true
        // The manager's list of all families leaves out some that come with macOS, Iowan Old Style among them.
        case .family(let name): NSFontManager.shared.availableMembers(ofFontFamily: name)?.isEmpty == false
        }
    }
}
