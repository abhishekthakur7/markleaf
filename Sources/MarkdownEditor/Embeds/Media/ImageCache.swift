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

    /// Images are decoded no larger than they are shown, and never to more pixels than this, which
    /// makes it the most that one takes.
    private nonisolated static let maximumPixels: CGFloat = 1600 * 1600
    /// A layer cannot show more than this along a side.
    private nonisolated static let maximumPixelDimension: CGFloat = 16_384

    /// An image, and the state of the file it is of. It is as sharp as it can be wherever it is shown
    /// no wider than `sharpWidth` pixels.
    typealias Picture = (image: IOSurface, version: FileVersion, sharpWidth: CGFloat)

    private struct Entry {
        let image: IOSurface
        let sharpWidth: CGFloat
        var lastUse: Int
    }

    private struct Decoded: @unchecked Sendable {
        let image: IOSurface
        let sharpWidth: CGFloat
    }

    private var entries: [FileVersion: Entry] = [:]
    private var uses = 0
    /// Decoding holds the whole image at full size for a moment, so only one runs at a time on each
    /// volume. One that has stopped answering then holds up only what is on it.
    private var decoding: [dev_t: OneAtATime] = [:]

    /// The image of the file as it was then, if it is still in memory.
    func cachedImage(of version: FileVersion) -> IOSurface? {
        cachedPicture(of: version)?.image
    }

    func cachedPicture(of version: FileVersion) -> Picture? {
        guard let entry = entries[version] else { return nil }
        uses += 1
        entries[version]?.lastUse = uses
        return (entry.image, version, entry.sharpWidth)
    }

    /// Lets go of every image. Whatever shows one keeps it.
    func removeAll() {
        entries = [:]
    }

    /// The image in the file, sharp at `width` pixels, decoded if none that is in memory is. `nil` when
    /// it cannot be decoded or the file changed while it was, and when the task was cancelled before
    /// its turn to decode came.
    func image(
        at url: URL, sharpAt width: CGFloat,
        openedBy open: @escaping @Sendable (URL) -> CGImageSource? = { ImageFile.source(at: $0) }
    ) async -> Picture? {
        let volume = await FileRead.value(of: url) { $0.fileStatus?.st_dev ?? 0 }
        let queue = decoding[volume] ?? OneAtATime()
        decoding[volume] = queue
        return await queue.run {
            await picture(of: url, sharpAt: width) {
                await Task.detached(priority: .userInitiated) {
                    open(url).flatMap { Self.decoded($0, sharpAt: width) }
                }.value
            }
        }
    }

    /// As `image(at:sharpAt:)`, for a picture that `draw` makes of the file at the one size that it has,
    /// such as a frame of a video.
    func image(of url: URL, drawnBy draw: () async -> CGImage?) async -> Picture? {
        await picture(of: url, sharpAt: 0) {
            guard let drawn = await draw() else { return nil }
            return await Task.detached(priority: .userInitiated) {
                Self.surface(showing: drawn).map { Decoded(image: $0, sharpWidth: .infinity) }
            }.value
        }
    }

    /// Nothing is kept unless the file stayed in one state from before it was read until after.
    private func picture(of url: URL, sharpAt width: CGFloat, madeBy make: () async -> Decoded?) async -> Picture? {
        let version = await FileRead.value(of: url, FileVersion.init)
        if let cached = cachedPicture(of: version), cached.sharpWidth >= width {
            return cached
        }
        guard !Task.isCancelled, let made = await make(),
              await FileRead.value(of: url, FileVersion.init) == version
        else { return nil }
        keep(made, for: version)
        return (made.image, version, made.sharpWidth)
    }

    /// In place of a less sharp one of the file, if there is one.
    private func keep(_ decoded: Decoded, for key: FileVersion) {
        uses += 1
        entries[key] = Entry(image: decoded.image, sharpWidth: decoded.sharpWidth, lastUse: uses)
        trim()
    }

    private func trim() {
        var total = entries.values.reduce(0) { $0 + $1.image.allocationSize }
        while total > Self.byteLimit, let oldest = entries.min(by: { $0.value.lastUse < $1.value.lastUse }) {
            total -= oldest.value.image.allocationSize
            entries[oldest.key] = nil
        }
    }

    private nonisolated static func decoded(_ source: CGImageSource, sharpAt width: CGFloat) -> Decoded? {
        guard let natural = ImageFile.pixelSize(of: source) else { return nil }
        let size = decodingSize(of: natural, sharpAt: width)
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: size.longSide,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let surface = surface(showing: image)
        else { return nil }
        return Decoded(image: surface, sharpWidth: size.sharpWidth)
    }

    /// The long side to decode a picture to, and how wide it can then be shown.
    private nonisolated static func decodingSize(
        of natural: CGSize, sharpAt width: CGFloat
    ) -> (longSide: Int, sharpWidth: CGFloat) {
        let long = max(natural.width, natural.height)
        let short = min(natural.width, natural.height)
        // From the short side, so that rounding cannot take it past the limit.
        let shortSide = max((short * min(1, (maximumPixels / (long * short)).squareRoot())).rounded(.down), 1)
        let largest = min((shortSide * long / short).rounded(.down), maximumPixelDimension)
        let wanted = (long * width / natural.width).rounded(.up)
        return wanted < largest ? (Int(wanted), width) : (Int(largest), .infinity)
    }

    private nonisolated static func surface(showing image: CGImage) -> IOSurface? {
        guard let surface = IOSurface(properties: [
                  .width: image.width,
                  .height: image.height,
                  .bytesPerElement: 4,
                  .pixelFormat: kCVPixelFormatType_32BGRA,
              ])
        else { return nil }
        surface.lock(options: [], seed: nil)
        defer { surface.unlock(options: [], seed: nil) }
        func context(in colors: CGColorSpace) -> CGContext? {
            CGContext(
                data: surface.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: colors,
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            )
        }
        // No 8-bit context can be had in the extended-range spaces of floating-point pictures.
        let own = image.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil }
        guard let context = own.flatMap(context) ?? CGColorSpace(name: CGColorSpace.sRGB).flatMap(context) else {
            return nil
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        if let profile = context.colorSpace?.copyPropertyList() {
            IOSurfaceSetValue(surface, kIOSurfaceColorSpace, profile)
        }
        return surface
    }
}
