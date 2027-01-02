import MarkdownEditor
import SwiftUI

/// One name in the row of tabs, and what follows it: the dot before the next name, or under the pointer
/// the control that closes it.
struct EditorialTab: View {
    /// An open file as its tab shows it, measured for that.
    struct Item: Identifiable {
        let session: DocumentSession
        let name: String
        let toolTip: String
        /// The folder of a file that has another's name.
        let qualifier: String?
        let isPreview: Bool
        let isFront: Bool
        let isEdited: Bool
        let nameFont: NSFont
        let qualifierFont: NSFont
        /// What of the folder stays however long the name is.
        let leastQualifierWidth: CGFloat
        /// Without the `gap` that follows the tab. The name and the folder are cut short to fit it.
        var width: CGFloat
        var id: ObjectIdentifier { ObjectIdentifier(session) }
        /// Under the name in the menu, which has neither the folder beside it nor italics.
        var menuDetail: String? {
            let parts = [isPreview ? "Preview" : nil, qualifier].compactMap(\.self)
            return parts.isEmpty ? nil : parts.joined(separator: " · ")
        }

        @MainActor
        init(_ session: DocumentSession, in workspace: Workspace, face: FontFace) {
            func measure(_ text: String, in font: NSFont) -> CGFloat {
                ceil((text as NSString).size(withAttributes: [.font: font]).width) + 1
            }
            self.session = session
            name = session.name ?? session.title
            qualifier = workspace.folderName(of: session)
            isPreview = workspace.isPreview(session)
            let path = ((session.targetURL?.path ?? name) as NSString).abbreviatingWithTildeInPath
            toolTip = Workspace.toolTip(path, isPreview: isPreview)
            isFront = workspace.front === session
            isEdited = session.hasUnsavedChanges
            let plain = face.font(ofSize: EditorialTab.textSize)
            nameFont = isPreview ? plain.adding(.italic) : plain
            let qualifierFont = face.font(ofSize: 11).smallCaps
            self.qualifierFont = qualifierFont
            let folderWidth = qualifier.map { measure($0, in: qualifierFont) } ?? 0
            leastQualifierWidth = min(folderWidth, EditorialTab.leastQualifier)
            let qualifierWidth = qualifier == nil ? 0 : folderWidth + EditorialTab.qualifierGap
            let dotWidth = isEdited ? EditorialTab.dotSize + EditorialTab.dotGap : 0
            width = min(measure(name, in: nameFont) + qualifierWidth + dotWidth, EditorialTab.widest)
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
    static let widest: CGFloat = 230
    private static let dotSize: CGFloat = 6
    private static let dotGap: CGFloat = 6
    private static let qualifierGap: CGFloat = 6
    private static let leastQualifier: CGFloat = 48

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
                    .frame(width: tab.width, height: 28)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(tab.toolTip)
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
                .layoutPriority(1)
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
                    .font(Font(tab.qualifierFont))
                    .foregroundStyle(colors.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(minWidth: tab.leastQualifierWidth)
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

private extension NSFont {
    /// With small capitals for lower case. Set as a feature of the font, so that measuring counts it.
    var smallCaps: NSFont {
        let feature: [NSFontDescriptor.FeatureKey: Int] = [
            .typeIdentifier: kLowerCaseType, .selectorIdentifier: kLowerCaseSmallCapsSelector,
        ]
        return NSFont(descriptor: fontDescriptor.addingAttributes([.featureSettings: [feature]]), size: pointSize) ?? self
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
