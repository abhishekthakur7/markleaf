import MarkdownEditor
import SwiftUI

/// A face for plain text, shown with a few lines of code.
struct PlainTextCard: View {
    let face: FontFace
    let isChosen: Bool
    let colors: PageColors
    let choose: () -> Void

    var body: some View {
        SheetCard(isChosen: isChosen, height: 108, colors: colors, choose: choose) {
            Text(Specimen.code)
                .font(Font(face.font(ofSize: 12)))
                .lineLimit(3, reservesSpace: true)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 9)
            Text(face.displayName).font(.system(size: 12, weight: .semibold))
        }
        .accessibilityLabel(face.displayName)
    }
}

private extension Specimen {
    static let code = "def sample(sensor):\n    values = []\n    for _ in range(8):"
}
