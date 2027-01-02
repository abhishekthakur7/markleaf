import CryptoKit
import Foundation

/// A text file, and what was in it when it was last read or written here.
struct DocumentFile: Equatable, Sendable {
    /// What a save overrides only if the reader agrees to it.
    struct Hazards: OptionSet, Sendable {
        let rawValue: Int
        static let changedOutside = Self(rawValue: 1 << 0)
        static let readOnly = Self(rawValue: 1 << 1)
    }

    /// A path, and a hold on the file there that still leads to it once it is moved or renamed.
    struct Location: Equatable, Sendable {
        let url: URL
        private let reference: NSURL?

        init(_ url: URL) {
            self.url = url
            // A URL keeps what it has read of its file, which may be one since replaced.
            var fresh = url
            fresh.removeAllCachedResourceValues()
            reference = CFURLCreateFileReferenceURL(nil, fresh as CFURL, nil)?.takeRetainedValue()
        }

        /// The location as it is now. Its url is another only if the file was moved or renamed, and
        /// not to the Trash. Something else put at the path is held from then on.
        var current: Location {
            reference?.removeAllCachedResourceValues()
            let found = reference?.filePathURL
            var here = stat()
            if lstat(url.path, &here) == 0 {
                // A change of case alone leaves the old spelling leading to the file.
                let isRespelled = found.map {
                    let (new, old) = ($0.lastPathComponent, url.lastPathComponent)
                    return new != old && new.caseInsensitiveCompare(old) == .orderedSame
                        && DocumentFile.isSameFile($0, url)
                } ?? false
                // A folder in the file's place is not to be followed about.
                if !isRespelled { return here.st_mode & S_IFMT == S_IFDIR ? self : Location(url) }
            }
            guard let found, !Self.isInTrash(found) else { return self }
            // Under the folder as it was written, for a file that is still in it.
            let folder = url.deletingLastPathComponent()
            return Location(
                DocumentFile.isSameFile(found.deletingLastPathComponent(), folder)
                    ? folder.appendingPathComponent(found.lastPathComponent) : found.standardizedFileURL
            )
        }

        private static func isInTrash(_ url: URL) -> Bool {
            var relationship = FileManager.URLRelationship.other
            try? FileManager.default.getRelationship(&relationship, of: .trashDirectory, in: [], toItemAt: url)
            return relationship != .other
        }
    }

    var location: Location
    /// The byte order mark the file was read with, or nothing. It is not part of the text, and goes
    /// back in front of it in the file.
    private let byteOrderMark: String
    private var digest: SHA256.Digest

    var url: URL { location.url }
    var name: String { url.lastPathComponent }

    /// What is not text, a directory such as a file package included, throws
    /// `fileReadInapplicableStringEncoding`.
    static func read(_ url: URL) throws -> (file: Self, text: String) {
        let notText = CocoaError(.fileReadInapplicableStringEncoding, userInfo: [
            NSURLErrorKey: url,
            NSStringEncodingErrorKey: String.Encoding.utf8.rawValue,
        ])
        if let status = status(of: url), status.st_mode & S_IFMT == S_IFDIR { throw notText }
        // Mapped, so that a large file which is not text is not all loaded to find that out.
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let byteOrderMark = data.starts(with: "\u{FEFF}".utf8) ? "\u{FEFF}" : ""
        guard let text = String(validating: data.dropFirst(byteOrderMark.utf8.count), as: UTF8.self) else { throw notText }
        return (Self(location: Location(url), byteOrderMark: byteOrderMark, digest: SHA256.hash(data: data)), text)
    }

    /// Whether this is the file `earlier` is of, by whatever path, and holds what `earlier` last did.
    func isUnchanged(since earlier: Self) -> Bool {
        digest == earlier.digest && Self.isSameFile(url, earlier.url)
    }

    /// Whether two paths lead to one file. Where one of them leads nowhere, they are compared as written.
    static func isSameFile(_ first: URL, _ second: URL) -> Bool {
        guard let one = status(of: first), let other = status(of: second) else { return first.path == second.path }
        return (one.st_dev, one.st_ino) == (other.st_dev, other.st_ino)
    }

    /// Whether `text` is what was in the file when it was last read or written here.
    func holds(_ text: String) -> Bool {
        SHA256.hash(data: Data((byteOrderMark + text).utf8)) == digest
    }

    /// None where the save is refused whatever the reader agreed to.
    var hazards: Hazards {
        guard let target = try? Self.followingLinks(from: url), refusal(toWrite: target) == nil else { return [] }
        var hazards: Hazards = isChangedOutside ? .changedOutside : []
        if Self.isDenied(target) { hazards.insert(.readOnly) }
        return hazards
    }

    /// Whether something else has put other contents there since. A file that is gone has none.
    private var isChangedOutside: Bool {
        (try? Data(contentsOf: url)).map { SHA256.hash(data: $0) != digest } ?? false
    }

    /// Never leaves a partly written file. Saving over outside changes is for the caller to settle
    /// first; a read-only file is written only if `accepted` says so, and stays read-only.
    mutating func write(_ text: String, accepting accepted: Hazards = []) throws {
        let target = try Self.followingLinks(from: url)
        if let refusal = refusal(toWrite: target) { throw refusal }
        let contents = byteOrderMark + text
        if FileManager.default.fileExists(atPath: target.path) {
            try Self.replace(target, with: contents, evenIfReadOnly: accepted.contains(.readOnly))
        } else {
            try contents.write(to: target, atomically: true, encoding: .utf8)
        }
        digest = SHA256.hash(data: Data(contents.utf8))
        // A save puts a new file in the old one's place.
        location = Location(url)
    }

    private func refusal(toWrite target: URL) -> CocoaError? {
        let locks = UInt32(UF_IMMUTABLE | SF_IMMUTABLE | UF_APPEND | SF_APPEND)
        let status = Self.status(of: target)
        if let status, status.st_flags & locks != 0 {
            return CocoaError(.fileWriteNoPermission, userInfo: [
                NSURLErrorKey: target,
                NSLocalizedDescriptionKey: "The file “\(name)” is locked. Unlock it in the Finder to save your changes.",
            ])
        }
        // Permissions can be lifted only by their owner.
        if Self.isDenied(target.deletingLastPathComponent()) || Self.isDenied(target) && status?.st_uid != getuid() {
            return CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: target.path])
        }
        // What cannot be read may hold someone else's changes, or be a folder put in the file's place.
        if status != nil, (try? Data(contentsOf: target, options: .mappedIfSafe)) == nil {
            return CocoaError(.fileWriteNoPermission, userInfo: [
                NSURLErrorKey: target,
                NSLocalizedDescriptionKey: "The file “\(name)” can’t be read, so it can’t be checked for changes made by another application. Make it readable to save your changes.",
            ])
        }
        return nil
    }

    /// The new contents are written aside and swapped in, taking over the old file's extended
    /// attributes, creation date, permissions, access list and the flags its owner can set.
    private static func replace(_ target: URL, with contents: String, evenIfReadOnly: Bool) throws {
        let isReadOnly = isDenied(target)
        guard !isReadOnly || evenIfReadOnly else {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: target.path])
        }
        let files = FileManager.default
        let folder = try files.url(
            for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true
        )
        defer { try? files.removeItem(at: folder) }
        let replacement = folder.appendingPathComponent(target.lastPathComponent)
        try contents.write(to: replacement, atomically: true, encoding: .utf8)
        // A read-only file cannot be replaced, so it is writable for as long as that takes.
        let mode = isReadOnly ? status(of: target).map { $0.st_mode & ~S_IFMT } : nil
        if let mode, chmod(target.path, mode | S_IWUSR) != 0 {
            throw CocoaError(.fileWriteNoPermission, userInfo: [NSFilePathErrorKey: target.path])
        }
        defer { _ = mode.map { chmod(target.path, $0) } }
        // The swap drops these. The locking flags never get this far, and the rest are the system's.
        let flags = (status(of: target)?.st_flags ?? 0) & UInt32(UF_HIDDEN | UF_NODUMP)
        _ = try files.replaceItemAt(target, withItemAt: replacement)
        if flags != 0, let new = status(of: target) {
            _ = chflags(target.path, new.st_flags | flags)
        }
    }

    private static func status(of url: URL) -> stat? {
        var status = stat()
        return stat(url.path, &status) == 0 ? status : nil
    }

    /// Whether permissions forbid writing. A locked file and a read-only volume answer otherwise.
    private static func isDenied(_ url: URL) -> Bool {
        access(url.path, W_OK) != 0 && errno == EACCES
    }

    /// A safe save replaces whatever is at its path, a symbolic link included, so it has to be
    /// given the file the links lead to, which need not exist. `..` is left for the file system to
    /// resolve, since taking it out of the text goes wrong after a linked folder.
    private static func followingLinks(from url: URL) throws -> URL {
        var path = url.path
        for _ in 0..<MAXSYMLINKS {
            guard let next = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else {
                return URL(fileURLWithPath: path)
            }
            path = next.hasPrefix("/") ? next : (path as NSString).deletingLastPathComponent + "/" + next
        }
        throw CocoaError(.fileWriteUnknown, userInfo: [
            NSURLErrorKey: url,
            NSUnderlyingErrorKey: POSIXError(.ELOOP),
        ])
    }
}
