import AppKit

/// A scroll bar whose knob shows what `position` says rather than what the scroll view works out from
/// the frame of its document.
final class DocumentScroller: NSScroller {
    struct Position {
        /// From 0 at the start of the document to 1 at its end.
        var value: Double
        /// How much of the document is in view.
        var proportion: CGFloat
    }

    var position: (() -> Position?)?
    /// Called with the value the user moves the knob to.
    var onMove: ((Double) -> Void)?
    /// Called for a click beside the knob that asks for a page.
    var onPage: ((_ forward: Bool) -> Void)?

    private var isDragging = false
    /// What was last asked for, by the user or by the scroll view.
    private var requestedValue = 0.0

    override class var isCompatibleWithOverlayScrollers: Bool { self == DocumentScroller.self }

    override var doubleValue: Double {
        get { super.doubleValue }
        set {
            requestedValue = newValue
            super.doubleValue = isDragging ? newValue : position?()?.value ?? newValue
        }
    }

    override var knobProportion: CGFloat {
        get { super.knobProportion }
        set { super.knobProportion = position?()?.proportion ?? newValue }
    }

    func update() {
        guard !isDragging, let position = position?() else { return }
        super.doubleValue = position.value
        super.knobProportion = position.proportion
    }

    override func trackKnob(with event: NSEvent) {
        isDragging = true
        super.trackKnob(with: event)
        isDragging = false
        update()
    }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        switch hitPart {
        case .knob, .knobSlot:
            let value = requestedValue
            onMove?(value)
            if isDragging {
                // The scroll view has set its own idea of the value meanwhile.
                doubleValue = value
            }
            return true
        case .incrementPage, .decrementPage:
            onPage?(hitPart == .incrementPage)
            return true
        default:
            return super.sendAction(action, to: target)
        }
    }
}
