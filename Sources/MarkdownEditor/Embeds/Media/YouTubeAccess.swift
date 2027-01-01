import AppKit

/// What showing a YouTube video needs from outside the app.
struct YouTubeAccess: Sendable {
    /// `nil` when there is nothing to be had at the address.
    var fetch: @Sendable (URL) async -> Data?
    var open: @MainActor @Sendable (URL) -> Void
    /// A view that plays the video in whatever frame it is given. It passes the links followed in it to
    /// `open`, and calls `onFailure` if the video cannot be played there, or not any further, saying
    /// whether it had started to play.
    var player: @MainActor @Sendable (
        YouTubeVideo, _ open: @escaping @MainActor (URL) -> Void,
        _ onFailure: @escaping @MainActor (_ hasPlayed: Bool) -> Void
    ) -> any PlayerView

    static let live = YouTubeAccess(
        fetch: { url in
            // YouTube sends a grey picture along with "not found".
            guard let (data, response) = try? await session.data(from: url),
                  (response as? HTTPURLResponse)?.statusCode == 200
            else { return nil }
            return data
        },
        open: { NSWorkspace.shared.open($0) },
        player: { YouTubePlayer(video: $0, open: $1, onFailure: $2) }
    )

    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()
}
