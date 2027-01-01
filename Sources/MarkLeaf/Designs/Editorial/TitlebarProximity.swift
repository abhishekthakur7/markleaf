import AppKit
import SwiftUI

/// Reports whether the pointer is near the top of the window, and fades the window's own buttons
/// while the toolbar rests.
struct TitlebarProximity: NSViewRepresentable {
    let isForward: Bool
    let onChange: (Bool) -> Void

    /// The toolbar's own items fade with the window's buttons.
    static let fadeDuration = 0.25

    func makeNSView(context: Context) -> ProximityView {
        ProximityView()
    }

    func updateNSView(_ view: ProximityView, context: Context) {
        view.onChange = onChange
        view.showButtons(isForward)
    }

    static func dismantleNSView(_ view: ProximityView, coordinator: ()) {
        view.showButtons(true)
    }

    final class ProximityView: NSView {
        var onChange: ((Bool) -> Void)?
        private var leaving: Task<Void, Never>?
        private var showsButtons = true

        private static let reach: CGFloat = 76
        private static let restDelay = Duration.milliseconds(350)

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: NSRect(x: 0, y: bounds.maxY - Self.reach, width: bounds.width, height: Self.reach),
                options: [.mouseEnteredAndExited, .activeAlways],
                owner: self
            ))
        }

        override func mouseEntered(with event: NSEvent) {
            leaving?.cancel()
            onChange?(true)
        }

        override func mouseExited(with event: NSEvent) {
            leaving = Task { [weak self] in
                try? await Task.sleep(for: Self.restDelay)
                guard !Task.isCancelled else { return }
                self?.onChange?(false)
            }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            applyButtons(animated: false)
        }

        func showButtons(_ shows: Bool) {
            guard shows != showsButtons else { return }
            showsButtons = shows
            applyButtons(animated: true)
        }

        private func applyButtons(animated: Bool) {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = animated ? TitlebarProximity.fadeDuration : 0
                for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    window?.standardWindowButton(kind)?.animator().alphaValue = showsButtons ? 1 : 0.35
                }
            }
        }
    }
}
