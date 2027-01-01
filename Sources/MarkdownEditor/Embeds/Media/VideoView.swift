import AVKit
import AppKit

final class VideoView: PosterView {
    private let url: URL
    private let failureNotice: String
    private var status: NSKeyValueObservation?

    init(poster: HeldPicture, cornerRadius: CGFloat, failureNotice: String, isUnplayable: Bool) {
        url = poster.url
        self.failureNotice = failureNotice
        super.init(picture: poster, cornerRadius: cornerRadius, gravity: .resizeAspect)
        layer?.backgroundColor = NSColor.black.cgColor
        if isUnplayable {
            notice = failureNotice
            // A frame of it shows that it can be had after all.
            picture.onImageChange = { [weak self] in
                if self?.picture.hasImage == true {
                    self?.notice = nil
                }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func makePlayer() -> any PlayerView {
        let playerView = AVPlayerView()
        let item = VideoAttachment.asset(at: url).map { AVPlayerItem(asset: $0) }
        playerView.player = AVPlayer(playerItem: item)
        if let item {
            status = item.observe(\.status) { [weak self, weak playerView] item, _ in
                guard item.status == .failed else { return }
                Task { @MainActor in self?.fail(playerView) }
            }
        } else {
            // Once it has been put in place.
            Task { [weak playerView] in fail(playerView) }
        }
        playerView.player?.play()
        return playerView
    }

    private func fail(_ playerView: AVPlayerView?) {
        // Word of one that has been stopped since can still arrive.
        guard let playerView, playerView.superview === self else { return }
        stop()
        notice = failureNotice
    }
}

extension AVPlayerView: PlayerView {
    func end() {
        player?.pause()
        player = nil
    }
}
