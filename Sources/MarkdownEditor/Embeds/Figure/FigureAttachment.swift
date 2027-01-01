import AppKit

/// A picture of some kind with its alternative text as a caption beneath.
///
/// Subclasses give the picture through `makeHeldPicture(of:)` and `pictureSize(fitting:)`, show it in a
/// view of their own through `makePictureView`, and call `pictureIsMissing` from `loadPicture()` or
/// later when there is none to show, which puts a notice in its place. Once the file has changed, the
/// notice coming into view has `loadPicture()` called again.
class FigureAttachment: EmbedAttachment {
    let alternativeText: String
    let url: URL?
    /// What the notice calls the picture; `nil` when it has no name worth telling.
    private let name: String?
    private var caption: Caption?
    private var isMissing = false
    /// The state of the file that there was no picture to be had from.
    private var missingVersion: ImageCache.FileVersion?
    private var isLoaded = false
    /// Held while the figure is near the view. `nil` when there can be none.
    @MainActor private(set) lazy var heldPicture: HeldPicture? = url.flatMap { self.makeHeldPicture(of: $0) }

    init(alternativeText: String, url: URL?) {
        self.alternativeText = Self.captionText(for: alternativeText)
        self.url = url
        name = url?.pictureName
        super.init()
    }

    /// The height of a figure before there is one to ask.
    static func estimatedHeight(
        alternativeText: String, pictureHeight: CGFloat, caption: TextHeightEstimate, theme: Theme, pageWidth: CGFloat
    ) -> CGFloat {
        let length = captionText(for: alternativeText).utf16.count
        guard length > 0 else { return pictureHeight }
        return pictureHeight + theme.figure.gap + caption.height(of: length, in: captionWidth(within: pageWidth, theme))
    }

    /// Empty when there is to be no caption.
    private static func captionText(for alternativeText: String) -> String {
        alternativeText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func captionWidth(within width: CGFloat, _ theme: Theme) -> CGFloat {
        min(width, theme.columnWidth)
    }

    @MainActor func makeHeldPicture(of url: URL) -> HeldPicture? { nil }

    func pictureSize(fitting width: CGFloat) -> CGSize { .zero }

    @MainActor func makePictureView(of picture: HeldPicture, theme: Theme) -> NSView {
        ImageView(picture: picture, cornerRadius: theme.figure.cornerRadius)
    }

    @MainActor override func viewIsNear() {
        heldPicture?.hold(for: self)
    }

    @MainActor final override func viewIsFar() {
        heldPicture?.release(for: self)
    }

    @MainActor final func pictureIsMissing(in version: ImageCache.FileVersion?) {
        missingVersion = version
        guard !isMissing else { return }
        isMissing = true
        // The line is being laid out while the attachment loads, and TextKit goes wrong when told
        // then that it changed.
        if isLoaded {
            onChange?()
        }
    }

    /// Finds out about the picture before it is first laid out.
    @MainActor func loadPicture() {}

    @MainActor final override func load() {
        loadPicture()
        isLoaded = true
    }

    /// A file that stays as it was is not read again.
    @MainActor private func loadAgainIfChanged() {
        guard isMissing, let url, url.isFileURL, ImageCache.FileVersion(url) != missingVersion else { return }
        isMissing = false
        isLoaded = false
        load()
        if !isMissing {
            onChange?()
        }
    }

    @MainActor final override func lookDidChange(to look: EmbedLook) {
        caption = alternativeText.isEmpty ? nil : Caption(alternativeText, style: look.theme.figure)
    }

    final override func size(fitting width: CGFloat) -> CGSize {
        let parts = parts(fitting: width)
        return CGSize(width: width, height: (parts.caption ?? parts.picture).maxY)
    }

    @MainActor final override func makeView() -> NSView? {
        guard let look else { return nil }
        let notice = "Could not load \(name ?? "this picture")"
        let picture: NSView = isMissing
            ? MissingPictureView(notice: notice, theme: look.theme) { [weak self] in self?.loadAgainIfChanged() }
            : heldPicture.map { makePictureView(of: $0, theme: look.theme) } ?? NSView()
        let label = [alternativeText, isMissing ? notice : ""].filter { !$0.isEmpty }.joined(separator: ". ")
        return FigureView(picture: picture, caption: caption, label: label, parts: parts)
    }

    /// With the origin at the top left of the figure.
    private func parts(fitting width: CGFloat) -> FigureView.Parts {
        guard let theme = look?.theme else { return (.zero, nil) }
        var size = isMissing
            ? CGSize(width: width, height: 5 * theme.body.lineHeight)
            : pictureSize(fitting: width)
        size.height = size.height.rounded()
        func frame(_ size: CGSize, y: CGFloat) -> CGRect {
            let x = theme.figure.alignment == .center ? ((width - size.width) / 2).rounded() : 0
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
        return (
            picture: frame(size, y: 0),
            caption: caption.map {
                frame($0.size(fitting: Self.captionWidth(within: width, theme)), y: size.height + theme.figure.gap.rounded())
            }
        )
    }
}

extension URL {
    fileprivate var pictureName: String? {
        scheme == "data" || lastPathComponent.isEmpty ? nil : lastPathComponent
    }
}
