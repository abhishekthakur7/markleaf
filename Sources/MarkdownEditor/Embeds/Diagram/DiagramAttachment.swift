import AppKit

final class DiagramAttachment: EmbedAttachment {
    /// The code as Mermaid is given it.
    let source: String
    private let renderer: DiagramRenderer
    private var diagram: DiagramPicture?
    /// Whether `diagram` is that of the source as it was before an edit.
    private var isOutdated = false
    /// The look that is drawn or being drawn. None after a failure, so that it is asked for again.
    private var configuration: MermaidConfiguration?
    private var scale: CGFloat = 1

    @MainActor init(source: String, renderer: DiagramRenderer = .shared) {
        self.source = source
        self.renderer = renderer
        super.init()
    }

    @MainActor override func takeOver(from former: EmbedAttachment) {
        diagram = (former as? DiagramAttachment)?.diagram
        isOutdated = diagram != nil
    }

    /// Goes on showing the diagram as it was until it is there in the new look.
    @MainActor override func lookDidChange(to look: EmbedLook) {
        // A diagram is drawn to go with its design's own size of body text, and is scaled for any
        // other, which takes no rendering.
        scale = look.theme.style.textSize / DocumentStyle(design: look.theme.style.design).textSize
        draw(in: look)
    }

    @MainActor override func viewIsNear() {
        drawAgainIfFailed()
    }

    @MainActor private func drawAgainIfFailed() {
        if configuration == nil, let look {
            draw(in: look)
        }
    }

    @MainActor private func draw(in look: EmbedLook) {
        let new = MermaidConfiguration(look)
        guard new != configuration else { return }
        configuration = new
        // Holds the attachment weakly, so that one that has been discarded waits for no render.
        Task { @MainActor [weak self, renderer, source] in
            let isWanted = { [weak self] in self?.configuration == new }
            var rendering = await renderer.render(source, configuration: new, isWanted: isWanted)
            // Nothing else asks again for a diagram that stays on screen.
            if case .failed = rendering, isWanted() {
                try? await Task.sleep(for: renderer.retryPause)
                rendering = await renderer.render(source, configuration: new, isWanted: isWanted)
            }
            guard let self, configuration == new else { return }
            switch rendering {
            case .drawn(let picture):
                diagram = picture
                isOutdated = false
                onChange?()
            case .undrawable:
                if diagram == nil || isOutdated {
                    markUnavailable()
                }
            case .failed:
                configuration = nil
            }
        }
    }

    override func size(fitting width: CGFloat) -> CGSize {
        guard let diagram, diagram.size.width > 0 else { return CGSize(width: width, height: 120) }
        return CGSize(width: diagram.size.width * scale, height: diagram.size.height * scale).fitted(toWidth: width)
    }

    @MainActor override func makeView() -> NSView? {
        // TextKit asks as the diagram comes into view, which is the time to try a failed one again.
        drawAgainIfFailed()
        return diagram.map(DiagramView.init)
    }
}

/// Holds a bitmap of the diagram only while it is on screen, as every view does. As the attachment's
/// image, the diagram would be drawn again with each keystroke in the text around it.
private final class DiagramView: NSView {
    private let diagram: DiagramPicture

    init(diagram: DiagramPicture) {
        self.diagram = diagram
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draw(_ dirtyRect: NSRect) {
        diagram.draw(in: bounds, dirtyRect: dirtyRect)
    }
}
