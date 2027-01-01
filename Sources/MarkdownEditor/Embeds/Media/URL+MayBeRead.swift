import Foundation

extension URL {
    /// A document can name any path, and reading a pipe or a device can wait for ever, so of local
    /// paths only ordinary files are opened.
    var mayBeRead: Bool {
        guard isFileURL else { return true }
        return fileStatus.map { $0.st_mode & S_IFMT == S_IFREG } ?? false
    }

    /// Of what a local path leads to, as `stat` follows links and opens nothing. `nil` when there is
    /// nothing there, as at a link whose target is missing.
    var fileStatus: stat? {
        guard isFileURL else { return nil }
        var info = stat()
        let isFound = withUnsafeFileSystemRepresentation { path in
            path.map { stat($0, &info) == 0 } ?? false
        }
        return isFound ? info : nil
    }
}

extension stat {
    /// The content is elsewhere, as with a file in iCloud Drive that has not been downloaded, and
    /// reading it waits until it has been fetched.
    var isDataless: Bool { st_flags & UInt32(SF_DATALESS) != 0 }
}
