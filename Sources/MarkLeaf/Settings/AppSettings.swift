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

    var showsFilesSection: Bool {
        didSet { save(showsFilesSection, as: Self.filesSectionKey) }
    }

    var showsOutlineSection: Bool {
        didSet { save(showsOutlineSection, as: Self.outlineSectionKey) }
    }

    static let defaultSidebarSplit = 0.55

    /// The share of the sidebar's height that the files section has.
    var sidebarSplit: Double {
        didSet { save(sidebarSplit, as: Self.sidebarSplitKey) }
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
        showsFilesSection = store?.object(forKey: Self.filesSectionKey) as? Bool ?? true
        showsOutlineSection = store?.object(forKey: Self.outlineSectionKey) as? Bool ?? true
        sidebarSplit = store?.object(forKey: Self.sidebarSplitKey) as? Double ?? Self.defaultSidebarSplit
        styles = [:]
        for design in DocumentStyle.Design.allCases {
            guard let data = store?.data(forKey: Self.styleKey(design)),
                  let style = try? JSONDecoder().decode(DocumentStyle.self, from: data),
                  style.design == design
            else { continue }
            styles[design] = style
        }
    }

    /// Whether what `style` says of `kind` is as its design has it.
    func usesDefaultStyle(of kind: DocumentKind) -> Bool {
        style == style.taking(kind, from: DocumentStyle(design: design))
    }

    /// Leaves what `style` says of the other kind alone.
    func restoreDefaultStyle(of kind: DocumentKind) {
        style = style.taking(kind, from: DocumentStyle(design: design))
    }

    /// Markdown and plain text each have a size of their own.
    func canChangeTextSize(by points: Double, of kind: DocumentKind) -> Bool {
        let measure = TypeMeasure.textSize(for: kind)
        let size = style[keyPath: measure.keyPath]
        return points > 0 ? size < measure.range.upperBound : size > measure.range.lowerBound
    }

    func changeTextSize(by points: Double, of kind: DocumentKind) {
        let measure = TypeMeasure.textSize(for: kind)
        let sizes = measure.range
        style[keyPath: measure.keyPath] = min(max(style[keyPath: measure.keyPath] + points, sizes.lowerBound), sizes.upperBound)
    }

    func restoreTextSize(of kind: DocumentKind) {
        let keyPath = TypeMeasure.textSize(for: kind).keyPath
        style[keyPath: keyPath] = DocumentStyle(design: design)[keyPath: keyPath]
    }

    private func save(_ value: Any?, as key: String) {
        store?.set(value, forKey: key)
        onChange?()
    }

    private static let designKey = "design"
    private static let appearanceKey = "appearance"
    private static let iconKey = "icon"
    private static let sidebarKey = "showsSidebar"
    private static let filesSectionKey = "showsFilesSection"
    private static let outlineSectionKey = "showsOutlineSection"
    private static let sidebarSplitKey = "sidebarSplit"

    private static func styleKey(_ design: DocumentStyle.Design) -> String {
        "style.\(design.rawValue)"
    }
}
