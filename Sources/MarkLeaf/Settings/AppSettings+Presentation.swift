import AppKit
import SwiftUI

extension AppSettings.Appearance {
    var name: LocalizedStringKey {
        switch self {
        case .auto: "Auto"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// `nil` follows the system.
    var nsAppearance: NSAppearance? {
        switch self {
        case .auto: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

extension AppSettings.Icon {
    var name: String {
        switch self {
        case .matching: "Light or Dark"
        case .acidGreen: "Acid Green"
        }
    }
}
