import AppKit
import MarkdownEditor
import Observation
import SwiftUI

/// What the app holds around its document: the reader's settings, and the controls that change them.
@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    let session = DocumentSession()
    var showsTypeControls = false
    /// SwiftUI hands this only to views and commands, so the menus, which are there for as long as
    /// the app is, leave it here.
    @ObservationIgnored var openWindow: OpenWindowAction?
    @ObservationIgnored private var appliedIcon: AppSettings.Icon?
    @ObservationIgnored private var appliedAppearance: AppSettings.Appearance?

    init(settings: AppSettings) {
        self.settings = settings
        settings.onChange = { [weak self] in self?.applySettings() }
        session.showWindow = { [weak self] in self?.showMainWindow() }
    }

    /// Puts the main window on screen, whether it was closed or not.
    func showMainWindow() {
        openWindow?(id: MarkLeafApp.mainWindowID)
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
