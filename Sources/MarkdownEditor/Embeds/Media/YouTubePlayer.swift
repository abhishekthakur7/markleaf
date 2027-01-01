import WebKit

/// YouTube's embedded player, in a web view that exists only while the video plays and keeps nothing on
/// disk.
final class YouTubePlayer: NSView, PlayerView {
    /// YouTube refuses to play for an app that does not say who it is in the `Referer`, which is to be
    /// this: `https://` and the app's identifier. Nothing is fetched from it.
    /// https://developers.google.com/youtube/terms/required-minimum-functionality
    private static let identity = "https://app.markleaf.markleaf"

    private let webView: WKWebView
    private let spinner = NSProgressIndicator()
    private let open: @MainActor (URL) -> Void
    private var onFailure: (@MainActor (_ hasPlayed: Bool) -> Void)?
    private var hasPlayed = false

    init(
        video: YouTubeVideo, open: @escaping @MainActor (URL) -> Void,
        onFailure: @escaping @MainActor (_ hasPlayed: Bool) -> Void
    ) {
        self.open = open
        self.onFailure = onFailure
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        // The click that asks for the video is outside the web view, which would not count it.
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isElementFullscreenEnabled = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        webView = WKWebView(frame: .zero, configuration: configuration)
        super.init(frame: .zero)

        configuration.userContentController.add(Messages { [weak self] in self?.receive($0) }, name: "player")
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.autoresizingMask = [.width, .height]
        // Until the player is ready, the picture under this view is what there is to see.
        webView.alphaValue = 0
        addSubview(webView)

        spinner.style = .spinning
        spinner.appearance = NSAppearance(named: .darkAqua)
        spinner.sizeToFit()
        spinner.startAnimation(nil)
        addSubview(spinner)

        webView.loadHTMLString(Self.page(for: video), baseURL: URL(string: Self.identity))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func layout() {
        super.layout()
        spinner.setFrameOrigin(NSPoint(
            x: (bounds.width - spinner.frame.width) / 2,
            y: (bounds.height - spinner.frame.height) / 2
        ))
    }

    func end() {
        onFailure = nil
        webView.navigationDelegate = nil
        webView.uiDelegate = nil
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.pauseAllMediaPlayback()
        // Full screen has the web view in a window of its own, which it has to be brought back from.
        webView.closeAllMediaPresentations { [webView] in withExtendedLifetime(webView) {} }
    }

    private func receive(_ message: Any) {
        switch message as? String {
        case "ready":
            webView.alphaValue = 1
            spinner.removeFromSuperview()
        case "playing":
            hasPlayed = true
        default:
            onFailure?(hasPlayed)
        }
    }

    private static func page(for video: YouTubeVideo) -> String {
        var source = "https://www.youtube-nocookie.com/embed/\(video.id)?autoplay=1&amp;enablejsapi=1"
            + "&amp;origin=\(identity)"
        if let start = video.start {
            source += "&amp;start=\(start)"
        }
        return """
        <!DOCTYPE html>
        <meta name="referrer" content="strict-origin-when-cross-origin">
        <style>html, body, iframe { margin: 0; border: 0; width: 100%; height: 100%; overflow: hidden }</style>
        <iframe id="player" src="\(source)" referrerpolicy="strict-origin-when-cross-origin"
            allow="autoplay; encrypted-media; fullscreen; picture-in-picture" allowfullscreen></iframe>
        <script>
        const post = message => window.webkit.messageHandlers.player.postMessage(message);
        const deadline = setTimeout(post, 20000, "timeout");
        let player;
        function onYouTubeIframeAPIReady() {
            player = new YT.Player("player", { events: {
                onReady: () => { clearTimeout(deadline); post("ready"); },
                onStateChange: event => { if (event.data === YT.PlayerState.PLAYING) post("playing"); },
                onError: event => post(event.data)
            } });
        }
        </script>
        <script src="https://www.youtube.com/iframe_api" onerror="post('unreachable')"></script>
        """
    }
}

extension YouTubePlayer: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        // One for a new window goes on to be asked for below.
        guard let frame = action.targetFrame, let url = action.request.url else { return .allow }
        if action.navigationType == .linkActivated {
            follow(url)
            return .cancel
        }
        // The player has frames within frames of its own. Nothing else is to take the place of the page.
        return !frame.isMainFrame || url.host() == URL(string: Self.identity)?.host() ? .allow : .cancel
    }

    func webView(
        _ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
        for action: WKNavigationAction, windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = action.request.url {
            follow(url)
        }
        return nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        onFailure?(hasPlayed)
    }

    private func follow(_ url: URL) {
        if ["http", "https"].contains(url.scheme?.lowercased()) {
            open(url)
        }
    }
}

/// The web view's configuration holds on to what it sends messages to, which therefore must not be the
/// view that holds the web view.
private final class Messages: NSObject, WKScriptMessageHandler {
    private let receive: @MainActor (Any) -> Void

    init(receive: @escaping @MainActor (Any) -> Void) {
        self.receive = receive
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        receive(message.body)
    }
}
