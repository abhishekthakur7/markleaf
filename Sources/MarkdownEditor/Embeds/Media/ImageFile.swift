import Foundation
import ImageIO

/// Opens image files that hold all of their picture.
///
/// ImageIO decodes a PNG, JPEG or HEIC that was cut short, as by a copy that did not finish, as far as
/// it goes and calls it complete, so whether the file reaches the end that its format calls for is
/// looked into here. It refuses cut GIF, TIFF and WebP files by itself.
enum ImageFile {
    /// What is to be had of a file, and the state it was in.
    struct Reading: Sendable {
        enum Content {
            case picture(CGSize)
            case notDownloaded
            case unreadable
        }

        let version: ImageCache.FileVersion
        let content: Content
    }

    /// The most of a file that is looked through for the end of its picture. One that goes on past it
    /// is taken to be whole.
    private static let searchLimit = 16 * 1024 * 1024

    /// A file that has not been downloaded is not read, only asked for.
    static func reading(of url: URL) -> Reading {
        let version = ImageCache.FileVersion(url)
        if version.isDataless {
            download(url)
            return Reading(version: version, content: .notDownloaded)
        }
        guard let size = source(at: url).flatMap(pixelSize), ImageCache.FileVersion(url) == version else {
            return Reading(version: version, content: .unreadable)
        }
        return Reading(version: version, content: .picture(size))
    }

    static func source(at url: URL) -> CGImageSource? {
        guard url.mayBeRead, url.fileStatus?.isDataless != true, !isCutShort(url) else { return nil }
        return CGImageSourceCreateWithURL(url as CFURL, nil)
    }

    /// As the picture is to be shown, which its orientation may turn on its side.
    static func pixelSize(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? CGFloat,
              let height = properties[kCGImagePropertyPixelHeight] as? CGFloat,
              width > 0, height > 0
        else { return nil }
        // Those from 5 on lie on their side.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return orientation < 5 ? CGSize(width: width, height: height) : CGSize(width: height, height: width)
    }

    private static func download(_ url: URL) {
        let file = url.resolvingSymlinksInPath()
        do {
            try FileManager.default.startDownloadingUbiquitousItem(at: file)
        } catch {
            // Kept by another service than iCloud, which fetches it for whoever reads it.
            DispatchQueue.global(qos: .utility).async {
                _ = try? FileHandle(forReadingFrom: file).read(upToCount: 1)
            }
        }
    }

    /// Reads rather than maps the file, as one being written over can be shortened under a mapping.
    private static func isCutShort(_ url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? file.close() }
        do {
            let head = try bytes(of: file, at: 0, count: 8)
            if head == [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A] {
                return try isCutShortPNG(file)
            }
            if head.starts(with: [0xFF, 0xD8, 0xFF]) {
                return try isCutShortJPEG(file)
            }
            if head.dropFirst(4).elementsEqual("ftyp".utf8) {
                return try isCutShortHEIF(file)
            }
            return false
        } catch {
            return false
        }
    }

    private static func isCutShortPNG(_ file: FileHandle) throws -> Bool {
        let length = try file.seekToEnd()
        var offset: UInt64 = 8
        while true {
            let chunk = try bytes(of: file, at: offset, count: 8)
            guard chunk.count == 8 else { return true }
            // Its length and name, the data, and a checksum.
            let next = offset + 12 + number(chunk[0..<4])
            guard next <= length else { return true }
            if chunk[4...].elementsEqual("IEND".utf8) { return false }
            offset = next
        }
    }

    private static func isCutShortJPEG(_ file: FileHandle) throws -> Bool {
        let endMarker: [UInt8] = [0xFF, 0xD9]
        let length = try file.seekToEnd()
        // It can have been emptied since its start was read.
        guard length >= 2 else { return true }
        // Nearly every whole file ends with the marker. Some have more after it, such as a short video.
        if try bytes(of: file, at: length - 2, count: 2) == endMarker { return false }
        var offset: UInt64 = 2
        var searched = 0
        while searched < searchLimit {
            let piece = try bytes(of: file, at: offset, count: 1 << 16)
            var index = 0
            markers: while index + 1 < piece.count {
                guard piece[index] == 0xFF else {
                    index = piece[index...].firstIndex(of: 0xFF) ?? piece.count
                    continue
                }
                switch piece[index + 1] {
                case 0xD9:
                    return false
                // Within the picture data these stand alone.
                case 0x00, 0x01, 0xD0...0xD7:
                    index += 2
                // Any number of these may fill the room before a marker.
                case 0xFF:
                    index += 1
                default:
                    // A segment is passed over whole, as it can hold a smaller picture with an end of its own.
                    guard index + 3 < piece.count else { break markers }
                    index += 2 + Int(number(piece[(index + 2)...(index + 3)]))
                }
            }
            // Only at the end of the file is there nothing to move on by.
            guard index > 0 else { return true }
            offset += UInt64(index)
            searched += min(index, piece.count)
        }
        return false
    }

    /// A HEIC or AVIF file is a row of boxes, and the picture is in the one named `mdat`.
    private static func isCutShortHEIF(_ file: FileHandle) throws -> Bool {
        let length = try file.seekToEnd()
        var offset: UInt64 = 0
        while offset < length {
            let box = try bytes(of: file, at: offset, count: 16)
            guard box.count >= 8 else { return false }
            var size = number(box[0..<4])
            // 1 says that the size follows the name, and 0 that the box takes the rest of the file.
            if size == 1, box.count == 16 {
                size = number(box[8..<16])
            }
            guard size >= 8 else { return false }
            if size > length - offset { return true }
            if box[4..<8].elementsEqual("mdat".utf8) { return false }
            offset += size
        }
        return false
    }

    private static func bytes(of file: FileHandle, at offset: UInt64, count: Int) throws -> [UInt8] {
        try file.seek(toOffset: offset)
        return [UInt8](try file.read(upToCount: count) ?? Data())
    }

    private static func number(_ bigEndian: ArraySlice<UInt8>) -> UInt64 {
        bigEndian.reduce(0) { $0 << 8 | UInt64($1) }
    }
}
