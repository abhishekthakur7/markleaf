import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import IOSurface

/// Decoded images, shared by everything that shows them and held to a memory limit.
///
/// A decoded image takes megabytes where its file takes kilobytes, so a document must hold neither
/// one for every place a file is referenced nor those it has scrolled past. Whatever shows an image
/// keeps it only while it is on screen. This keeps the most recently used ones beyond that, so that
/// scrolling back a little shows them at once.
///
/// An image is a surface because a layer shows a surface as it is. Given a `CGImage`, Core
/// Animation makes two more copies of it and keeps them for as long as the image exists.
@MainActor
final class ImageCache {
    static let shared = ImageCache()

    /// The most the kept images may take, in bytes.
    private static let byteLimit = 32 * 1024 * 1024

    /// Images are decoded no larger than they are ever displayed.
    private nonisolated static let maximumPixelDimension = 1600

    /// An image, and the state of the file it is of.
    typealias Picture = (image: IOSurface, version: FileVersion)

    private struct Entry {
        let image: IOSurface
        var lastUse: Int
    }

    private struct Decoded: @unchecked Sendable {
        let image: IOSurface
    }

    private var entries: [FileVersion: Entry] = [:]
    private var uses = 0
    /// Decoding holds the whole image at full size for a moment, so only one runs at a time.
    private let decoding = OneAtATime()

    /// The image of the file as it was then, if it is still in memory.
    func cachedImage(of version: FileVersion) -> IOSurface? {
        guard let entry = entries[version] else { return nil }
        uses += 1
        entries[version]?.lastUse = uses
        return entry.image
    }

    /// Lets go of every image. Whatever shows one keeps it.
    func removeAll() {
        entries = [:]
    }

    /// The image in the file, decoded if it is not in memory. `nil` when it cannot be decoded or the
    /// file changed while it was, and when the task was cancelled before its turn to decode came.
    func image(at url: URL) async -> Picture? {
        await decoding.run {
            await picture(of: url) {
                await Task.detached(priority: .userInitiated) {
                    Self.decoded(url)
                }.value
            }
        }
    }

    /// As `image(at:)`, for a picture that `draw` makes of the file, such as a frame of a video.
    func image(of url: URL, drawnBy draw: () async -> CGImage?) async -> Picture? {
        await picture(of: url) {
            guard let drawn = await draw() else { return nil }
            return await Task.detached(priority: .userInitiated) {
                Self.surface(showing: drawn).map(Decoded.init)
            }.value
        }
    }

    /// Nothing is kept unless the file stayed in one state from before it was read until after.
    private func picture(of url: URL, madeBy make: () async -> Decoded?) async -> Picture? {
        let version = FileVersion(url)
        if let cached = cachedImage(of: version) {
            return (cached, version)
        }
        guard !Task.isCancelled, let image = await make()?.image, FileVersion(url) == version else { return nil }
        keep(image, for: version)
        return (image, version)
    }

    private func keep(_ image: IOSurface, for key: FileVersion) {
        uses += 1
        entries[key] = Entry(image: image, lastUse: uses)
        trim()
    }

    private func trim() {
        var total = entries.values.reduce(0) { $0 + $1.image.allocationSize }
        while total > Self.byteLimit, let oldest = entries.min(by: { $0.value.lastUse < $1.value.lastUse }) {
            total -= oldest.value.image.allocationSize
            entries[oldest.key] = nil
        }
    }

    private nonisolated static func decoded(_ url: URL) -> Decoded? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelDimension,
        ]
        guard let source = ImageFile.source(at: url),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let surface = surface(showing: image)
        else { return nil }
        return Decoded(image: surface)
    }

    private nonisolated static func surface(showing image: CGImage) -> IOSurface? {
        let colors = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
            ?? CGColorSpace(name: CGColorSpace.sRGB)
        guard let colors,
              let surface = IOSurface(properties: [
                  .width: image.width,
                  .height: image.height,
                  .bytesPerElement: 4,
                  .pixelFormat: kCVPixelFormatType_32BGRA,
              ])
        else { return nil }
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        guard let context = CGContext(
            data: surface.baseAddress, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: colors,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        ) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if let profile = colors.copyPropertyList() {
            IOSurfaceSetValue(surface, kIOSurfaceColorSpace, profile)
        }
        return surface
    }
}
