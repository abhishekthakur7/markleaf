import AppKit
import SwiftUI

/// Reports whether the pointer has come to the window's leading edge, and not left it for the page
/// since.
struct EdgePointer: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> TrackingView {
        TrackingView()
    }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.onChange = onChange
    }

    final class TrackingView: NSView {
        var onChange: ((Bool) -> Void)?
        private var isNear = false

        private static let reach: CGFloat = 18
        /// Past the card that the edge opens, which is to stay while the pointer is on it.
        private static let leave = MarginContents.cardReach + 12
        /// The toolbar's height, where the edge is the window's buttons'.
        private static let below: CGFloat = 60

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(
                rect: bounds,
                options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways],
                owner: self
            ))
        }

        override func mouseMoved(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            let fromTop = isFlipped ? point.y : bounds.maxY - point.y
            if point.x < Self.reach, fromTop > Self.below {
                report(true)
            } else if point.x > Self.leave {
                report(false)
            }
        }

        override func mouseExited(with event: NSEvent) {
            report(false)
        }

        private func report(_ near: Bool) {
            guard near != isNear else { return }
            isNear = near
            onChange?(near)
        }
    }
}
