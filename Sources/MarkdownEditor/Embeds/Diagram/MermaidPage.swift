import WebKit

/// The web page that Mermaid draws in.
///
/// A diagram comes from whoever wrote the document and can name addresses to load, so the page is cut
/// off from everything but the app's own files.
@MainActor
final class MermaidPage: NSObject, WKNavigationDelegate, DiagramPage {
    private var webView: WKWebView?
    private var pendingLoad: Reply<Void>?
    /// Fails whatever the page is being waited for.
    private var abandon: () -> Void = {}

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(WebAssets(), forURLScheme: WebAssets.scheme)
        // The view is never shown, and its size sets the size of the graphics surfaces the system
        // keeps for it. Rendering to PDF captures the whole diagram regardless.
        let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1600, height: 1200), configuration: configuration)
        // Keeps the PDF of a diagram from having a white background, so that the document's page shows
        // behind it. WebKit has no public way to ask for that on macOS.
        webView.setValue(false, forKey: "drawsBackground")
        self.webView = webView
        super.init()
        webView.navigationDelegate = self
    }

    func load() async throws {
        try await answer { (_, reply: Reply<Void>) in
            pendingLoad = reply
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "diagram",
                encodedContentRuleList: Self.contentRules
            ) { [weak self] rules, error in
                guard let webView = self?.webView else { return }
                if let error {
                    reply.send(.failure(error))
                    return
                }
                if let rules {
                    webView.configuration.userContentController.add(rules)
                }
                webView.load(URLRequest(url: WebAssets.diagramPage))
            }
        }
    }

    func render(source: String, configuration: MermaidConfiguration) async throws -> Data? {
        let size: [Double]? = try await answer { webView, reply in
            webView.callAsyncJavaScript(
                "return await renderMermaid(source, JSON.parse(configuration))",
                arguments: ["source": source, "configuration": configuration.json],
                in: nil,
                in: .page
            ) { result in
                reply.send(result.flatMap { value in
                    if value is NSNull {
                        return .success(nil)
                    }
                    guard let size = value as? [NSNumber], size.count == 2 else {
                        return .failure(CocoaError(.featureUnsupported))
                    }
                    return .success(size.map(\.doubleValue))
                })
            }
        }
        guard let size else { return nil }
        let pdf = WKPDFConfiguration()
        pdf.rect = CGRect(x: 0, y: 0, width: size[0], height: size[1])
        return try await answer { webView, reply in
            webView.createPDF(configuration: pdf) { reply.send($0) }
        }
    }

    /// Lets go of the web view, and with it of its process, however busy that is.
    func close() {
        webView?.navigationDelegate = nil
        webView = nil
        abandon()
    }

    /// Waits for WebKit to answer what `ask` asks of it, or for the page to be closed.
    private func answer<Value: Sendable>(_ ask: (WKWebView, Reply<Value>) -> Void) async throws -> Value {
        guard let webView else { throw CocoaError(.userCancelled) }
        return try await withCheckedThrowingContinuation { continuation in
            let reply = Reply(continuation)
            abandon = { reply.send(.failure(CocoaError(.userCancelled))) }
            ask(webView, reply)
        }
    }

    /// Without a policy, WebKit hands an address of a scheme it does not know to whichever app opens
    /// it, which neither the content rules nor the page's own policy prevents.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        let isFirstLoad = pendingLoad != nil && action.request.url == WebAssets.diagramPage
        return isFirstLoad && action.targetFrame?.isMainFrame == true ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        finishLoad(with: nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) {
        finishLoad(with: error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        finishLoad(with: error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        close()
    }

    /// Holds for every load the view makes, including any that the page's policy does not govern.
    private static let contentRules = """
        [{"trigger": {"url-filter": ".*"}, "action": {"type": "block"}},
         {"trigger": {"url-filter": "^\(WebAssets.scheme):"}, "action": {"type": "ignore-previous-rules"}},
         {"trigger": {"url-filter": "^data:"}, "action": {"type": "ignore-previous-rules"}}]
        """

    private func finishLoad(with error: (any Error)?) {
        pendingLoad?.send(error.map { .failure($0) } ?? .success(()))
        pendingLoad = nil
    }
}

/// A continuation that is answered from more than one place, and takes only the first answer.
@MainActor
private final class Reply<Value: Sendable> {
    private var continuation: CheckedContinuation<Value, any Error>?

    init(_ continuation: CheckedContinuation<Value, any Error>) {
        self.continuation = continuation
    }

    func send(_ result: Result<Value, any Error>) {
        continuation?.resume(with: result)
        continuation = nil
    }
}

/// Serves the package's web files under a scheme of their own.
///
/// Mermaid is split into modules so that a diagram loads only the code for its own type, which is
/// most of what a web content process would otherwise hold. WebKit does not load modules from file URLs.
private final class WebAssets: NSObject, WKURLSchemeHandler {
    static let scheme = "markleaf"
    static let diagramPage = URL(string: "\(scheme)://web/diagram.html")!

    /// Sent with the response, where nothing in the page can loosen it. It lets no script run but the
    /// app's own, and script could reach the network by ways the content rules do not see, as WebRTC.
    private static let contentSecurityPolicy = [
        "default-src 'none'",
        "script-src \(scheme):",
        "style-src 'unsafe-inline'",
        "img-src data:",
        "base-uri 'none'",
        "form-action 'none'",
    ].joined(separator: "; ")

    /// The package's resource bundle sits in `Contents/Resources` of the app, where Scripts/build.sh
    /// puts it, and next to the executable when run straight from the build directory. The
    /// `Bundle.module` that SwiftPM's native build system generates looks only at the top of the app
    /// and in the build directory it was made in, so the app's resources are searched first.
    private static let webDirectory: URL = {
        let name = "Web"
        let candidates = (try? FileManager.default.contentsOfDirectory(
            at: Bundle.main.resourceURL ?? Bundle.main.bundleURL,
            includingPropertiesForKeys: nil
        )) ?? []
        for candidate in candidates where candidate.pathExtension == "bundle" {
            guard let directory = Bundle(url: candidate)?.resourceURL?.appendingPathComponent(name) else { continue }
            if FileManager.default.fileExists(atPath: directory.appendingPathComponent("diagram.html").path) {
                return directory
            }
        }
        return Bundle.module.resourceURL!.appendingPathComponent(name)
    }()

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let directory = Self.webDirectory.standardizedFileURL
        guard let url = task.request.url,
              case let file = directory.appendingPathComponent(url.path).standardizedFileURL,
              file.path.hasPrefix(directory.path + "/"),
              let data = try? Data(contentsOf: file),
              let response = HTTPURLResponse(
                  url: url,
                  statusCode: 200,
                  httpVersion: nil,
                  headerFields: [
                      "Content-Type": url.pathExtension == "html" ? "text/html" : "text/javascript",
                      "Content-Security-Policy": Self.contentSecurityPolicy,
                  ]
              )
        else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
