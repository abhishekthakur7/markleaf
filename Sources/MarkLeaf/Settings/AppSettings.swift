import Foundation
import MarkdownEditor
import Observation

/// What the reader has chosen: the design, light or dark, and the type within each design.
@MainActor
@Observable
final class AppSettings {
    enum Appearance: String, CaseIterable {
        case auto, light, dark
    }

    /// The icon in the Dock: white or black with the appearance, or one colour throughout.
    enum Icon: String, CaseIterable {
        case matching, acidGreen
    }

    var design: DocumentStyle.Design {
        didSet { save(design.rawValue, as: Self.designKey) }
    }

    var appearance: Appearance {
        didSet { save(appearance.rawValue, as: Self.appearanceKey) }
    }

    var icon: Icon {
        didSet { save(icon.rawValue, as: Self.iconKey) }
    }

    var showsSidebar: Bool {
        didSet { save(showsSidebar, as: Self.sidebarKey) }
    }

    /// The style of the chosen design. Each design keeps its own.
    var style: DocumentStyle {
        get { styles[design] ?? DocumentStyle(design: design) }
        set {
            styles[design] = newValue
            save(try? JSONEncoder().encode(newValue), as: Self.styleKey(design))
        }
    }

    @ObservationIgnored var onChange: (() -> Void)?

    private var styles: [DocumentStyle.Design: DocumentStyle]
    private let store: UserDefaults?

    /// Without a `store`, everything starts at its default and nothing is saved.
    init(store: UserDefaults?) {
        self.store = store
        design = store?.string(forKey: Self.designKey).flatMap(DocumentStyle.Design.init) ?? .native
        appearance = store?.string(forKey: Self.appearanceKey).flatMap(Appearance.init) ?? .auto
        icon = store?.string(forKey: Self.iconKey).flatMap(Icon.init) ?? .matching
        showsSidebar = store?.object(forKey: Self.sidebarKey) as? Bool ?? true
        styles = [:]
        for design in DocumentStyle.Design.allCases {
            guard let data = store?.data(forKey: Self.styleKey(design)),
                  let style = try? JSONDecoder().decode(DocumentStyle.self, from: data),
                  style.design == design
            else { continue }
            styles[design] = style
        }
    }

    var usesDefaultStyle: Bool { style == DocumentStyle(design: design) }

    func restoreDefaultStyle() {
        style = DocumentStyle(design: design)
    }

    var canEnlargeText: Bool { style.textSize < DocumentStyle.textSizes.upperBound }
    var canShrinkText: Bool { style.textSize > DocumentStyle.textSizes.lowerBound }

    func changeTextSize(by points: Double) {
        let sizes = DocumentStyle.textSizes
        style.textSize = min(max(style.textSize + points, sizes.lowerBound), sizes.upperBound)
    }

    func restoreTextSize() {
        style.textSize = DocumentStyle(design: design).textSize
    }

    private func save(_ value: Any?, as key: String) {
        store?.set(value, forKey: key)
        onChange?()
    }

    private static let designKey = "design"
    private static let appearanceKey = "appearance"
    private static let iconKey = "icon"
    private static let sidebarKey = "showsSidebar"

    private static func styleKey(_ design: DocumentStyle.Design) -> String {
        "style.\(design.rawValue)"
    }
}
