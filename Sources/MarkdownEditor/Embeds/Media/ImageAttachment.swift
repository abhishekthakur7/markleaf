import AppKit

/// Shows an image file. The decoded image belongs to `ImageCache`.
final class ImageAttachment: FigureAttachment {
    private var naturalSize: CGSize?
    private var isReading = false
    private let patience: DispatchTimeInterval

    init(alternativeText: String, url: URL?, patience: DispatchTimeInterval = FileRead.patience) {
        self.patience = patience
        super.init(alternativeText: alternativeText, url: url)
    }

    /// Only files on this Mac are read.
    private var file: URL? {
        url.flatMap { $0.isFileURL ? $0 : nil }
    }

    @MainActor override func makeHeldPicture(of url: URL) -> HeldPicture? {
        guard url.isFileURL else { return nil }
        return HeldPicture(url: url, load: { await ImageCache.shared.image(at: $0, sharpAt: $1) }) { [weak self] in
            // One that is no longer on this Mac is asked for again.
            if $0.isDataless {
                self?.loadPicture()
            } else {
                self?.pictureIsMissing(in: $0)
            }
        } onNewVersion: { [weak self] _ in
            self?.loadPicture()
        }
    }

    @MainActor override func loadPicture() {
        guard let file else { return pictureIsMissing(in: nil) }
        guard !isReading else { return }
        isReading = true
        FileRead.start(of: file, patience: patience, ImageFile.reading) { [weak self] in
            self?.take($0)
        }
    }

    /// The frame is that of the state of the file that the picture is taken from.
    @MainActor private func take(_ reading: ImageFile.Reading) {
        isReading = false
        heldPicture?.note(reading.version)
        switch reading.content {
        case .picture(let size):
            naturalSize = size
            pictureIsMeasured()
        case .notDownloaded:
            naturalSize = nil
            pictureIsMissing(in: reading.version, isBeingDownloaded: true)
        case .unreadable:
            naturalSize = nil
            pictureIsMissing(in: reading.version)
        }
    }

    /// Until the size is known, a picture of no width, which has nothing loaded.
    override func pictureSize(fitting width: CGFloat) -> CGSize {
        naturalSize?.fitted(toWidth: width) ?? CGSize(width: 0, height: EmbedAttachment.estimatedPictureHeight)
    }
}
