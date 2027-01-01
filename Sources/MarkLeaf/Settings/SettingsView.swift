import MarkdownEditor
import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section("Theme") {
                HStack(spacing: 20) {
                    ForEach(DocumentStyle.Design.allCases, id: \.self) { design in
                        DesignOption(design: design, isChosen: settings.design == design) {
                            settings.design = design
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            }
            Section {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(AppSettings.Appearance.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Typography") {
                    Button("Change…") {
                        model.showsTypeControls = true
                        openWindow(id: MarkLeafApp.mainWindowID)
                    }
                }
            }
            Section {
                HStack(spacing: 28) {
                    ForEach(AppSettings.Icon.allCases, id: \.self) { icon in
                        IconOption(icon: icon, isChosen: settings.icon == icon) {
                            settings.icon = icon
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 4)
            } header: {
                Text("App Icon")
            } footer: {
                Text("Acid Green shows in the Dock only while MarkLeaf is open.")
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 460)
    }
}

private struct DesignOption: View {
    let design: DocumentStyle.Design
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 8) {
                DesignPreview(design: design)
                    .frame(width: 180, height: 116)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(.separator) }
                    .padding(4)
                    .overlay {
                        if isChosen {
                            RoundedRectangle(cornerRadius: 14).strokeBorder(Color.accentColor, lineWidth: 3)
                        }
                    }
                Text(design.name).fontWeight(isChosen ? .semibold : nil)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(design.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

private struct IconOption: View {
    let icon: AppSettings.Icon
    let isChosen: Bool
    let choose: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 4) {
                Image(nsImage: icon.artwork(for: colorScheme).image)
                    .resizable()
                    .frame(width: 64, height: 64)
                    .padding(2)
                    .overlay {
                        if isChosen {
                            RoundedRectangle(cornerRadius: 16).strokeBorder(Color.accentColor, lineWidth: 3)
                        }
                    }
                    .accessibilityHidden(true)
                Text(icon.name).fontWeight(isChosen ? .semibold : nil)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(icon.name)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The design's window in small: its layout, its colours and its faces.
private struct DesignPreview: View {
    let design: DocumentStyle.Design

    var body: some View {
        let style = DocumentStyle(design: design)
        let colors = PageColors(style.palette)
        HStack(spacing: 0) {
            if design.hasSidebar {
                lines([26, 34, 22, 30], color: colors.secondary)
                    .frame(width: 50)
                    .frame(maxHeight: .infinity)
                    .background(.quaternary, in: .rect(cornerRadius: 7))
                    .padding(4)
            } else {
                lines([16, 22, 14, 19], color: colors.secondary)
                    .frame(width: 40)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("First Frost")
                    .font(Font((style.headingFont ?? style.bodyFont).font(ofSize: 17, weight: style.headingFont == nil ? .regular : .bold)))
                    .foregroundStyle(colors.text)
                Text(Specimen.sentence)
                    .font(Font(style.bodyFont.font(ofSize: 10)))
                    .lineSpacing(2)
                    .foregroundStyle(colors.text)
                Capsule().fill(colors.accent).frame(width: 28, height: 2)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxHeight: .infinity)
        .background(colors.page)
        .accessibilityHidden(true)
    }

    private func lines(_ widths: [CGFloat], color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(widths, id: \.self) { width in
                Capsule().fill(color.opacity(0.5)).frame(width: width, height: 3)
            }
        }
    }
}
