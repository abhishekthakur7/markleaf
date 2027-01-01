import Foundation
import ImageIO

/// Opens image files that hold all of their picture.
///
/// ImageIO decodes a PNG, JPEG or HEIC that was cut short, as by a copy that did not finish, as far as
/// it goes and calls it complete, so whether the file reaches the end that its format calls for is
/// looked into here. It refuses cut GIF, TIFF and WebP files by itself.
enum ImageFile {
    static func source(at url: URL) -> CGImageSource? {
        guard url.mayBeRead, !isCutShort(url) else { return nil }
        return CGImageSourceCreateWithURL(url as CFURL, nil)
    }

    /// As the picture is to be shown, which its orientation may turn on its side.
    static func pixelSize(at url: URL) -> CGSize? {
        source(at: url).flatMap(pixelSize)
    }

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
        // Nearly every whole file ends with the marker. Some have more after it, such as a short video.
        if try bytes(of: file, at: length - 2, count: 2) == endMarker { return false }
        try file.seek(toOffset: 0)
        let data = [UInt8](try file.readToEnd() ?? Data())
        var index = 2
        while index + 1 < data.count {
            let marker = data[index + 1]
            switch (data[index], marker) {
            case (0xFF, 0xD9):
                return false
            // Within the picture data these stand alone.
            case (0xFF, 0x00), (0xFF, 0x01), (0xFF, 0xD0...0xD7):
                index += 2
            // Any number of these may fill the room before a marker.
            case (0xFF, 0xFF):
                index += 1
            case (0xFF, _):
                // A segment is passed over whole, as it can hold a smaller picture with an end of its own.
                guard index + 3 < data.count else { return true }
                index += 2 + Int(number(data[(index + 2)...(index + 3)]))
            default:
                index += 1
            }
        }
        return true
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
