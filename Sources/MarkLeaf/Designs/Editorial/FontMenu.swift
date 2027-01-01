import AppKit
import MarkdownEditor
import SwiftUI

/// A pop-up menu of faces, each written in itself, which SwiftUI's own menus do not show.
struct FontMenu: NSViewRepresentable {
    let style: DocumentStyle
    let role: FontRole
    let choose: (FontFace?) -> Void

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton()
        button.controlSize = .large
        button.target = context.coordinator
        button.action = #selector(Coordinator.pick)
        button.setAccessibilityLabel(role.rawValue)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.choose = choose
        context.coordinator.show(role.choices(in: style.design), of: style, chosen: style[role], in: button)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator: NSObject {
        var choose: ((FontFace?) -> Void)?
        private var faces: [FontFace?] = []
        private var bodyFont: FontFace?

        func show(_ groups: [[FontFace?]], of style: DocumentStyle, chosen: FontFace?, in button: NSPopUpButton) {
            let faces = groups.flatMap { $0 }
            if faces != self.faces || style.bodyFont != bodyFont {
                self.faces = faces
                bodyFont = style.bodyFont
                button.menu?.items = groups.enumerated().flatMap { index, group in
                    (index == 0 ? [] : [.separator()]) + group.map { item(for: $0, bodyFont: style.bodyFont) }
                }
            }
            button.select(button.menu?.items.first { $0.tag == faces.firstIndex(of: chosen) && !$0.isSeparatorItem })
        }

        private func item(for face: FontFace?, bodyFont: FontFace) -> NSMenuItem {
            let item = NSMenuItem(title: face.menuTitle, action: nil, keyEquivalent: "")
            item.attributedTitle = NSAttributedString(
                string: face.menuTitle,
                attributes: [.font: FontRole.sampleFont(for: face, bodyFont: bodyFont)]
            )
            item.tag = faces.firstIndex(of: face) ?? -1
            return item
        }

        @objc func pick(_ button: NSPopUpButton) {
            let tag = button.selectedTag()
            guard faces.indices.contains(tag) else { return }
            choose?(faces[tag])
        }
    }
}
