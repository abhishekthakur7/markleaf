import AppKit
import MarkdownEditor

enum FontRole: String, CaseIterable, Identifiable {
    case body = "Body"
    case headings = "Headings"
    case code = "Code"

    var id: Self { self }

    /// The faces offered for this part of a document, in groups, as far as they are installed.
    /// `nil` sets headings in the body face.
    func choices(in design: DocumentStyle.Design) -> [[FontFace?]] {
        let groups: [[FontFace?]] = switch (design, self) {
        case (.native, .body):
            [[.system(.serif), .system(.sans), .family("Charter"), .family("Iowan Old Style"), .family("Palatino"),
              .family("Georgia"), .family("Avenir Next"), .family("Seravek"), .family("Helvetica Neue")]]
        case (.native, .headings):
            [[nil, .system(.sans), .system(.serif), .system(.rounded), .family("Charter"), .family("Iowan Old Style"),
              .family("Avenir Next"), .family("Optima"), .family("Helvetica Neue")]]
        case (.editorial, .body):
            [[.family("Iowan Old Style"), .system(.serif), .family("Charter"), .family("Palatino"), .family("Baskerville"),
              .family("Hoefler Text"), .family("Athelas"), .family("Georgia")],
             [.family("Seravek"), .family("Avenir Next"), .system(.sans)]]
        case (.editorial, .headings):
            [[nil],
             [.family("Iowan Old Style"), .system(.serif), .family("Palatino"), .family("Baskerville"), .family("Hoefler Text")],
             [.family("Optima"), .family("Gill Sans"), .family("Avenir Next"), .family("Futura"), .system(.sans)]]
        case (_, .code):
            [[.system(.mono), .family("Menlo"), .family("Monaco"), .family("Courier New")]]
        }
        return groups.map { $0.filter { $0?.isInstalled ?? true } }.filter { !$0.isEmpty }
    }

    /// For the name of a face in a list of them: each is written in itself.
    static func sampleFont(for face: FontFace?, bodyFont: FontFace) -> NSFont {
        (face ?? bodyFont).font(ofSize: 15)
    }
}

extension FontFace? {
    /// What a choice of face is called in a menu.
    var menuTitle: String { self?.displayName ?? "Same as Body" }
}

extension DocumentStyle {
    /// Only headings can be `nil`, which sets them in the body face.
    subscript(role: FontRole) -> FontFace? {
        get {
            switch role {
            case .body: bodyFont
            case .headings: headingFont
            case .code: codeFont
            }
        }
        set {
            switch role {
            case .body: bodyFont = newValue ?? bodyFont
            case .headings: headingFont = newValue
            case .code: codeFont = newValue ?? codeFont
            }
        }
    }
}
