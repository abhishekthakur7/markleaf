import SwiftUI

struct LineSpacingIcon: View {
    let gap: CGFloat

    var body: some View {
        VStack(spacing: gap - 1) {
            ForEach(0..<3, id: \.self) { _ in
                Rectangle().frame(width: 12, height: 1)
            }
        }
    }
}

struct LineWidthIcon: View {
    let gap: CGFloat

    var body: some View {
        HStack(spacing: gap - 1) {
            ForEach(0..<2, id: \.self) { _ in
                Rectangle().frame(width: 1, height: 10)
            }
        }
    }
}
