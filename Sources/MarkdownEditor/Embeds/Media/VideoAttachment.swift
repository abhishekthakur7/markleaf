import AVFoundation
import AppKit

/// Shows a poster frame until played.
final class VideoAttachment: FigureAttachment {
    /// Set when there turns out to be nothing to play at an address, where a file is instead taken to
    /// be missing and looked at again once it has changed.
    @MainActor private var isUnplayable = false

    @MainActor override func makeHeldPicture(of url: URL) -> HeldPicture? {
        HeldPicture(url: url) { [weak self] url, _ in
            let poster = await Self.makePoster(of: url)
            if poster != nil {
                self?.isUnplayable = false
            }
            return poster
        } onFailure: { [weak self] in
            // A video with no poster is only broken if it cannot be played either.
            self?.checkPlayable(url, in: $0)
        }
    }

    @MainActor override func loadPicture() {
        guard let url else { return pictureIsMissing(in: nil) }
        FileRead.start(of: url, { (version: ImageCache.FileVersion($0), mayBeRead: $0.mayBeRead) }) { [weak self] in
            if !$0.mayBeRead {
                self?.pictureIsMissing(in: $0.version)
            } else if self?.isMissing == true {
                // The file that was waited for can still be on its way.
                self?.checkPlayable(url, in: $0.version)
            }
        }
    }

    /// Everything that reads a video gets it from here.
    static func asset(at url: URL) -> AVURLAsset? {
        url.mayBeRead ? AVURLAsset(url: url) : nil
    }

    /// The shape of a video, and of what stands for one.
    static func pictureSize(filling width: CGFloat) -> CGSize {
        CGSize(width: width, height: width * 9 / 16)
    }

    override func pictureSize(fitting width: CGFloat) -> CGSize {
        Self.pictureSize(filling: width)
    }

    @MainActor override func makePictureView(of picture: HeldPicture, theme: Theme) -> NSView {
        VideoView(
            poster: picture, cornerRadius: theme.figure.cornerRadius, failureNotice: failureNotice,
            isUnplayable: isUnplayable
        )
    }

    @MainActor private func checkPlayable(_ url: URL, in version: ImageCache.FileVersion) {
        Task {
            // A stream can play although no frame of it can be had, and so can a file of sound alone.
            let isPlayable = (try? await FileRead.value(of: url) { Self.asset(at: $0) }?.load(.isPlayable)) == true
            if url.isFileURL {
                if !isPlayable {
                    pictureIsMissing(in: version)
                } else if isMissing {
                    pictureIsMeasured()
                }
            } else if isUnplayable != !isPlayable {
                isUnplayable = !isPlayable
                onChange?()
            }
        }
    }

    @MainActor private static func makePoster(of url: URL) async -> ImageCache.Picture? {
        await ImageCache.shared.image(of: url) {
            guard let asset = await FileRead.value(of: url, { asset(at: $0) }) else { return nil }
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 1280, height: 720)
            return try? await generator.image(at: .zero).image
        }
    }
}
