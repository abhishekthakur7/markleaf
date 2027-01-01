import AVFoundation
import AppKit

/// Shows a poster frame until played.
final class VideoAttachment: FigureAttachment {
    @MainActor override func makeHeldPicture(of url: URL) -> HeldPicture? {
        HeldPicture(url: url, load: Self.makePoster) { [weak self] in self?.noPoster(of: url, in: $0) }
    }

    @MainActor override func loadPicture() {
        let version = url.map(ImageCache.FileVersion.init)
        guard let url, !url.isFileURL || FileManager.default.fileExists(atPath: url.path) else {
            pictureIsMissing(in: version)
            return
        }
    }

    /// The shape of a video, and of what stands for one.
    static func pictureSize(filling width: CGFloat) -> CGSize {
        CGSize(width: width, height: width * 9 / 16)
    }

    override func pictureSize(fitting width: CGFloat) -> CGSize {
        Self.pictureSize(filling: width)
    }

    @MainActor override func makePictureView(of picture: HeldPicture, theme: Theme) -> NSView {
        VideoView(poster: picture, cornerRadius: theme.figure.cornerRadius)
    }

    /// A video with no poster is only broken if it cannot be played either.
    @MainActor private func noPoster(of url: URL, in version: ImageCache.FileVersion) {
        // A remote one can play although no frame of it can be had, as a stream does.
        guard url.isFileURL else { return }
        Task {
            // So can a file of sound alone.
            if (try? await AVURLAsset(url: url).load(.isPlayable)) != true {
                pictureIsMissing(in: version)
            }
        }
    }

    @MainActor private static func makePoster(of url: URL) async -> ImageCache.Picture? {
        await ImageCache.shared.image(of: url) {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 1280, height: 720)
            return try? await generator.image(at: .zero).image
        }
    }
}
