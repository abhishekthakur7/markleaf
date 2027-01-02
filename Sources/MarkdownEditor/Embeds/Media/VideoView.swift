import AVKit
import AppKit

final class VideoView: PosterView {
    private let url: URL
    private let failureNotice: String
    private let patience: DispatchTimeInterval
    private var status: NSKeyValueObservation?

    init(
        poster: HeldPicture, cornerRadius: CGFloat, failureNotice: String, isUnplayable: Bool,
        patience: DispatchTimeInterval = FileRead.patience
    ) {
        url = poster.url
        self.patience = patience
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
        playerView.player = AVPlayer()
        FileRead.start(of: url, patience: patience, { VideoAttachment.asset(at: $0) }) { [weak self, weak playerView] in
            self?.play($0, in: playerView)
        }
        return playerView
    }

    private func play(_ asset: AVURLAsset?, in playerView: AVPlayerView?) {
        // One that has been stopped since has no player left.
        guard let playerView, let player = playerView.player else { return }
        guard let asset else {
            // Once it has been put in place.
            Task { [weak playerView] in fail(playerView) }
            return
        }
        let item = AVPlayerItem(asset: asset)
        status = item.observe(\.status) { [weak self, weak playerView] item, _ in
            guard item.status == .failed else { return }
            Task { @MainActor in self?.fail(playerView) }
        }
        player.replaceCurrentItem(with: item)
        player.play()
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
