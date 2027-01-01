import MarkdownEditor
import SwiftUI

struct PairingCard: View {
    let pairing: FontPairing
    let isChosen: Bool
    let colors: PageColors
    let choose: () -> Void

    @State private var isHovered = false

    var body: some View {
        let heading = pairing.heading ?? pairing.body
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 0) {
                Text("The First\nFrost")
                    .font(Font(heading.font(ofSize: 26, weight: pairing.headingWeight)))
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
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 184)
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
        .accessibilityLabel("\(pairing.name), \(pairing.faceNames)")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
