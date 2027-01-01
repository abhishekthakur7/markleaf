import MarkdownEditor
import SwiftUI

/// One name in the row of tabs, and what follows it: the dot before the next name, or under the pointer
/// the control that closes it.
struct EditorialTab: View {
    /// An open file as its tab shows it, measured for that.
    struct Item: Identifiable {
        let session: DocumentSession
        let name: String
        /// The folder of a file that has another's name.
        let qualifier: String?
        let isPreview: Bool
        let isFront: Bool
        let isEdited: Bool
        let nameFont: NSFont
        let qualifierFont: NSFont
        let nameWidth: CGFloat
        /// Without the `gap` that follows the tab.
        let width: CGFloat
        var id: ObjectIdentifier { ObjectIdentifier(session) }

        @MainActor
        init(_ session: DocumentSession, in workspace: Workspace, face: FontFace) {
            func measure(_ text: String, in font: NSFont) -> CGFloat {
                ceil((text as NSString).size(withAttributes: [.font: font]).width) + 1
            }
            self.session = session
            name = session.name ?? ""
            qualifier = workspace.folderName(of: session)
            isPreview = workspace.isPreview(session)
            isFront = workspace.front === session
            isEdited = session.hasUnsavedChanges
            let plain = face.font(ofSize: EditorialTab.textSize)
            nameFont = isPreview ? plain.adding(.italic) : plain
            let qualifierFont = face.font(ofSize: 11)
            self.qualifierFont = qualifierFont
            nameWidth = min(measure(name, in: nameFont), EditorialTab.widestName)
            let qualifierWidth = qualifier.map { measure($0, in: qualifierFont) + EditorialTab.qualifierGap } ?? 0
            width = nameWidth + qualifierWidth + (isEdited ? EditorialTab.dotSize + EditorialTab.dotGap : 0)
        }
    }

    let tab: Item
    let workspace: Workspace
    /// The only tab, which is not set apart from others.
    let isAlone: Bool
    let isFollowed: Bool
    let colors: PageColors
    let isForward: Bool

    @State private var isHovered = false

    static let gap: CGFloat = 29
    static let textSize: CGFloat = 13.5
    private static let widestName: CGFloat = 230
    private static let dotSize: CGFloat = 6
    private static let dotGap: CGFloat = 6
    private static let qualifierGap: CGFloat = 6

    private var isMarked: Bool { tab.isFront && !isAlone }

    private var ink: Color {
        isMarked || isHovered || isAlone && isForward ? colors.text : colors.secondary
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                workspace.press(tab.session)
            } label: {
                label
                    .frame(height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(Workspace.toolTip(tab.name, isPreview: tab.isPreview))
            .accessibilityLabel([tab.name, tab.qualifier].compactMap(\.self).joined(separator: ", "))
            .accessibilityValue(
                [tab.isPreview ? "preview" : nil, tab.isEdited ? "edited" : nil].compactMap(\.self).joined(separator: ", ")
            )
            .accessibilityAddTraits(tab.isFront ? .isSelected : [])
            .accessibilityActions {
                Button("Keep Open") { workspace.keep(tab.session) }
                Button("Close Tab") { workspace.close(tab.session) }
            }
            trailing
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .opacity(isForward || isMarked ? 1 : 0.8)
    }

    private var label: some View {
        HStack(spacing: 0) {
            if tab.isEdited {
                Circle()
                    .fill(colors.accent)
                    .frame(width: Self.dotSize, height: Self.dotSize)
                    .padding(.trailing, Self.dotGap)
                    .accessibilityHidden(true)
            }
            Text(tab.name)
                .font(Font(tab.nameFont))
                .foregroundStyle(ink)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: tab.nameWidth)
                .overlay(alignment: .bottom) {
                    if isMarked {
                        Underline()
                            .stroke(colors.accent, style: StrokeStyle(lineWidth: 1, dash: tab.isPreview ? [2, 3] : []))
                            .frame(height: 1)
                            .offset(y: 2)
                    }
                }
            if let qualifier = tab.qualifier {
                Text(qualifier)
                    .font(Font(tab.qualifierFont).smallCaps())
                    .foregroundStyle(colors.secondary)
                    .lineLimit(1)
                    .padding(.leading, Self.qualifierGap)
            }
        }
    }

    private var trailing: some View {
        ZStack {
            if isHovered {
                Button {
                    workspace.close(tab.session)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .semibold))
                        .frame(width: 16, height: 16)
                        .contentShape(.circle)
                }
                .buttonStyle(HighlightingButtonStyle(shape: .circle))
                .foregroundStyle(colors.secondary)
                .accessibilityLabel("Close \(tab.name)")
                .help("Close")
            } else if isFollowed {
                Text("·")
                    .font(Font(tab.nameFont))
                    .foregroundStyle(colors.secondary.opacity(0.7))
                    .accessibilityHidden(true)
            }
        }
        .frame(width: Self.gap, height: 28)
    }
}

private struct Underline: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        }
    }
}
