import MarkdownEditor
import SwiftUI

struct TypePopover: View {
    @Bindable var settings: AppSettings
    @State private var role = FontRole.body

    var body: some View {
        VStack(spacing: 14) {
            AppearancePicker(settings: settings)
            sizeStepper
            Picker("Font for", selection: $role) {
                ForEach(FontRole.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .buttonSizing(.flexible)
            .labelsHidden()
            FontList(style: $settings.style, role: role)
                .id(role)
                .frame(height: 174)
                .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
            Grid(horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(TypeMeasure.lineSpacing.name).gridColumnAlignment(.leading)
                    Slider(value: TypeMeasure.lineSpacing.binding(in: $settings.style), in: TypeMeasure.lineSpacing.range)
                        .accessibilityLabel(TypeMeasure.lineSpacing.name)
                    Text(settings.style.lineSpacing, format: TypeMeasure.lineSpacing.format)
                        .valueLabel()
                }
                GridRow {
                    Text(TypeMeasure.lineWidth.name)
                    Slider(value: TypeMeasure.lineWidth.binding(in: $settings.style), in: TypeMeasure.lineWidth.range)
                        .accessibilityLabel("Line width in characters")
                    Text(settings.style.lineWidth, format: TypeMeasure.lineWidth.format)
                        .valueLabel()
                        .help("Characters in a line")
                }
            }
            Button {
                settings.restoreDefaultStyle()
            } label: {
                Text("Restore Defaults").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(settings.usesDefaultStyle)
        }
        .padding(16)
        .frame(width: 324)
    }

    private var sizeStepper: some View {
        HStack(spacing: 0) {
            sizeButton("Smaller text", letterSize: 13, change: -TypeMeasure.textSize.step)
                .disabled(!settings.canShrinkText)
            Text(TypeMeasure.textSize.value(in: settings.style))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 72)
            sizeButton("Larger text", letterSize: 21, change: TypeMeasure.textSize.step)
                .disabled(!settings.canEnlargeText)
        }
        .frame(height: 36)
        .background(.quaternary.opacity(0.5), in: .capsule)
    }

    private func sizeButton(_ name: LocalizedStringKey, letterSize: CGFloat, change: Double) -> some View {
        Button {
            settings.changeTextSize(by: change)
        } label: {
            Text("A")
                .font(.system(size: letterSize, weight: .medium))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(.capsule)
        }
        .buttonStyle(HighlightingButtonStyle(shape: .capsule))
        .accessibilityLabel(name)
        .help(name)
    }
}

private struct FontList: View {
    @Binding var style: DocumentStyle
    let role: FontRole

    var body: some View {
        let defaultFace = DocumentStyle(design: style.design)[role]
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(role.choices(in: style.design).flatMap { $0 }, id: \.self) { face in
                        let isChosen = style[role] == face
                        Button {
                            style[role] = face
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundStyle(.tint)
                                    .opacity(isChosen ? 1 : 0)
                                Text(face.menuTitle)
                                    .font(Font(FontRole.sampleFont(for: face, bodyFont: style.bodyFont)))
                                Spacer()
                                if face == defaultFace {
                                    Text("Default").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 28)
                            .contentShape(.rect)
                        }
                        .buttonStyle(HighlightingButtonStyle(shape: .rect(cornerRadius: 9)))
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                        .id(face)
                    }
                }
                .padding(3)
            }
            .onAppear { scroller.scrollTo(style[role], anchor: .center) }
        }
    }
}

private extension View {
    func valueLabel() -> some View {
        monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(width: 34, alignment: .trailing)
    }
}
