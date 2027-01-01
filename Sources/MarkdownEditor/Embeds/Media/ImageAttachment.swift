import AppKit

/// Shows an image file. The decoded image belongs to `ImageCache`.
final class ImageAttachment: FigureAttachment {
    private var naturalSize: CGSize?

    /// Only files on this Mac are read.
    private var file: URL? {
        url.flatMap { $0.isFileURL ? $0 : nil }
    }

    @MainActor override func makeHeldPicture(of url: URL) -> HeldPicture? {
        guard url.isFileURL else { return nil }
        return HeldPicture(url: url, load: ImageCache.shared.image(at:sharpAt:)) { [weak self] in
            self?.pictureIsMissing(in: $0)
        } onNewVersion: { [weak self] in
            self?.measure($0)
            self?.onChange?()
        }
    }

    @MainActor override func loadPicture() {
        measure(heldPicture?.noteVersion())
    }

    /// The frame has to be measured from the state of the file that the picture is taken from.
    @MainActor private func measure(_ version: ImageCache.FileVersion?) {
        naturalSize = file.flatMap(ImageFile.pixelSize)
        if naturalSize == nil || file.map(ImageCache.FileVersion.init) != version {
            pictureIsMissing(in: version)
        }
    }

    override func pictureSize(fitting width: CGFloat) -> CGSize {
        naturalSize?.fitted(toWidth: width) ?? .zero
    }

    @MainActor override func viewIsNear() {
        if naturalSize != nil {
            super.viewIsNear()
        }
    }
}
