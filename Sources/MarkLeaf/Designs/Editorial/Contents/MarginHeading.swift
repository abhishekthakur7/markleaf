import MarkdownEditor
import SwiftUI

/// What the margin's headings and both its lists are set by.
enum MarginMetrics {
    static let leading: CGFloat = 20
    static let trailing: CGFloat = 4
    static let textSize: CGFloat = 13.5
    /// Of a file's row. A section's is as tall as its title.
    static let rowHeight: CGFloat = 26
}

/// The rule and the heading over a section of the margin. A press folds or unfolds the section.
struct MarginHeading: View {
    let title: String
    /// Of the folder or file the section is about.
    let name: String
    let isOpen: Bool
    let hasRule: Bool
    let font: FontFace
    let colors: PageColors
    let toggle: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    var body: some View {
        VStack(spacing: 0) {
            if hasRule {
                colors.text.opacity(0.6).frame(height: 1)
            }
            Button(action: toggle) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(title)
                        .font(Font(font.font(ofSize: 18)))
                        .foregroundStyle(colors.text)
                        .fixedSize()
                    Text(name)
                        .font(Font(font.font(ofSize: 13)))
                        .foregroundStyle(colors.secondary)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(colors.secondary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .opacity(isHovered || !isOpen ? 1 : 0)
                        .animation(reducesMotion ? nil : .smooth(duration: 0.22), value: isOpen)
                }
                .lineLimit(1)
                .frame(height: 38)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .onHover { isHovered = $0 }
            .accessibilityLabel("\(title), \(name)")
            .accessibilityValue(isOpen ? "expanded" : "collapsed")
            .accessibilityAddTraits(.isHeader)
        }
        .padding(.leading, MarginMetrics.leading)
    }
}
