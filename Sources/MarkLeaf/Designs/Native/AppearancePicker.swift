import MarkdownEditor
import SwiftUI

struct AppearancePicker: View {
    @Bindable var settings: AppSettings

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            ForEach(AppSettings.Appearance.allCases, id: \.self) { appearance in
                let isChosen = settings.appearance == appearance
                Button {
                    settings.appearance = appearance
                } label: {
                    VStack(spacing: 6) {
                        AppearanceSwatch(appearance: appearance, palette: settings.style.palette, letters: "Aa")
                            .font(Font(settings.style.bodyFont.font(ofSize: 17, weight: .medium)))
                            .frame(height: 42)
                            .clipShape(.rect(cornerRadius: 12))
                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
                            .padding(3)
                            .overlay {
                                if isChosen {
                                    RoundedRectangle(cornerRadius: 15).strokeBorder(Color.accentColor, lineWidth: 2.5)
                                }
                            }
                        Text(appearance.name)
                            .font(.caption)
                            .fontWeight(isChosen ? .semibold : nil)
                            .foregroundStyle(isChosen ? .primary : .secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
        }
    }
}
