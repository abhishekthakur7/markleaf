import Foundation

extension ImageCache {
    /// One state of a file: saving over it makes it another image, and so does anything else that
    /// changes what can be read from it, such as its permissions.
    struct FileVersion: Hashable {
        let url: URL
        let modified: Date?
        let fileSize: Int?
        /// Unlike `modified`, this cannot be set back by whoever replaces the file.
        let attributesModified: Date?

        init(_ url: URL) {
            // A URL keeps the values it has read until the run loop next turns.
            var current = url
            current.removeAllCachedResourceValues()
            let values = try? current.resourceValues(forKeys: [
                .contentModificationDateKey, .attributeModificationDateKey, .fileSizeKey,
            ])
            self.url = url
            modified = values?.contentModificationDate
            fileSize = values?.fileSize
            attributesModified = values?.attributeModificationDate
        }
    }
}
