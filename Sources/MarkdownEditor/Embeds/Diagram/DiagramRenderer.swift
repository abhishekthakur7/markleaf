import AppKit
import CryptoKit

/// Renders diagram source to a vector image.
///
/// Diagram libraries need a browser engine, which is the most expensive thing this app can hold on to.
/// The web view therefore exists only while diagrams are being rendered and is released once the queue
/// has been idle for `idleTimeout`. Results are cached in memory and on disk by content, so a document
/// that has been seen before needs no web view at all.
@MainActor
final class DiagramRenderer {
    static let shared = DiagramRenderer(
        cacheDirectory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "MarkLeaf")
            .appendingPathComponent("diagrams")
    )

    private let idleTimeout: Duration = .seconds(1)
    private var activeRenders = 0

    private var page: MermaidPage?
    private let rendering = OneAtATime()
    private var teardown: Task<Void, Never>?
    private var inFlight: [String: Task<Data?, Never>] = [:]
    private let memoryCache = NSCache<NSString, NSPDFImageRep>()
    private let cacheDirectory: URL?

    /// Without a `cacheDirectory`, renderings are kept in memory only.
    init(cacheDirectory: URL?) {
        self.cacheDirectory = cacheDirectory
        if let cacheDirectory {
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        }
    }

    /// The drawing itself and not an `NSImage` of it, which keeps a bitmap for as long as it exists
    /// after each size it is drawn at.
    func mermaidImage(for source: String, configuration: MermaidConfiguration) async -> NSPDFImageRep? {
        let key = Self.cacheKey(source: source, configuration: configuration)
        if let cached = memoryCache.object(forKey: key as NSString) {
            return cached
        }
        let file = cacheDirectory?.appendingPathComponent(key).appendingPathExtension("pdf")
        if let file, let data = try? Data(contentsOf: file), let image = NSPDFImageRep(data: data) {
            memoryCache.setObject(image, forKey: key as NSString)
            return image
        }

        activeRenders += 1
        teardown?.cancel()
        let work = inFlight[key] ?? enqueue(key: key, source: source, configuration: configuration)
        let data = await work.value
        activeRenders -= 1
        if activeRenders == 0 {
            scheduleTeardown()
        }

        guard let data, let image = NSPDFImageRep(data: data) else { return nil }
        memoryCache.setObject(image, forKey: key as NSString)
        if let file {
            try? data.write(to: file, options: .atomic)
        }
        return image
    }

    private func enqueue(key: String, source: String, configuration: MermaidConfiguration) -> Task<Data?, Never> {
        let work = Task { [weak self] () -> Data? in
            guard let self else { return nil }
            let data = await rendering.run { await self.render(source: source, configuration: configuration) }
            inFlight[key] = nil
            return data
        }
        inFlight[key] = work
        return work
    }

    private func render(source: String, configuration: MermaidConfiguration) async -> Data? {
        do {
            if page == nil {
                let created = MermaidPage { [weak self] in self?.page = nil }
                try await created.load()
                page = created
            }
            return try await page?.render(source: source, configuration: configuration)
        } catch {
            return nil
        }
    }

    private func scheduleTeardown() {
        teardown = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: idleTimeout)
            if !Task.isCancelled, activeRenders == 0 {
                page = nil
            }
        }
    }

    private static func cacheKey(source: String, configuration: MermaidConfiguration) -> String {
        // "mermaid-11" stands for the bundled Mermaid. Change it whenever that is updated, or what the
        // old one drew goes on being served from disk.
        let digest = SHA256.hash(data: Data("mermaid-11|\(configuration.json)|\(source)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
