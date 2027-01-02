import AppKit

/// A picture of some kind with its alternative text as a caption beneath.
///
/// Subclasses give the picture through `makeHeldPicture(of:)` and `pictureSize(fitting:)`, show it in a
/// view of their own through `makePictureView`, and call `pictureIsMissing` from `loadPicture()` or
/// later when there is none to show, which puts a notice in its place. While the notice is in view,
/// `loadPicture()` is called again once the file has changed, and the notice stays until
/// `pictureIsMeasured` is called. One that only learns the size later calls that then too.
class FigureAttachment: EmbedAttachment {
    let alternativeText: String
    let url: URL?
    /// What the notice calls the picture; `nil` when it has no name worth telling.
    private let name: String?
    var failureNotice: String { "Could not load \(name ?? "this picture")" }
    private var caption: Caption?
    /// Why there is no picture to show, and the state of the file that none was to be had from.
    private var missing: (isBeingDownloaded: Bool, version: ImageCache.FileVersion?)?
    var isMissing: Bool { missing != nil }
    private var notice: String? {
        missing.map { $0.isBeingDownloaded ? "Downloading \(name ?? "this picture")…" : failureNotice }
    }
    private var isCheckingFile = false
    private var isLoaded = false
    private var fittedWidth: CGFloat?
    /// The one of the views made for this figure that was last set playing.
    private weak var playingView: FigureView?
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
        let text = captionText(for: alternativeText) as NSString
        guard text.length > 0 else { return pictureHeight }
        let wide = text.wideCharacters(in: NSRange(location: 0, length: text.length))
        let height = caption.height(of: text.length, wide: wide, in: captionWidth(within: pageWidth, theme))
        return pictureHeight + theme.figure.gap + height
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
        heldPicture?.hold(for: self, width: expectedPixelWidth)
    }

    /// How many pixels wide the picture is going to be shown, before there is a view to say. Until it
    /// has been laid out, the figure is taken to be as wide as the theme lets it.
    @MainActor private var expectedPixelWidth: CGFloat {
        guard let theme = look?.theme else { return 0 }
        let width = fittedWidth ?? theme.columnWidth + 2 * theme.preferredOutset
        return pictureSize(fitting: width).width * (NSScreen.main?.backingScaleFactor ?? 2)
    }

    @MainActor final override func viewIsFar() {
        heldPicture?.release(for: self)
    }

    @MainActor final func pictureIsMissing(in version: ImageCache.FileVersion?, isBeingDownloaded: Bool = false) {
        let isAsBefore = missing?.isBeingDownloaded == isBeingDownloaded
        missing = (isBeingDownloaded, version)
        if !isAsBefore {
            lineDidChange()
        }
    }

    @MainActor final func pictureIsMeasured() {
        missing = nil
        lineDidChange()
    }

    /// The line is being laid out while the attachment loads, and TextKit goes wrong when told then
    /// that it changed.
    @MainActor private func lineDidChange() {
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
        guard isMissing, !isCheckingFile, let url, url.isFileURL else { return }
        isCheckingFile = true
        // Asked again and again, so the main thread does not wait for the answer.
        Task { [weak self] in
            let version = await FileRead.value(of: url, ImageCache.FileVersion.init)
            self?.isCheckingFile = false
            self?.loadAgain(unlessIn: version)
        }
    }

    @MainActor private func loadAgain(unlessIn version: ImageCache.FileVersion) {
        guard let former = missing, version != former.version else { return }
        missing?.version = version
        loadPicture()
    }

    @MainActor final override func lookDidChange(to look: EmbedLook) {
        caption = alternativeText.isEmpty ? nil : Caption(alternativeText, style: look.theme.figure)
    }

    final override func size(fitting width: CGFloat) -> CGSize {
        fittedWidth = width
        let parts = parts(fitting: width)
        return CGSize(width: width, height: (parts.caption ?? parts.picture).maxY)
    }

    @MainActor final override func makeView() -> NSView? {
        guard let look else { return nil }
        let picture: NSView = if let notice {
            MissingPictureView(notice: notice, theme: look.theme, isWatched: url?.isFileURL == true) { [weak self] in
                self?.loadAgainIfChanged()
            }
        } else {
            heldPicture.map { makePictureView(of: $0, theme: look.theme) } ?? NSView()
        }
        let label = [alternativeText, notice ?? ""].filter { !$0.isEmpty }.joined(separator: ". ")
        let view = FigureView(picture: picture, caption: caption, label: label, parts: parts)
        (picture as? PosterView)?.onPlay = { [weak self, weak view] in self?.playingView = view }
        return view
    }

    /// What is playing goes on when a text view asks again, as one does when every line is built anew,
    /// be it the same text view or the one that shows the document from now on.
    final override func view(in host: NSView?) -> NSView? {
        // Without one the view is not going on screen, and what plays stays where it is.
        guard host != nil, let playing = playingView, playing.isPlaying else { return makeView() }
        guard !isMissing, let look else {
            playing.stop()
            return makeView()
        }
        playing.restyle(caption: caption, theme: look.theme)
        return playing
    }

    /// With the origin at the top left of the figure.
    private func parts(fitting width: CGFloat) -> FigureView.Parts {
        guard let theme = look?.theme else { return (.zero, nil) }
        var size = isMissing
            ? CGSize(width: width, height: 5 * theme.body.lineHeight)
            : pictureSize(fitting: width)
        size.height = max(size.height.rounded(), 1)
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
