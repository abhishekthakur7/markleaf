import AppKit
import CryptoKit

enum DiagramRendering<Picture> {
    case drawn(Picture)
    /// The source cannot be drawn, and asking again would give the same.
    case undrawable
    /// The renderer got no answer this time, and may another.
    case failed
}

extension DiagramRendering: Sendable where Picture: Sendable {}

/// What the renderer needs of the web page it draws in.
@MainActor
protocol DiagramPage: AnyObject {
    func load() async throws
    /// The diagram as a PDF, or `nil` when the source cannot be drawn.
    func render(source: String, configuration: MermaidConfiguration) async throws -> Data?
    /// Gives the page up for good, which makes a `load` or `render` that is under way throw.
    func close()
}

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

    /// The longest that loading the page, or drawing one diagram, may take. A load takes under half a
    /// second and most diagrams a tenth of one. The largest flowchart Mermaid accepts, with 500 edges,
    /// takes five seconds on a busy Mac.
    static let deadline: Duration = .seconds(30)

    /// How often a render is tried, each time on a page that has not failed, before the asker is told
    /// that it failed. A source that has overrun the deadline this often is not tried again.
    private static let attempts = 2

    /// TextKit asks for a diagram with every change of the text around it, which for one that has just
    /// failed must not start a web process each time.
    static let retryPause: Duration = .seconds(5)

    /// What the renderings on disk may take up. Most take a few tens of KB.
    private static let diskLimit = 50_000_000

    private struct Job {
        /// One for each that waits for the result.
        var isWanted: [() -> Bool]
        let work: Task<DiagramRendering<Data>, Never>
    }

    let retryPause: Duration
    private let idleTimeout: Duration = .seconds(1)
    private let deadline: Duration
    private let makePage: () -> any DiagramPage

    private var page: (any DiagramPage)?
    private let rendering = OneAtATime()
    private var teardown: Task<Void, Never>?
    private var jobs: [String: Job] = [:]
    /// How often each source has taken longer than the deadline to draw.
    private var overruns: [String: Int] = [:]
    private var failures: [String: ContinuousClock.Instant] = [:]
    private let memoryCache = NSCache<NSString, DiagramPicture>()
    private let cacheDirectory: URL?

    /// Without a `cacheDirectory`, renderings are kept in memory only.
    init(
        cacheDirectory: URL?,
        deadline: Duration = DiagramRenderer.deadline,
        retryPause: Duration = DiagramRenderer.retryPause,
        diskLimit: Int = DiagramRenderer.diskLimit,
        makePage: @escaping () -> any DiagramPage = { MermaidPage() }
    ) {
        self.cacheDirectory = cacheDirectory
        self.deadline = deadline
        self.retryPause = retryPause
        self.makePage = makePage
        if let cacheDirectory {
            try? FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
            Task.detached(priority: .utility) { Self.prune(cacheDirectory, toFit: diskLimit) }
        }
    }

    /// A render still waiting its turn is skipped, and gives `failed`, once `isWanted` is false for
    /// all who asked for it.
    func render(
        _ source: String, configuration: MermaidConfiguration, isWanted: @escaping () -> Bool = { true }
    ) async -> DiagramRendering<DiagramPicture> {
        let key = Self.cacheKey(source: source, configuration: configuration)
        if let cached = memoryCache.object(forKey: key as NSString) {
            return .drawn(cached)
        }
        if let file = file(for: key), let data = try? Data(contentsOf: file), let image = DiagramPicture(data: data) {
            memoryCache.setObject(image, forKey: key as NSString)
            return .drawn(image)
        }
        if let failure = failures[key], failure.duration(to: .now) < retryPause {
            return .failed
        }

        teardown?.cancel()
        jobs[key]?.isWanted.append(isWanted)
        let work = jobs[key]?.work ?? enqueue(key: key, source: source, configuration: configuration, isWanted: isWanted)

        switch await work.value {
        case .drawn(let data):
            guard let image = memoryCache.object(forKey: key as NSString) ?? DiagramPicture(data: data) else {
                return .failed
            }
            memoryCache.setObject(image, forKey: key as NSString)
            return .drawn(image)
        case .undrawable:
            return .undrawable
        case .failed:
            return .failed
        }
    }

    private func enqueue(
        key: String, source: String, configuration: MermaidConfiguration, isWanted: @escaping () -> Bool
    ) -> Task<DiagramRendering<Data>, Never> {
        let work = Task { () -> DiagramRendering<Data> in
            var attempt = 0
            var result: DiagramRendering<Data>?
            while result == nil {
                attempt += 1
                // Each attempt waits its turn anew, so that a diagram that fails holds up no other
                // for longer than one of them takes.
                result = await rendering.run { () -> DiagramRendering<Data>? in
                    var result = DiagramRendering<Data>.failed
                    if jobs[key]?.isWanted.contains(where: { $0() }) == true {
                        result = await draw(source, configuration: configuration)
                        if case .failed = result {
                            if attempt < Self.attempts { return nil }
                            failures[key] = .now
                        }
                    }
                    jobs[key] = nil
                    return result
                }
            }
            if case .drawn(let data) = result, let file = file(for: key) {
                try? data.write(to: file, options: .atomic)
            }
            if jobs.isEmpty {
                scheduleTeardown()
            }
            return result ?? .failed
        }
        jobs[key] = Job(isWanted: [isWanted], work: work)
        return work
    }

    private func draw(_ source: String, configuration: MermaidConfiguration) async -> DiagramRendering<Data> {
        var isGivenUp: Bool { overruns[source, default: 0] >= Self.attempts }
        guard !isGivenUp else { return .undrawable }

        let page = page ?? makePage()
        do {
            if self.page == nil {
                try await enforcingDeadline(on: page) { try await page.load() }
                self.page = page
            }
            let data = try await enforcingDeadline(on: page, overrun: { self.overruns[source, default: 0] += 1 }) {
                try await page.render(source: source, configuration: configuration)
            }
            return data.map { .drawn($0) } ?? .undrawable
        } catch {
            // Whatever went wrong may have left the page unusable.
            page.close()
            self.page = nil
            return isGivenUp ? .undrawable : .failed
        }
    }

    /// Closes `page` if `step` is not done by the deadline, which makes the step throw.
    private func enforcingDeadline<Value>(
        on page: any DiagramPage, overrun: @escaping () -> Void = {}, _ step: () async throws -> Value
    ) async throws -> Value {
        let watchdog = Task {
            try? await Task.sleep(for: deadline)
            guard !Task.isCancelled else { return }
            overrun()
            page.close()
        }
        defer { watchdog.cancel() }
        return try await step()
    }

    private func scheduleTeardown() {
        teardown = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: idleTimeout)
            if !Task.isCancelled, jobs.isEmpty {
                page?.close()
                page = nil
            }
        }
    }

    private func file(for key: String) -> URL? {
        cacheDirectory?.appendingPathComponent(key).appendingPathExtension("pdf")
    }

    /// Deletes the renderings drawn longest ago, until the rest take no more than `limit` bytes.
    private nonisolated static func prune(_ directory: URL, toFit limit: Int) {
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys)) ?? []
        let renderings = files.filter { $0.pathExtension == "pdf" }.compactMap { file in
            (try? file.resourceValues(forKeys: Set(keys))).map { values in
                (file: file, size: values.fileSize ?? 0, date: values.contentModificationDate ?? .distantPast)
            }
        }
        var total = 0
        for rendering in renderings.sorted(by: { $0.date > $1.date }) {
            total += rendering.size
            if total > limit {
                try? FileManager.default.removeItem(at: rendering.file)
            }
        }
    }

    private static func cacheKey(source: String, configuration: MermaidConfiguration) -> String {
        // "mermaid-11" stands for the bundled Mermaid, and the number after it for what diagram.js
        // makes of its output. Change them with those, or what was drawn before goes on being served
        // from disk.
        let digest = SHA256.hash(data: Data("mermaid-11/3|\(configuration.json)|\(source)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
