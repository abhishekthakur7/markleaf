import MarkdownEditor
import SwiftUI

/// The document's sections in the left margin of its page. A margin too narrow for their titles gets a
/// row of ticks that opens into the list under the pointer, and one too narrow for those gets nothing.
struct MarginContents: View {
    let sections: MarginSections
    let font: FontFace
    let colors: PageColors
    let margin: CGFloat
    let maxHeight: CGFloat
    let undoTarget: AnyObject
    let open: (DocumentOutline.Item) -> Void

    @State private var isOpen = false
    @Environment(\.colorScheme) private var colorScheme

    private static let widthForTitles: CGFloat = 164
    private static let widthForTicks: CGFloat = 36
    fileprivate static let tickStart: CGFloat = 14

    var body: some View {
        if margin >= Self.widthForTitles {
            list.frame(width: min(margin - 8, 250))
        } else if margin >= Self.widthForTicks {
            // Not a Group, whose modifiers would apply to each branch: opening would count as disappearing.
            ZStack {
                if isOpen {
                    list
                        .frame(width: 230)
                        .background(colors.raised(in: colorScheme), in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(colors.separator) }
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                } else {
                    Button { isOpen = true } label: { ticks }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Show Contents")
                }
            }
            .padding(.leading, 6)
            .onHover { isOpen = $0 }
            // No exit from hovering is sure to follow.
            .onDisappear { isOpen = false }
        }
    }

    private var list: some View {
        MarginList(
            sections: sections,
            entries: sections.entries,
            font: font,
            colors: colors,
            maxHeight: maxHeight,
            undoTarget: undoTarget
        ) { item in
            open(item)
            isOpen = false
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Contents")
    }

    private var ticks: some View {
        let count = sections.entries.count
        let pitch: CGFloat = 27.5
        let height = max(min(CGFloat(count) * pitch, maxHeight), 0)
        let spacing = min(pitch, height / CGFloat(count))
        return Canvas { [colors] context, _ in
            for index in 0..<count {
                let y = (CGFloat(index) + 0.5) * spacing
                context.fill(Path(CGRect(x: Self.tickStart, y: y, width: 12, height: 1)), with: .color(colors.secondary.opacity(0.6)))
            }
        }
        .frame(width: Self.widthForTicks, height: height)
        .overlay(alignment: .topLeading) { CurrentTick(sections: sections, spacing: spacing, color: colors.accent) }
        .contentShape(.rect)
    }
}

private struct CurrentTick: View {
    let sections: MarginSections
    let spacing: CGFloat
    let color: Color

    var body: some View {
        if let current = sections.current {
            color
                .frame(width: 18, height: 2)
                .offset(x: MarginContents.tickStart, y: (CGFloat(current) + 0.5) * spacing)
        }
    }
}
