import AppKit

/// The whole preview is the button. Until there is a thumbnail, and if there never is one, it stands on
/// the fill of a box of the theme. A video that will not start to play here is opened where it is.
final class YouTubeView: PosterView {
    private var theme: Theme
    private let video: YouTubeVideo
    private let access: YouTubeAccess

    init(thumbnail: HeldPicture, theme: Theme, label: String, video: YouTubeVideo, access: YouTubeAccess) {
        self.theme = theme
        self.video = video
        self.access = access
        super.init(picture: thumbnail, cornerRadius: theme.figure.cornerRadius, gravity: .resizeAspectFill)
        playButton.setAccessibilityLabel(label)
        picture.onImageChange = { [weak self] in self?.thumbnailDidChange() }
        thumbnailDidChange()
    }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = theme.codeBox.fill.cgColor
        layer?.borderColor = theme.codeBox.border?.cgColor
        // A layer draws its border over what is in it.
        layer?.borderWidth = picture.hasImage || theme.codeBox.border == nil ? 0 : 0.5
    }

    override func layout() {
        super.layout()
        playButton.frame = bounds
    }

    override func restyle(_ theme: Theme) {
        super.restyle(theme)
        self.theme = theme
        thumbnailDidChange()
    }

    override func makePlayer() -> any PlayerView {
        access.player(video, access.open) { [weak self] hasPlayed in
            guard let self, isPlaying else { return }
            stop()
            // Only the click that asked for it to start is a reason to leave the app.
            if !hasPlayed {
                access.open(video.pageURL)
            }
        }
    }

    private func thumbnailDidChange() {
        // A white button is lost on a pale fill.
        playButton.contentTintColor = picture.hasImage ? .white : theme.figure.captionText.color
        needsDisplay = true
    }
}
