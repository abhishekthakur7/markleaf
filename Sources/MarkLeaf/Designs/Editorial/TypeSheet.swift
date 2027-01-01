import MarkdownEditor
import SwiftUI

/// The type controls of the Editorial design: a specimen sheet over the bottom of the page.
struct TypeSheet: View {
    @Bindable var settings: AppSettings
    let colors: PageColors
    let close: () -> Void

    @State private var width: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme

    /// Below this the cards scroll sideways and the fields take two lines.
    private static let widthForOneLine: CGFloat = 860
    private static let spacing: CGFloat = 12

    private var isWide: Bool { width >= Self.widthForOneLine }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            // Where there is not the height for all of it, what is under the header scrolls. The
            // scroll view reaches the sheet's edges, which keeps its scroller clear of the controls.
            ViewThatFits(in: .vertical) {
                controls
                ScrollView {
                    controls
                        .padding(.horizontal, 20)
                        .padding(.bottom, 18)
                }
                // Short of the sheet's rounded corner.
                .contentMargins(.bottom, 10, for: .scrollIndicators)
                .padding(.horizontal, -20)
                .padding(.bottom, -18)
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 18)
        .background {
            RoundedRectangle(cornerRadius: 18)
                .fill(colors.raised(in: colorScheme))
                .stroke(colors.separator, lineWidth: 0.5)
                .shadow(color: .black.opacity(0.22), radius: 22, y: 12)
        }
        .foregroundStyle(colors.text)
        .frame(maxWidth: 1240)
        .padding(14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Typography")
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text("Typography").font(.headline)
            Spacer()
            ForEach(AppSettings.Appearance.allCases, id: \.self) { appearance in
                let isChosen = settings.appearance == appearance
                Button {
                    settings.appearance = appearance
                } label: {
                    HStack(spacing: 7) {
                        AppearanceSwatch(appearance: appearance, palette: settings.style.palette, letters: "a")
                            .font(Font(settings.style.bodyFont.font(ofSize: 12)))
                            .frame(width: 19, height: 19)
                            .clipShape(.circle)
                            .overlay { Circle().strokeBorder(colors.secondary.opacity(0.6), lineWidth: 0.5) }
                        Text(appearance.name)
                            .foregroundStyle(isChosen ? colors.text : colors.secondary)
                    }
                    .padding(.leading, 5)
                    .padding(.trailing, 11)
                    .frame(height: 28)
                    .background(colors.text.opacity(isChosen ? 0.1 : 0), in: .capsule)
                    .contentShape(.capsule)
                }
                .buttonStyle(HighlightingButtonStyle(shape: .capsule))
                .accessibilityAddTraits(isChosen ? .isSelected : [])
            }
            Button {
                settings.restoreDefaultStyle()
            } label: {
                Text("Use Defaults").padding(.horizontal, 11).frame(height: 28).contentShape(.capsule)
            }
            .buttonStyle(HighlightingButtonStyle(shape: .capsule))
            .disabled(settings.usesDefaultStyle)
            .padding(.leading, 12)
            Button(action: close) {
                Image(systemName: "xmark").frame(width: 28, height: 28).contentShape(.circle)
            }
            .buttonStyle(HighlightingButtonStyle(shape: .circle))
            .keyboardShortcut(.cancelAction)
            .accessibilityLabel("Close")
            .help("Close")
        }
        .lineLimit(1)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 14) {
            if isWide {
                HStack(spacing: Self.spacing) { cards }
            } else {
                ScrollView(.horizontal) {
                    HStack(spacing: Self.spacing) {
                        cards.frame(width: 156)
                    }
                    .padding(2)
                }
                .scrollIndicators(.never)
            }
            fields
        }
    }

    private var cards: some View {
        ForEach(FontPairing.installed) { pairing in
            PairingCard(pairing: pairing, isChosen: pairing.isUsed(by: settings.style), colors: colors) {
                pairing.apply(to: &settings.style)
            }
        }
    }

    private var fields: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing), count: isWide ? 6 : 3),
            spacing: Self.spacing
        ) {
            ForEach(FontRole.allCases) { role in
                field(role.rawValue) {
                    FontMenu(style: settings.style, role: role) { settings.style[role] = $0 }
                }
            }
            measureField(.textSize) {
                Text("A").font(Font(settings.style.bodyFont.font(ofSize: 12)))
            } most: {
                Text("A").font(Font(settings.style.bodyFont.font(ofSize: 19)))
            }
            measureField(.lineSpacing) {
                LineSpacingIcon(gap: 2.5)
            } most: {
                LineSpacingIcon(gap: 5.5)
            }
            measureField(.lineWidth) {
                LineWidthIcon(gap: 6)
            } most: {
                LineWidthIcon(gap: 13)
            }
        }
    }

    private func field(_ name: String, value: String? = nil, @ViewBuilder control: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name).foregroundStyle(colors.secondary)
                Spacer(minLength: 4)
                if let value {
                    Text(value).monospacedDigit()
                }
            }
            .font(.system(size: 11.5))
            .lineLimit(1)
            .accessibilityHidden(true)
            control()
                .frame(height: 32)
                .accessibilityLabel(name)
        }
    }

    private func measureField(
        _ measure: TypeMeasure,
        @ViewBuilder least: () -> some View,
        @ViewBuilder most: () -> some View
    ) -> some View {
        let value = measure.value(in: settings.style)
        return field(measure.name, value: value) {
            HStack(spacing: 8) {
                least().accessibilityHidden(true)
                Slider(value: measure.binding(in: $settings.style), in: measure.range)
                    .tint(colors.accent)
                    .accessibilityValue(value)
                most().accessibilityHidden(true)
            }
            .foregroundStyle(colors.secondary)
        }
    }
}
