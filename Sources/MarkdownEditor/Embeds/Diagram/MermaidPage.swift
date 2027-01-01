import WebKit

/// The web page that Mermaid draws in.
@MainActor
final class MermaidPage: NSObject, WKNavigationDelegate {
    private let webView: WKWebView
    private let onProcessTermination: () -> Void
    private var pendingLoad: CheckedContinuation<Void, any Error>?

    init(onProcessTermination: @escaping () -> Void) {
        self.onProcessTermination = onProcessTermination
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(WebAssets(), forURLScheme: WebAssets.scheme)
        // The view is never shown, and its size sets the size of the graphics surfaces the system
        // keeps for it. Rendering to PDF captures the whole diagram regardless.
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1600, height: 1200), configuration: configuration)
        // Keeps the PDF of a diagram from having a white background, so that the document's page shows
        // behind it. WebKit has no public way to ask for that on macOS.
        webView.setValue(false, forKey: "drawsBackground")
        super.init()
        webView.navigationDelegate = self
    }

    func load() async throws {
        let page = URLRequest(url: WebAssets.diagramPage)
        try await withCheckedThrowingContinuation { continuation in
            pendingLoad = continuation
            webView.load(page)
        }
    }

    func render(source: String, configuration: MermaidConfiguration) async throws -> Data {
        let result = try await webView.callAsyncJavaScript(
            "return await renderMermaid(source, JSON.parse(configuration))",
            arguments: ["source": source, "configuration": configuration.json],
            contentWorld: .page
        )
        guard let size = result as? [NSNumber], size.count == 2 else {
            throw CocoaError(.featureUnsupported)
        }
        let pdf = WKPDFConfiguration()
        pdf.rect = CGRect(x: 0, y: 0, width: size[0].doubleValue, height: size[1].doubleValue)
        return try await webView.pdf(configuration: pdf)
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
        finishLoad(with: CocoaError(.featureUnsupported))
        onProcessTermination()
    }

    private func finishLoad(with error: (any Error)?) {
        guard let continuation = pendingLoad else { return }
        pendingLoad = nil
        if let error {
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }
}

/// Serves the package's web files under a scheme of their own.
///
/// Mermaid is split into modules so that a diagram loads only the code for its own type, which is
/// most of what a web content process would otherwise hold. WebKit does not load modules from file URLs.
private final class WebAssets: NSObject, WKURLSchemeHandler {
    static let scheme = "markleaf"
    static let diagramPage = URL(string: "\(scheme)://web/diagram.html")!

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
                  headerFields: ["Content-Type": url.pathExtension == "html" ? "text/html" : "text/javascript"]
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
