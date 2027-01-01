import MarkdownEditor
import SwiftUI

/// The controls of the type, for the kind of file in front. The other kind's are a press away.
struct TypePopover: View {
    @Bindable var settings: AppSettings
    let frontKind: DocumentKind
    @State private var role = FontRole.body
    @State private var otherKind: DocumentKind?

    private var kind: DocumentKind { otherKind ?? frontKind }

    var body: some View {
        VStack(spacing: 14) {
            AppearancePicker(settings: settings)
            Text(kind.title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, -6)
                .accessibilityAddTraits(.isHeader)
            sizeStepper
            if kind == .markdown {
                Picker("Font for", selection: $role) {
                    ForEach(FontRole.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .buttonSizing(.flexible)
                .labelsHidden()
            }
            fonts
            if kind == .markdown {
                measures
            }
            Button {
                settings.restoreDefaultStyle(of: kind)
            } label: {
                Text("Restore Defaults").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(settings.usesDefaultStyle(of: kind))
            switchRow
        }
        .padding(16)
        .frame(width: 324)
        .onChange(of: frontKind) { otherKind = nil }
    }

    private var defaults: DocumentStyle { DocumentStyle(design: settings.design) }

    @ViewBuilder
    private var fonts: some View {
        switch kind {
        case .markdown:
            FontList(
                faces: role.choices(in: settings.design).flatMap { $0 },
                chosen: settings.style[role],
                defaultFace: defaults[role],
                bodyFont: settings.style.bodyFont
            ) { settings.style[role] = $0 }
            .id(role)
        case .plainText:
            FontList(
                faces: FontFace.plainTextChoices.flatMap { $0 },
                chosen: settings.style.plainTextFont,
                defaultFace: defaults.plainTextFont,
                bodyFont: settings.style.bodyFont
            ) { face in
                if let face { settings.style.plainTextFont = face }
            }
        }
    }

    private var measures: some View {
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
    }

    /// The other kind's face and size, which leads to its controls.
    private var switchRow: some View {
        let other: DocumentKind = kind == .markdown ? .plainText : .markdown
        let face = other == .markdown ? settings.style.bodyFont : settings.style.plainTextFont
        let summary = "\(face.displayName), \(TypeMeasure.textSize(for: other).value(in: settings.style))"
        return Button {
            otherKind = other
        } label: {
            HStack(spacing: 6) {
                Text(other.title)
                Spacer()
                Text(summary).foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption.bold())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 2)
            .frame(height: 24)
            .contentShape(.rect)
        }
        .buttonStyle(HighlightingButtonStyle(shape: .rect(cornerRadius: 6)))
        .accessibilityLabel("\(other.title) text, \(summary)")
    }

    private var sizeStepper: some View {
        HStack(spacing: 0) {
            sizeButton("Smaller text", letterSize: 13, change: -TypeMeasure.textSize(for: kind).step)
                .disabled(!settings.canChangeTextSize(by: -1, of: kind))
            Text(TypeMeasure.textSize(for: kind).value(in: settings.style))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 72)
            sizeButton("Larger text", letterSize: 21, change: TypeMeasure.textSize(for: kind).step)
                .disabled(!settings.canChangeTextSize(by: 1, of: kind))
        }
        .frame(height: 36)
        .background(.quaternary.opacity(0.5), in: .capsule)
    }

    private func sizeButton(_ name: LocalizedStringKey, letterSize: CGFloat, change: Double) -> some View {
        Button {
            settings.changeTextSize(by: change, of: kind)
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
    private static let rowHeight: CGFloat = 28
    private static let inset: CGFloat = 3
    private static let mostRowsShown = 6

    /// `nil` stands for the body face, which headings can be set in.
    let faces: [FontFace?]
    let chosen: FontFace?
    let defaultFace: FontFace?
    let bodyFont: FontFace
    let choose: (FontFace?) -> Void

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(faces, id: \.self) { face in
                        let isChosen = chosen == face
                        Button {
                            choose(face)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "checkmark")
                                    .font(.caption.bold())
                                    .foregroundStyle(.tint)
                                    .opacity(isChosen ? 1 : 0)
                                Text(face.menuTitle)
                                    .font(Font(FontRole.sampleFont(for: face, bodyFont: bodyFont)))
                                Spacer()
                                if face == defaultFace {
                                    Text("Default").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.horizontal, 9)
                            .frame(height: Self.rowHeight)
                            .contentShape(.rect)
                        }
                        .buttonStyle(HighlightingButtonStyle(shape: .rect(cornerRadius: 9)))
                        .accessibilityAddTraits(isChosen ? .isSelected : [])
                        .id(face)
                    }
                }
                .padding(Self.inset)
            }
            .onAppear { scroller.scrollTo(chosen, anchor: .center) }
        }
        .frame(height: CGFloat(min(faces.count, Self.mostRowsShown)) * Self.rowHeight + 2 * Self.inset)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 12))
    }
}

private extension View {
    func valueLabel() -> some View {
        monospacedDigit()
            .foregroundStyle(.secondary)
            .frame(width: 34, alignment: .trailing)
    }
}
