import Foundation

struct EmbedContext {
    var baseURL: URL?

    /// Any other scheme is read as the start of a file name, which may well hold a colon.
    private static let urlSchemes: Set<String> = ["file", "http", "https", "data"]

    /// As in a browser, a `?` or `#` ends the path of a reference, and one that belongs to a file name
    /// is written percent-encoded.
    func resolve(_ source: String) -> URL? {
        if let url = URL(string: source), let scheme = url.scheme, Self.urlSchemes.contains(scheme.lowercased()) {
            return url
        }
        let reference = String(source.prefix { $0 != "?" && $0 != "#" })
        guard !reference.isEmpty else { return nil }
        let path = reference.removingPercentEncoding ?? reference
        if path.hasPrefix("/") {
            return URL(fileURLWithPath: path, isDirectory: false)
        }
        // Left to find out, both of these would ask the file system whether the path is a folder.
        return baseURL?.appending(path: path, directoryHint: .notDirectory)
    }
}
