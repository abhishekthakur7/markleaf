import AppKit
import MarkdownEditor
import Observation
import SwiftUI

/// What the app holds: its window's files, the reader's settings, and the controls that change them.
@MainActor
@Observable
final class AppModel {
    let settings: AppSettings
    let workspace = Workspace()
    var showsTypeControls = false
    /// SwiftUI hands this only to views and commands, so the menus, which are there for as long as
    /// the app is, leave it here.
    @ObservationIgnored var openWindow: OpenWindowAction?
    @ObservationIgnored private var appliedDesign: DocumentStyle.Design
    @ObservationIgnored private var appliedIcon: AppSettings.Icon?
    @ObservationIgnored private var appliedAppearance: AppSettings.Appearance?

    init(settings: AppSettings) {
        self.settings = settings
        appliedDesign = settings.design
        settings.onChange = { [weak self] in self?.applySettings() }
        workspace.showWindow = { [weak self] in self?.showMainWindow() }
    }

    /// Puts the main window on screen, whether it was closed or not.
    func showMainWindow() {
        openWindow?(id: MarkLeafApp.mainWindowID)
    }

    func applySettings() {
        workspace.style = settings.style
        // Each design has type controls of its own, and those open in one are not asked for in the next.
        if settings.design != appliedDesign {
            appliedDesign = settings.design
            showsTypeControls = false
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
