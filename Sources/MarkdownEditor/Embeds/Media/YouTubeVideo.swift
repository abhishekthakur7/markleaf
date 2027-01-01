import Foundation

/// A video on YouTube, as an address in a document names it.
struct YouTubeVideo: Equatable {
    let id: String
    /// The address as it was written, which may say where in the video to start.
    let pageURL: URL
    /// How many seconds into the video the address says to start.
    let start: Int?

    private static let hosts: Set<String> = [
        "youtube.com", "www.youtube.com", "m.youtube.com", "youtube-nocookie.com", "www.youtube-nocookie.com",
    ]
    /// These follow `/embed/` to name a playlist or a channel, and are as long as an id.
    private static let embeddedNonVideos: Set<String> = ["videoseries", "live_stream"]

    init?(_ url: URL) {
        guard let address = URLComponents(url: url, resolvingAgainstBaseURL: false),
              ["http", "https"].contains(address.scheme?.lowercased()), let host = address.host?.lowercased()
        else { return nil }
        let path = address.path.split(separator: "/").map(String.init)
        var named: String?
        if host == "youtu.be" {
            named = path.count == 1 ? path[0] : nil
        } else if Self.hosts.contains(host) {
            if path == ["watch"] {
                named = address.queryItems?.first { $0.name == "v" }?.value
            } else if path.count == 2, ["shorts", "embed", "live"].contains(path[0]),
                      !Self.embeddedNonVideos.contains(path[1]) {
                named = path[1]
            }
        }
        guard let named, named.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil else { return nil }
        id = named
        pageURL = url
        start = address.queryItems?.first { ["t", "start"].contains($0.name) }?.value.flatMap(Self.seconds)
    }

    /// Of a time written as `90`, `90s` or `1h2m3s`.
    private static func seconds(_ time: String) -> Int? {
        guard let match = time.wholeMatch(of: /(?:(\d{1,4})h)?(?:(\d{1,4})m)?(?:(\d{1,6})s?)?/) else { return nil }
        let seconds = [(match.1, 3600), (match.2, 60), (match.3, 1)].reduce(0) { sum, part in
            sum + part.1 * (part.0.flatMap { Int($0) } ?? 0)
        }
        return seconds > 0 ? seconds : nil
    }

    /// Best first. Not every video has the first, and the last has black bars above and below a
    /// picture of 16:9.
    var thumbnailURLs: [URL] {
        ["maxresdefault", "hqdefault"].compactMap { URL(string: "https://i.ytimg.com/vi/\(id)/\($0).jpg") }
    }
}
