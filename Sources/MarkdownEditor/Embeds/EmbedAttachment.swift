import AppKit

/// An attachment that sizes itself to the available width and may load its content lazily.
///
/// Subclasses give their size through `size(fitting:)` and what they show through `makeView()`.
class EmbedAttachment: NSTextAttachment {
    /// What a picture or a diagram is taken to be tall until it is loaded.
    static let estimatedPictureHeight: CGFloat = 300

    /// Called on the main thread when the attachment's size or content changed and it must be laid out again.
    var onChange: (() -> Void)?
    /// When set, the block is shown as plain markdown instead.
    private(set) var isUnavailable = false
    private(set) var look: EmbedLook?

    init() {
        super.init(data: nil, ofType: nil)
        image = Self.placeholder
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Call every time the attachment is about to be displayed.
    @MainActor final func prepare(in newLook: EmbedLook) {
        guard newLook != look else { return }
        let isFirst = look == nil
        look = newLook
        lookDidChange(to: newLook)
        if isFirst {
            load()
        }
    }

    /// Called before `load`, and again whenever the attachment is to be displayed in another look.
    @MainActor func lookDidChange(to look: EmbedLook) {}

    /// Starts loading. Called once, when the attachment is first about to be displayed.
    @MainActor func load() {}

    /// Called before the attachment is displayed, when it replaces `former`, one of the same type whose
    /// block was edited into this one's, so that it can show what that did until it has its own content.
    @MainActor func takeOver(from former: EmbedAttachment) {}

    /// Called when the attachment is about to come into view, so that it can have its content at
    /// hand by then. `viewIsFar` follows once it is not near the view any more.
    @MainActor func viewIsNear() {}

    @MainActor func viewIsFar() {}

    func size(fitting width: CGFloat) -> CGSize { .zero }

    @MainActor func makeView() -> NSView? {
        nil
    }

    /// The view to show in `host`, the text view that is asking.
    @MainActor func view(in host: NSView?) -> NSView? {
        makeView()
    }

    @MainActor func markUnavailable() {
        isUnavailable = true
        onChange?()
    }

    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any],
        location: any NSTextLocation,
        textContainer: NSTextContainer?,
        proposedLineFragment: CGRect,
        position: CGPoint
    ) -> CGRect {
        CGRect(origin: .zero, size: size(fitting: Self.usableWidth(of: proposedLineFragment, attributes, in: textContainer)))
    }

    override func viewProvider(
        for parentView: NSView?,
        location: any NSTextLocation,
        textContainer: NSTextContainer?
    ) -> NSTextAttachmentViewProvider? {
        // TextKit only calls this on the main thread, but does not declare it.
        nonisolated(unsafe) let attachment = self
        let host = parentView
        nonisolated(unsafe) var view: NSView?
        MainActor.assumeIsolated { view = attachment.view(in: host) }
        guard let view else { return nil }
        let provider = EmbedViewProvider(
            textAttachment: self,
            parentView: parentView,
            textLayoutManager: textContainer?.textLayoutManager,
            location: location
        )
        provider.tracksTextAttachmentViewBounds = false
        provider.view = view
        // The text view puts the view in place when it next lays out, and TextKit first asks for
        // the provider while drawing, after layout is over. Nothing else would ask for another.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { host?.needsLayout = true }
        }
        return provider
    }

    /// The proposed line does not have its paragraph's indents taken off.
    fileprivate static func usableWidth(
        of lineFragment: CGRect, _ attributes: [NSAttributedString.Key: Any], in textContainer: NSTextContainer?
    ) -> CGFloat {
        let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle
        let indents = (paragraph?.headIndent ?? 0) - (paragraph?.tailIndent ?? 0)
        return max(lineFragment.width - 2 * (textContainer?.lineFragmentPadding ?? 0) - indents, 40)
    }

    /// While there is no view to show, TextKit draws the attachment's image, and for an attachment
    /// without one a stand-in icon.
    private static let placeholder = NSImage(size: NSSize(width: 1, height: 1))
}

private final class EmbedViewProvider: NSTextAttachmentViewProvider {
    override func loadView() {}

    override func attachmentBounds(
        for attributes: [NSAttributedString.Key: Any],
        location: any NSTextLocation,
        textContainer: NSTextContainer?,
        proposedLineFragment: CGRect,
        position: CGPoint
    ) -> CGRect {
        guard let attachment = textAttachment as? EmbedAttachment else { return .zero }
        let width = EmbedAttachment.usableWidth(of: proposedLineFragment, attributes, in: textContainer)
        return CGRect(origin: .zero, size: attachment.size(fitting: width))
    }
}
