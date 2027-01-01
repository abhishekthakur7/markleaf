import SwiftUI

/// One of the type sheet's choices, as a piece of the page.
struct SheetCard<Content: View>: View {
    let isChosen: Bool
    let height: CGFloat
    let colors: PageColors
    let choose: () -> Void
    @ViewBuilder let content: Content

    @State private var isHovered = false

    var body: some View {
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 0) { content }
                .multilineTextAlignment(.leading)
                .padding(.horizontal, 14)
                .padding(.top, 13)
                .padding(.bottom, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: height)
                .background(colors.page, in: .rect(cornerRadius: 11))
                .overlay {
                    RoundedRectangle(cornerRadius: 11)
                        .strokeBorder(
                            isChosen ? colors.accent : isHovered ? colors.secondary : colors.separator,
                            lineWidth: isChosen ? 2 : 1
                        )
                }
                .contentShape(.rect(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
