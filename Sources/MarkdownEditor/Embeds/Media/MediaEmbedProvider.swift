import Foundation
import MarkdownCore

final class MediaEmbedProvider: EmbedProvider {
    /// Kept while the theme is, as measuring a style is too slow to do for every figure in a long document.
    private var caption: (theme: Theme, estimate: TextHeightEstimate)?
    private let youTube: YouTubeAccess

    init(youTube: YouTubeAccess = .live) {
        self.youTube = youTube
    }

    func canEmbed(_ block: Block) -> Bool {
        if case .media = block.kind {
            return true
        }
        return false
    }

    func makeAttachment(for block: Block, source: String, context: EmbedContext) -> EmbedAttachment? {
        guard case .media(let reference) = block.kind else { return nil }
        let url = context.resolve(reference.source)
        switch reference.kind {
        case .image:
            // `MarkdownCore` knows files by their names, and nothing of web sites.
            if let video = url.flatMap(YouTubeVideo.init) {
                return YouTubeAttachment(video: video, alternativeText: reference.alternativeText, access: youTube)
            }
            return ImageAttachment(alternativeText: reference.alternativeText, url: url)
        case .video: return VideoAttachment(alternativeText: reference.alternativeText, url: url)
        }
    }

    func estimatedHeight(of block: Block, in theme: Theme, pageWidth: CGFloat) -> CGFloat {
        guard case .media(let reference) = block.kind else { return 0 }
        let isVideo = reference.kind == .video || URL(string: reference.source).flatMap(YouTubeVideo.init) != nil
        let pictureHeight = isVideo
            ? VideoAttachment.pictureSize(filling: pageWidth).height
            : EmbedAttachment.estimatedPictureHeight
        return FigureAttachment.estimatedHeight(
            alternativeText: reference.alternativeText, pictureHeight: pictureHeight, caption: captionEstimate(in: theme),
            theme: theme, pageWidth: pageWidth
        )
    }

    private func captionEstimate(in theme: Theme) -> TextHeightEstimate {
        if let caption, caption.theme === theme { return caption.estimate }
        let estimate = TextHeightEstimate(theme.figure.captionText)
        caption = (theme, estimate)
        return estimate
    }
}
