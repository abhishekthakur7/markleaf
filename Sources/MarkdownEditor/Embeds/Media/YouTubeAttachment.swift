import AppKit
import ImageIO

/// Shows the thumbnail of a video on YouTube, which plays it in its place.
final class YouTubeAttachment: FigureAttachment {
    private let video: YouTubeVideo
    private let access: YouTubeAccess

    init(video: YouTubeVideo, alternativeText: String, access: YouTubeAccess) {
        self.video = video
        self.access = access
        super.init(alternativeText: alternativeText, url: video.pageURL)
    }

    @MainActor override func makeHeldPicture(of url: URL) -> HeldPicture? {
        let thumbnails = video.thumbnailURLs
        guard let key = thumbnails.first else { return nil }
        return HeldPicture(url: key) { [fetch = access.fetch] key, _ in
            await ImageCache.shared.image(of: key) {
                for thumbnail in thumbnails {
                    if let data = await fetch(thumbnail), let source = CGImageSourceCreateWithData(data as CFData, nil),
                       let image = CGImageSourceCreateImageAtIndex(source, 0, nil) {
                        return image
                    }
                }
                return nil
            }
        }
    }

    override func pictureSize(fitting width: CGFloat) -> CGSize {
        VideoAttachment.pictureSize(filling: width)
    }

    @MainActor override func makePictureView(of picture: HeldPicture, theme: Theme) -> NSView {
        let label = ["Play YouTube video", alternativeText].filter { !$0.isEmpty }.joined(separator: ": ")
        return YouTubeView(thumbnail: picture, theme: theme, label: label, video: video, access: access)
    }
}
