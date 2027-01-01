import AppKit

final class DiagramAttachment: EmbedAttachment {
    private let source: String
    private var diagram: NSPDFImageRep?
    private var configuration: MermaidConfiguration?
    private var scale: CGFloat = 1

    init(source: String) {
        self.source = source
        super.init()
    }

    /// Goes on showing the diagram as it was until it is there in the new look.
    @MainActor override func lookDidChange(to look: EmbedLook) {
        let new = MermaidConfiguration(look)
        // A diagram is drawn to go with its design's own size of body text, and is scaled for any
        // other, which takes no rendering.
        scale = look.theme.style.textSize / DocumentStyle(design: look.theme.style.design).textSize
        guard new != configuration else { return }
        configuration = new
        Task { @MainActor in
            let rendered = await DiagramRenderer.shared.mermaidImage(for: source, configuration: new)
            guard configuration == new else { return }
            guard let rendered else {
                if diagram == nil {
                    markUnavailable()
                }
                return
            }
            diagram = rendered
            onChange?()
        }
    }

    override func size(fitting width: CGFloat) -> CGSize {
        guard let diagram, diagram.size.width > 0 else { return CGSize(width: width, height: 120) }
        return CGSize(width: diagram.size.width * scale, height: diagram.size.height * scale).fitted(toWidth: width)
    }

    @MainActor override func makeView() -> NSView? {
        diagram.map(DiagramView.init)
    }
}

/// Holds a bitmap of the diagram only while it is on screen, as every view does. As the attachment's
/// image, the diagram would be drawn again with each keystroke in the text around it.
private final class DiagramView: NSView {
    private let diagram: NSPDFImageRep

    init(diagram: NSPDFImageRep) {
        self.diagram = diagram
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func draw(_ dirtyRect: NSRect) {
        diagram.draw(in: bounds)
    }
}
