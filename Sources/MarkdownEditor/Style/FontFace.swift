import AppKit

/// A typeface the reader can pick: one of the system's own, or an installed family by name.
public enum FontFace: Hashable, Sendable, Codable {
    public enum SystemDesign: String, Sendable, Codable {
        case sans, serif, rounded, mono
    }

    case system(SystemDesign)
    case family(String)

    public var displayName: String {
        switch self {
        case .system(.sans): "SF Pro"
        case .system(.serif): "New York"
        case .system(.rounded): "SF Rounded"
        case .system(.mono): "SF Mono"
        case .family(let name): name
        }
    }

    /// The system font stands in for a family that is not installed.
    public func font(ofSize size: CGFloat, weight: NSFont.Weight = .regular) -> NSFont {
        let fallback = NSFont.systemFont(ofSize: size, weight: weight)
        switch self {
        case .system(let design):
            let systemDesign: NSFontDescriptor.SystemDesign = switch design {
            case .sans: .default
            case .serif: .serif
            case .rounded: .rounded
            case .mono: .monospaced
            }
            guard let descriptor = fallback.fontDescriptor.withDesign(systemDesign) else { return fallback }
            return NSFont(descriptor: descriptor, size: size) ?? fallback
        case .family(let name):
            let descriptor = NSFontDescriptor(fontAttributes: [
                .family: name,
                .traits: [NSFontDescriptor.TraitKey.weight: weight.rawValue],
            ])
            guard let font = NSFont(descriptor: descriptor, size: size), font.familyName == name else { return fallback }
            return font
        }
    }

    var css: String {
        switch self {
        case .system(.sans): "-apple-system"
        case .system(.serif): "ui-serif"
        case .system(.rounded): "ui-rounded"
        case .system(.mono): "ui-monospace"
        case .family(let name): "\"\(name.filter { $0 != "\"" && $0 != "\\" })\", -apple-system"
        }
    }
}
