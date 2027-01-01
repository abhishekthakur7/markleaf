import SwiftUI

/// Takes the rule between the margin's two sections, to share the height between them. A double click
/// gives the share it started with.
struct MarginDivider: View {
    @Bindable var settings: AppSettings
    let lists: (upper: CGFloat, lower: CGFloat)
    let color: Color

    @State private var isHovered = false
    /// The heights when the drag began, which are what it moves from.
    @State private var start: (upper: CGFloat, lower: CGFloat)?

    var body: some View {
        Color.clear
            .overlay {
                if isHovered || start != nil {
                    color.frame(height: 1)
                }
            }
            .padding(.leading, MarginMetrics.leading)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
            .pointerStyle(.rowResize)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = start ?? lists
                        self.start = start
                        move(from: start, by: drag.translation.height)
                    }
                    .onEnded { _ in start = nil }
            )
            .onTapGesture(count: 2) { settings.sidebarSplit = AppSettings.defaultSidebarSplit }
            .accessibilityElement()
            .accessibilityLabel("Divider between Files and Contents")
            .accessibilityValue(settings.sidebarSplit.formatted(.percent.precision(.fractionLength(0))))
            .accessibilityAdjustableAction { direction in
                move(from: lists, by: direction == .increment ? MarginMetrics.rowHeight : -MarginMetrics.rowHeight)
            }
    }

    private func move(from start: (upper: CGFloat, lower: CGFloat), by offset: CGFloat) {
        if let split = MarginSplit.split(leavingUpper: start.upper + offset, of: start.upper + start.lower) {
            settings.sidebarSplit = split
        }
    }
}
