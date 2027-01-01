import AppKit

/// A colour as it is in light and in dark.
struct Shade: Sendable {
    /// Follows the appearance it is drawn in.
    let color: NSColor
    private let light: Tone
    private let dark: Tone

    private struct Tone: Sendable {
        let rgb: UInt32
        let alpha: Double

        func component(_ shift: UInt32) -> Double { Double((rgb >> shift) & 0xFF) / 255 }

        var color: NSColor {
            NSColor(srgbRed: component(16), green: component(8), blue: component(0), alpha: alpha)
        }

        var css: String {
            "#" + String(format: "%06x%02x", rgb, Int((alpha * 255).rounded()))
        }
    }

    init(_ light: UInt32, _ dark: UInt32, alpha: (light: Double, dark: Double) = (1, 1)) {
        let light = Tone(rgb: light, alpha: alpha.light)
        let dark = Tone(rgb: dark, alpha: alpha.dark)
        self.light = light
        self.dark = dark
        color = NSColor(name: nil) { $0.isDark ? dark.color : light.color }
    }

    func css(dark isDark: Bool) -> String {
        (isDark ? dark : light).css
    }
}
