import Foundation

extension ImageCache {
    /// One state of a file: saving over it makes it another image, and so does anything else that
    /// changes what can be read from it, such as its permissions or its download from iCloud. That of a
    /// link is the state of what it leads to.
    struct FileVersion: Hashable {
        let url: URL
        private let status: Status?

        private struct Status: Hashable {
            let device: dev_t
            let file: ino_t
            let size: off_t
            let modified: [Int]
            /// Unlike `modified`, this cannot be set back by whoever replaces the file.
            let attributesModified: [Int]
            let isDataless: Bool
        }

        var isDataless: Bool { status?.isDataless == true }

        init(_ url: URL) {
            // A URL keeps what it has read of its file until the run loop next turns, and whatever
            // reads the file after this is to see it as it is now.
            var current = url
            current.removeAllCachedResourceValues()
            self.url = url
            status = url.fileStatus.map {
                Status(
                    device: $0.st_dev, file: $0.st_ino, size: $0.st_size,
                    modified: [$0.st_mtimespec.tv_sec, $0.st_mtimespec.tv_nsec],
                    attributesModified: [$0.st_ctimespec.tv_sec, $0.st_ctimespec.tv_nsec],
                    isDataless: $0.isDataless
                )
            }
        }
    }
}
