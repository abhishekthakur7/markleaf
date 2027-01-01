import AppKit
import MarkdownEditor
import Observation

/// What the app holds around its document: the reader's settings, and the controls that change them.
@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    let session = DocumentSession()
    var showsTypeControls = false
    @ObservationIgnored private var appliedIcon: AppSettings.Icon?
    @ObservationIgnored private var appliedAppearance: AppSettings.Appearance?

    init(settings: AppSettings) {
        self.settings = settings
        settings.onChange = { [weak self] in self?.applySettings() }
    }

    func applySettings() {
        if session.documentController.style != settings.style {
            session.documentController.style = settings.style
        }
        // Every change of a setting comes here, each step of a slider too, and a new picture for the
        // Dock is not free.
        if settings.icon != appliedIcon || settings.appearance != appliedAppearance {
            appliedIcon = settings.icon
            appliedAppearance = settings.appearance
            NSApp.appearance = settings.appearance.nsAppearance
            DockIcon.show(settings.icon, appearance: settings.appearance)
        }
    }
}
