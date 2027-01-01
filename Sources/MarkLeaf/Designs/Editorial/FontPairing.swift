import AppKit
import MarkdownEditor

/// A named choice of faces that go well together.
struct FontPairing: Identifiable {
    let name: String
    /// `nil` sets headings in the body face.
    var heading: FontFace?
    let body: FontFace

    var id: String { name }

    func headingFont(ofSize size: CGFloat) -> NSFont {
        let face = heading ?? body
        return face.font(ofSize: size, weight: face.editorialHeadingWeight)
    }

    var faceNames: String {
        [heading, body].compactMap { $0?.displayName }.joined(separator: ", ")
    }

    func isUsed(by style: DocumentStyle) -> Bool {
        style.bodyFont == body && (style.headingFont ?? body) == (heading ?? body)
    }

    func apply(to style: inout DocumentStyle) {
        style.bodyFont = body
        style.headingFont = heading
    }

    static var installed: [FontPairing] {
        all.filter { $0.body.isInstalled && $0.heading?.isInstalled ?? true }
    }

    private static let all = [
        FontPairing(name: "Field Notes", body: .family("Iowan Old Style")),
        FontPairing(name: "Quarterly", body: .system(.serif)),
        FontPairing(name: "Gallery", heading: .family("Optima"), body: .family("Palatino")),
        FontPairing(name: "Almanac", heading: .family("Gill Sans"), body: .family("Baskerville")),
        FontPairing(name: "Bulletin", heading: .family("Avenir Next"), body: .family("Charter")),
        FontPairing(name: "Novel", body: .family("Hoefler Text")),
    ]
}
