import AppKit
import Network
import Synchronization
import Testing
@testable import MarkdownCore
@testable import MarkdownEditor

@MainActor
struct DiagramRendererTests {
    /// Keeps nothing on disk, so that every diagram is drawn anew.
    private static let renderer = DiagramRenderer(cacheDirectory: nil)
    private static let look = EmbedLook(theme: Theme(DocumentStyle(design: .native)), isDark: false)
    private static let configuration = MermaidConfiguration(look)

    /// Each type of diagram is drawn by code that is loaded only when it is needed.
    @Test(arguments: [
        ("flowchart TD\n  A --> B\n", true),
        ("sequenceDiagram\n  A->>B: hello\n", true),
        ("gantt\n  dateFormat YYYY-MM-DD\n  Task :a, 2026-01-01, 3d\n", true),
        ("pie\n  \"a\" : 3\n  \"b\" : 5\n", true),
        // A diagram with a mistake gives no picture, and not a picture of the mistake.
        ("flowchart TD\n  A -->\n", false),
    ])
    func rendersEachTypeOfDiagram(source: String, isValid: Bool) async throws {
        switch await Self.renderer.render(source, configuration: Self.configuration) {
        case .drawn(let image):
            #expect(isValid)
            #expect(image.size.width > 0 && image.size.height > 0)
            // A small diagram drawn wider than the page would be shrunk to it, and its text with it.
            let page = Self.look.theme.columnWidth + 2 * Self.look.theme.preferredOutset
            #expect(image.size.width <= page)
        case .undrawable:
            #expect(!isValid)
        case .failed:
            Issue.record("the renderer failed")
        }
    }

    @Test(.timeLimit(.minutes(5)), arguments: [
        "flowchart TD\n  A@{ img: \"ADDRESS/node.png\", label: \"x\" } --> B\n",
        "flowchart TD\n  A[\"<img src='ADDRESS/label.png'>\"] --> B\n",
        "%%{init: {\"themeCSS\": \".node rect { fill: url(ADDRESS/theme.svg#a); background-image: url(ADDRESS/theme.png); }\"}}%%\nflowchart TD\n  A --> B\n",
    ])
    func aDiagramCannotReachTheNetwork(template: String) async throws {
        let server = try await LocalServer()
        let source = template.replacingOccurrences(of: "ADDRESS", with: server.address)

        // One that waited for what it may not load would be given up on, and not be drawn.
        let rendering = await DiagramRenderer(cacheDirectory: nil).render(source, configuration: Self.configuration)
        // A request can still be on its way when the picture is done.
        try await Task.sleep(for: .seconds(1))

        #expect(server.connectionCount == 0)
        guard case .drawn = rendering else {
            Issue.record("not drawn: \(rendering)")
            return
        }
    }

    /// Mind maps are told apart by their indentation, which therefore has to come through.
    @Test(arguments: [
        ("```mermaid\nmindmap\n  root\n```\n", "mindmap\n  root\n"),
        ("> ```mermaid\n> mindmap\n>   root\n> ```\n", "mindmap\n  root\n"),
        ("> > ```mermaid\n>> mindmap\n > >   root\n> > ```\n", "mindmap\n  root\n"),
        // A quote takes one column of a tab after its `>`.
        ("> ```mermaid\n> mindmap\n>\troot\n> ```\n", "mindmap\n  root\n"),
        // cmark counts that tab as one character of the fence's indentation.
        (">\t```mermaid\n>   mindmap\n>     root\n>\t```\n", " mindmap\n   root\n"),
        ("- ```mermaid\n  mindmap\n    root\n  ```\n", "mindmap\n  root\n"),
        ("- a\n\n  > ```mermaid\n  > mindmap\n  >   root\n  > ```\n", "mindmap\n  root\n"),
        ("> - a\n>\n>    ```mermaid\n>    mindmap\n>      root\n>    ```\n", "mindmap\n  root\n"),
        ("  ```mermaid\n  mindmap\n\troot\n  ```\n", "mindmap\n  root\n"),
    ])
    func mermaidIsGivenTheCodeAsCommonMarkReadsIt(markdown: String, code: String) throws {
        let block = try #require(MarkdownParser.parse(markdown).blocks.first {
            if case .codeBlock = $0.kind { true } else { false }
        })
        let attachment = MermaidEmbedProvider().makeAttachment(
            for: block, source: (markdown as NSString).substring(with: block.range), context: EmbedContext()
        )
        #expect((attachment as? DiagramAttachment)?.source == code)
    }

    enum Step: CaseIterable { case load, render }

    @Test(.timeLimit(.minutes(5)), arguments: Step.allCases)
    func aStallHoldsUpNoOtherDiagram(step: Step) async {
        let pages = Pages { source, page in
            (step == .load ? source == nil && page == 1 : source == "stalls") ? .hang : .draw
        }
        let renderer = pages.renderer(deadline: .milliseconds(50))
        let stalled = Task { await renderer.render("stalls", configuration: Self.configuration).outcome }
        #expect(await waitUntil { pages.made == 1 })
        let next = await renderer.render("next", configuration: Self.configuration).outcome

        #expect(next == .drawn)
        switch step {
        case .load:
            #expect(await stalled.value == .drawn)
        case .render:
            // Tried twice, and then given up on.
            #expect(await stalled.value == .undrawable)
            #expect(await renderer.render("stalls", configuration: Self.configuration).outcome == .undrawable)
            #expect(pages.asked == ["stalls", "next", "stalls"])
        }
    }

    @Test(.timeLimit(.minutes(5)))
    func closingThePageEndsARenderUnderWay() async throws {
        let page = MermaidPage()
        try await page.load()
        // Takes seconds to draw.
        let large = "flowchart TD\n" + (0..<490).map { "  n\($0 % 140) --> n\(($0 * 7) % 139)\n" }.joined()
        let render = Task { try await page.render(source: large, configuration: Self.configuration) }
        try await Task.sleep(for: .milliseconds(50))
        page.close()

        await #expect(throws: (any Error).self) { try await render.value }
    }

    @Test(arguments: [(1, Outcome.drawn), (2, Outcome.failed)])
    func aRenderThatFailsIsTriedAgainOnAFreshPage(crashes: Int, first: Outcome) async {
        let pages = Pages { source, page in source != nil && page <= crashes ? .crash : .draw }
        let renderer = pages.renderer()

        #expect(await renderer.render("a", configuration: Self.configuration).outcome == first)
        #expect(await renderer.render("a", configuration: Self.configuration).outcome == .drawn)
        #expect(pages.made == crashes + 1)
    }

    @Test func aDiagramThatHasJustFailedIsLeftAloneForAWhile() async {
        let pages = Pages { source, _ in source == nil ? .draw : .crash }
        let renderer = pages.renderer(retryPause: .seconds(3600))

        for _ in 0..<2 {
            #expect(await renderer.render("a", configuration: Self.configuration).outcome == .failed)
        }
        #expect(pages.asked.count == 2)
    }

    enum Sighting: CaseIterable { case near, viewRequested }

    @Test(.timeLimit(.minutes(5)), arguments: Sighting.allCases)
    func aDiagramThatFailedIsDrawnWhenItNextComesIntoView(sighting: Sighting) async {
        let pages = Pages { source, page in source != nil && page <= 2 ? .crash : .draw }
        let attachment = DiagramAttachment(source: "a", renderer: pages.renderer())
        var isDrawn = false
        attachment.onChange = { isDrawn = true }
        attachment.prepare(in: Self.look)
        #expect(await waitUntil { pages.asked.count == 2 })

        #expect(await waitUntil {
            switch sighting {
            case .near: attachment.viewIsNear()
            case .viewRequested: _ = attachment.makeView()
            }
            return isDrawn
        })
        #expect(!attachment.isUnavailable)
        #expect(attachment.makeView() != nil)
    }

    @Test(.timeLimit(.minutes(5)))
    func aQueuedRenderThatNobodyWaitsForIsSkipped() async {
        let pages = Pages { source, _ in source == "running" ? .hang : .draw }
        let renderer = pages.renderer()
        func shown(_ source: String) -> DiagramAttachment {
            let attachment = DiagramAttachment(source: source, renderer: renderer)
            attachment.prepare(in: Self.look)
            return attachment
        }
        let running = shown("running")
        #expect(await waitUntil { pages.asked == ["running"] })
        var discarded: [DiagramAttachment] = [shown("outdated"), shown("shared")]
        let shared = shown("shared")
        let restyled = shown("restyled")
        restyled.prepare(in: EmbedLook(theme: Self.look.theme, isDark: true))
        var isDrawn = false
        restyled.onChange = { isDrawn = true }

        discarded = []
        pages.finishHanging()

        #expect(await waitUntil { isDrawn })
        #expect(pages.asked == ["running", "shared", "restyled"])
        withExtendedLifetime((running, shared, discarded)) {}
    }
}

enum Outcome { case drawn, undrawable, failed }

private extension DiagramRendering {
    var outcome: Outcome {
        switch self {
        case .drawn: .drawn
        case .undrawable: .undrawable
        case .failed: .failed
        }
    }
}

/// Stands in for the web pages, each step of which goes as `behaviour` says. It is asked with the
/// source, or `nil` for a load, and the number of the page.
@MainActor
private final class Pages {
    enum Behaviour { case draw, crash, hang }

    private final class Page: DiagramPage {
        private let pages: Pages
        private let number: Int
        var hanging: CheckedContinuation<Void, any Error>?

        init(pages: Pages, number: Int) {
            self.pages = pages
            self.number = number
        }

        func load() async throws {
            try await perform(nil)
        }

        func render(source: String, configuration: MermaidConfiguration) async throws -> Data? {
            pages.asked.append(source)
            try await perform(source)
            let view = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
            return view.dataWithPDF(inside: view.bounds)
        }

        func close() {
            hanging?.resume(throwing: CocoaError(.userCancelled))
            hanging = nil
        }

        private func perform(_ source: String?) async throws {
            switch pages.behaviour(source, number) {
            case .draw: break
            case .crash: throw CocoaError(.featureUnsupported)
            case .hang: try await withCheckedThrowingContinuation { hanging = $0 }
            }
        }
    }

    private let behaviour: (String?, Int) -> Behaviour
    private var all: [Page] = []
    /// The sources the pages have been asked to draw.
    private(set) var asked: [String] = []

    var made: Int { all.count }

    init(behaviour: @escaping (String?, Int) -> Behaviour) {
        self.behaviour = behaviour
    }

    func renderer(
        deadline: Duration = DiagramRenderer.deadline, retryPause: Duration = .zero
    ) -> DiagramRenderer {
        DiagramRenderer(cacheDirectory: nil, deadline: deadline, retryPause: retryPause) {
            let page = Page(pages: self, number: self.all.count + 1)
            self.all.append(page)
            return page
        }
    }

    func finishHanging() {
        for page in all {
            page.hanging?.resume()
            page.hanging = nil
        }
    }
}

/// Counts what connects to a port of this Mac.
private final class LocalServer: Sendable {
    private let listener: NWListener
    private let connections = Mutex(0)

    var address: String { "http://127.0.0.1:\(listener.port!.rawValue)" }
    var connectionCount: Int { connections.withLock { $0 } }

    init() async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in
            self?.connections.withLock { $0 += 1 }
            connection.cancel()
        }
        let states = AsyncStream { continuation in
            listener.stateUpdateHandler = { continuation.yield($0) }
        }
        listener.start(queue: .global())
        for await state in states {
            if case .ready = state { return }
            if case .failed(let error) = state { throw error }
        }
    }

    deinit { listener.cancel() }
}
