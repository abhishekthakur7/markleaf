import AVKit
import AppKit

final class VideoView: PosterView {
    private let url: URL

    init(poster: HeldPicture, cornerRadius: CGFloat) {
        url = poster.url
        super.init(picture: poster, cornerRadius: cornerRadius, gravity: .resizeAspect)
        layer?.backgroundColor = NSColor.black.cgColor
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func makePlayer() -> any PlayerView {
        let playerView = AVPlayerView()
        playerView.player = AVPlayer(url: url)
        playerView.player?.play()
        return playerView
    }
}

extension AVPlayerView: PlayerView {
    func end() {
        player?.pause()
        player = nil
    }
}
