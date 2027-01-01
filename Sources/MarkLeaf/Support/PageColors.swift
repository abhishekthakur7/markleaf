import MarkdownEditor
import SwiftUI

/// The colours of a page, and those made from them for what lies on it.
struct PageColors: Equatable {
    let page: Color
    let text: Color
    let secondary: Color
    let accent: Color
    let separator: Color

    init(_ palette: DocumentStyle.Palette) {
        page = Color(nsColor: palette.page)
        text = Color(nsColor: palette.text)
        secondary = Color(nsColor: palette.secondaryText)
        accent = Color(nsColor: palette.accent)
        separator = Color(nsColor: palette.separator)
    }

    /// The page brought closer to the reader.
    func raised(in scheme: ColorScheme) -> Color {
        page.mix(with: .white, by: scheme == .dark ? 0.06 : 0.6)
    }
}
