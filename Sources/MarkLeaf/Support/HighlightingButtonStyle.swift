import SwiftUI

/// No frame at rest, a faint fill under the pointer and a stronger one while pressed.
struct HighlightingButtonStyle<S: Shape>: ButtonStyle {
    let shape: S

    func makeBody(configuration: Configuration) -> some View {
        Highlighted(configuration: configuration, shape: shape)
    }

    private struct Highlighted: View {
        let configuration: Configuration
        let shape: S
        @State private var isHovered = false
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .opacity(isEnabled ? 1 : 0.35)
                .background(.primary.opacity(!isEnabled ? 0 : configuration.isPressed ? 0.12 : isHovered ? 0.06 : 0), in: shape)
                .onHover { isHovered = $0 }
        }
    }
}
