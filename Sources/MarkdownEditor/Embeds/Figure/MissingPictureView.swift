import AppKit

/// Stands where a picture would be.
final class MissingPictureView: NSView {
    private let notice: String
    private let theme: Theme
    private let isAwaited: Bool
    private let onAppear: @MainActor () -> Void
    private var appearing: Task<Void, Never>?

    /// `onAppear` is called when the view comes into a window, and for a picture that is on its way,
    /// from then on every second that it stays there.
    init(notice: String, theme: Theme, isAwaited: Bool, onAppear: @escaping @MainActor () -> Void) {
        self.notice = notice
        self.theme = theme
        self.isAwaited = isAwaited
        self.onAppear = onAppear
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var isFlipped: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        appearing?.cancel()
        guard window != nil else { return }
        // Views are put in place during layout, when TextKit must not be told that a line changed.
        appearing = Task { [isAwaited, onAppear] in
            repeat {
                onAppear()
                if isAwaited {
                    try? await Task.sleep(for: .seconds(1))
                }
            } while isAwaited && !Task.isCancelled
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if let context = NSGraphicsContext.current?.cgContext {
            let radius = theme.figure.cornerRadius
            // AppKit's corners and flatness. Core Graphics' own are antialiased a little differently.
            context.setFlatness(NSBezierPath.defaultFlatness)
            theme.codeBox.draw(in: bounds, of: context) {
                NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).cgPath
            }
        }

        let text = theme.figure.captionText
        let configuration = NSImage.SymbolConfiguration(pointSize: 1.5 * text.font.pointSize, weight: .light)
            .applying(NSImage.SymbolConfiguration(paletteColors: [text.color]))
        let symbol = NSImage(systemSymbolName: "photo", accessibilityDescription: nil)?.withSymbolConfiguration(configuration)
        let symbolSize = symbol?.size ?? .zero
        let gap = 0.4 * text.lineHeight
        let top = ((bounds.height - symbolSize.height - gap - text.glyphHeight) / 2).rounded()
        symbol?.draw(in: NSRect(
            origin: NSPoint(x: ((bounds.width - symbolSize.width) / 2).rounded(), y: top), size: symbolSize
        ))

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingMiddle
        var attributes = text.attributes
        attributes[.paragraphStyle] = paragraph
        (notice as NSString).draw(
            in: NSRect(x: 0, y: top + symbolSize.height + gap, width: bounds.width, height: text.lineHeight)
                .insetBy(dx: min(theme.codeBox.padding.width, bounds.width / 8), dy: 0),
            withAttributes: attributes
        )
    }
}
