import MarkdownEditor
import SwiftUI

private extension AppSettings.Appearance {
    /// The page this gives, half light and half dark for Auto.
    var pages: [ColorScheme] {
        switch self {
        case .auto: [.light, .dark]
        case .light: [.light]
        case .dark: [.dark]
        }
    }
}

/// A piece of the design's page as it looks in an appearance, with letters set on it.
struct AppearanceSwatch: View {
    let appearance: AppSettings.Appearance
    let palette: DocumentStyle.Palette
    let letters: String

    var body: some View {
        ZStack {
            ForEach(Array(appearance.pages.enumerated()), id: \.offset) { index, scheme in
                ZStack {
                    Rectangle().fill(Color(nsColor: palette.page))
                    Text(letters).foregroundStyle(Color(nsColor: palette.text))
                }
                .environment(\.colorScheme, scheme)
                .mask {
                    HStack(spacing: 0) {
                        ForEach(appearance.pages.indices, id: \.self) { half in
                            Rectangle().opacity(half == index ? 1 : 0)
                        }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }
}
