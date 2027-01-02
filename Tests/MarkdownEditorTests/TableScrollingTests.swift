import AppKit
import MarkdownCore
import Testing
@testable import MarkdownEditor

/// Four columns of one long word each, which can be read in a wide window but not in a narrow one.
private let wideTable: String = {
    let words = (1...4).map { "configurationvalue\($0)" }.joined(separator: " | ")
    return "| \(words) |\n" + String(repeating: "|---", count: 4) + "|\n| \(words) |\n"
}()

private let narrowWindow: CGFloat = 360

@MainActor
private func shownTable(in document: DocumentProbe) async throws -> TableView {
    var table: TableView?
    _ = await waitUntil {
        document.renderNow()
        table = firstView(TableView.self, in: document.controller.primary.textView)
        return table.map { $0.frame.width > 0 } ?? false
    }
    return try #require(table)
}

/// The table's scroll view, once it is known that the table cannot be read at the width it is shown at.
@MainActor
private func scrollView(of table: TableView) throws -> NSScrollView {
    guard case .table(let content) = try #require(MarkdownParser.parse(wideTable).blocks.first).kind else {
        throw CancellationError()
    }
    let layout = TableLayout(content: content, style: Theme(DocumentStyle(design: .native)).table)
    try #require(layout.measure(fitting: table.frame.width).size.width > table.frame.width)
    return try #require(firstView(NSScrollView.self, in: table))
}

/// As a trackpad sends it, or with neither phase as a mouse wheel does. Positive distances are towards the
/// end of what is scrolled.
private func scrollEvent(across: Int32, down: Int32, phase: Int64 = 0, momentum: Int64 = 0) throws -> NSEvent {
    let event = try #require(CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: -down, wheel2: -across, wheel3: 0
    ))
    event.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
    event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
    return try #require(NSEvent(cgEvent: event))
}

@MainActor
@Test func aTableScrollsSidewaysOnlyWhileItIsWiderThanThePage() async throws {
    let document = await openDocument(wideTable, style: DocumentStyle(design: .native), width: narrowWindow)

    func isAtTheLastColumn(_ scrolled: NSScrollView) -> Bool {
        abs(scrolled.contentView.bounds.maxX - (scrolled.documentView?.frame.width ?? 0)) < 1
    }

    let table = try await shownTable(in: document)
    #expect(table.frame.width <= (document.textWidth ?? 0))
    let scrolled = try scrollView(of: table)
    #expect(scrolled.contentView.bounds.minX == 0)
    let farAcross = try scrollEvent(across: 10_000, down: 0)
    // AppKit can drop a step given to a scroll view just made, so the wheel goes on turning.
    #expect(await waitUntil {
        scrolled.scrollWheel(with: farAcross)
        return isAtTheLastColumn(scrolled)
    })

    document.resizeWindow(width: 1_200, height: 600)
    #expect(await waitUntil {
        document.renderNow()
        let table = firstView(TableView.self, in: document.controller.primary.textView)
        return table.map { $0.frame.width > narrowWindow && firstView(NSScrollView.self, in: $0) == nil } ?? false
    })

    document.resizeWindow(width: narrowWindow, height: 600)
    #expect(await waitUntil {
        document.renderNow()
        let table = firstView(TableView.self, in: document.controller.primary.textView)
        return table.map { $0.frame.width < narrowWindow } ?? false
    })
    // Left at the far end, it is there still.
    #expect(isAtTheLastColumn(try scrollView(of: try await shownTable(in: document))))
}

@MainActor
@Test func aTableStaysWhereItWasScrolledToInAViewMadeAnew() async throws {
    let document = await openDocument(wideTable, style: DocumentStyle(design: .native), width: narrowWindow)
    let table = try await shownTable(in: document)
    let scrolled = try scrollView(of: table)
    scrolled.contentView.scroll(to: NSPoint(x: 70, y: 0))
    scrolled.reflectScrolledClipView(scrolled.contentView)

    document.controller.style = DocumentStyle(design: .editorial)
    var later: NSScrollView?
    #expect(await waitUntil {
        document.renderNow()
        let made = firstView(TableView.self, in: document.controller.primary.textView)
        later = made.flatMap { $0 === table ? nil : firstView(NSScrollView.self, in: $0) }
        return later != nil
    })
    #expect(later?.contentView.bounds.minX == 70)
}

/// Stands where the text would. The document's scroll view, given these events for real, waits on the event
/// queue or ends the test process.
private final class Enclosing: NSResponder {
    var received = 0

    override func scrollWheel(with event: NSEvent) {
        received += 1
    }
}

@MainActor
@Test(arguments: [false, true])
func aMouseWheelOverAWideTableScrollsEitherItOrWhatEnclosesIt(sideways: Bool) async throws {
    let document = await openDocument(wideTable, style: DocumentStyle(design: .native), width: narrowWindow)
    let scrolled = try scrollView(of: try await shownTable(in: document))
    let enclosing = Enclosing()
    scrolled.nextResponder = enclosing

    let step = try scrollEvent(across: sideways ? 60 : 5, down: sideways ? 5 : 60)
    scrolled.scrollWheel(with: step)
    #expect(enclosing.received == (sideways ? 0 : 1))
    if sideways {
        #expect(await waitUntil {
            scrolled.scrollWheel(with: step)
            return scrolled.contentView.bounds.minX > 0
        })
    } else {
        #expect(scrolled.contentView.bounds.minX == 0)
    }
}

/// What a trackpad sends, one sample after another, and what should come of it.
private struct Swipe: Sendable, CustomTestStringConvertible {
    struct Sample: Sendable {
        var across: Int32 = 0
        var down: Int32 = 0
        var phase: Int64 = 0
        var momentum: Int64 = 0
    }

    let testDescription: String
    let samples: [Sample]
    /// How many of them reach what encloses the table.
    let passedOn: Int
    var scrollsTable = false
}

private let (began, changed, ended, mayBegin): (Int64, Int64, Int64, Int64) = (1, 2, 4, 128)

// Fingers that start, sent to a real scroll view, can end the test process, so those meant for the table
// are given no start.
private let swipes: [Swipe] = [
    Swipe(testDescription: "sideways, then drifting down", samples: [
        .init(across: 30, down: 4, phase: changed),
        .init(across: 5, down: 60, phase: changed),
        .init(across: 5, down: 60, momentum: changed),
    ], passedOn: 0, scrollsTable: true),
    Swipe(testDescription: "down, then drifting sideways", samples: [
        .init(phase: mayBegin),
        .init(phase: began),
        .init(across: 4, down: 30, phase: changed),
        .init(across: 60, down: 5, phase: changed),
        .init(phase: ended),
        .init(across: 60, down: 5, momentum: changed),
    ], passedOn: 6),
    Swipe(testDescription: "a small first movement that turns down", samples: [
        .init(across: 3, down: 2, phase: began),
        .init(across: 2, down: 40, phase: changed),
        .init(across: 60, down: 5, phase: changed),
    ], passedOn: 3),
    Swipe(testDescription: "nearly as far down as sideways", samples: [
        .init(phase: began),
        .init(across: 22, down: 20, phase: changed),
        .init(across: 60, down: 5, phase: changed),
    ], passedOn: 3),
    Swipe(testDescription: "one whose start was missed, after one that went down", samples: [
        .init(phase: began),
        .init(across: 4, down: 30, phase: changed),
        .init(phase: ended),
        .init(across: 60, down: 5, phase: changed),
    ], passedOn: 3, scrollsTable: true),
]

@MainActor
@Test(arguments: swipes)
private func aWholeGestureOverAWideTableIsForOneScrollViewOnly(_ swipe: Swipe) async throws {
    let document = await openDocument(wideTable, style: DocumentStyle(design: .native), width: narrowWindow)
    let scrolled = try scrollView(of: try await shownTable(in: document))
    let enclosing = Enclosing()
    scrolled.nextResponder = enclosing

    for sample in swipe.samples {
        scrolled.scrollWheel(with: try scrollEvent(
            across: sample.across, down: sample.down, phase: sample.phase, momentum: sample.momentum
        ))
    }
    #expect(enclosing.received == swipe.passedOn)

    if swipe.scrollsTable {
        // AppKit moves it in its own time, and can drop what a scroll view just made is given.
        let further = try scrollEvent(across: 60, down: 0, phase: changed)
        #expect(await waitUntil {
            scrolled.scrollWheel(with: further)
            return scrolled.contentView.bounds.minX > 0
        })
    } else {
        #expect(scrolled.contentView.bounds.minX == 0)
    }
}
