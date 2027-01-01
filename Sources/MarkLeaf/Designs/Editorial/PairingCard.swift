import MarkdownEditor
import SwiftUI

struct PairingCard: View {
    let pairing: FontPairing
    let isChosen: Bool
    let colors: PageColors
    let choose: () -> Void

    var body: some View {
        SheetCard(isChosen: isChosen, height: 184, colors: colors, choose: choose) {
            Text("The First\nFrost")
                .font(Font(pairing.headingFont(ofSize: 26)))
                .lineLimit(2, reservesSpace: true)
                .minimumScaleFactor(0.8)
            Text(Specimen.sentence)
                .font(Font(pairing.body.font(ofSize: 13.5)))
                .lineLimit(2, reservesSpace: true)
                .padding(.top, 7)
            Spacer(minLength: 9)
            Text(pairing.name).font(.system(size: 12, weight: .semibold))
            Text(pairing.faceNames)
                .font(.system(size: 11))
                .foregroundStyle(colors.secondary)
                .lineLimit(1)
        }
        .accessibilityLabel("\(pairing.name), \(pairing.faceNames)")
    }
}
