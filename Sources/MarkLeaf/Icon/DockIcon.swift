import AppKit
import SwiftUI

/// Shows the reader's choice of icon in the Dock where the icon of the bundle would not.
///
/// The bundle's icon follows the system by itself, light or dark. The Dock takes another picture
/// only while the app is open, so Acid Green and an appearance fixed in Settings last that long.
@MainActor
enum DockIcon {
    static func show(_ icon: AppSettings.Icon, appearance: AppSettings.Appearance) {
        let isBundleIcon = icon == .matching && appearance == .auto
        NSApp.applicationIconImage = isBundleIcon ? nil : icon.artwork(for: appearance == .dark ? .dark : .light).image
    }
}

extension AppSettings.Icon {
    func artwork(for scheme: ColorScheme) -> AppIconArtwork {
        switch self {
        case .matching: scheme == .dark ? .dark : .light
        case .acidGreen: .acidGreen
        }
    }
}
