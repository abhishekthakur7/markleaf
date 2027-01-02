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

    func expectScrollingToTheLastColumn() async throws {
        let table = try await shownTable(in: document)
        #expect(table.frame.width <= (document.textWidth ?? 0))
        let scrolled = try scrollView(of: table)
        let content = try #require(scrolled.documentView)
        #expect(scrolled.contentView.bounds.minX == 0)
        let farAcross = try scrollEvent(across: 10_000, down: 0)
        // AppKit can drop a step given to a scroll view just made, so the wheel goes on turning.
        #expect(await waitUntil {
            scrolled.scrollWheel(with: farAcross)
            return abs(scrolled.contentView.bounds.maxX - content.frame.width) < 1
        })
    }

    try await expectScrollingToTheLastColumn()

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
    try await expectScrollingToTheLastColumn()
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

/// A gesture is for what its first movement points at, however it drifts afterwards, momentum included. A
/// sideways one is given as momentum alone, as fingers sent to a real scroll view end the test process.
@MainActor
@Test(arguments: [false, true])
func aWholeGestureOverAWideTableIsForOneScrollViewOnly(startsSideways: Bool) async throws {
    let document = await openDocument(wideTable, style: DocumentStyle(design: .native), width: narrowWindow)
    let scrolled = try scrollView(of: try await shownTable(in: document))
    let enclosing = Enclosing()
    scrolled.nextResponder = enclosing

    let (began, changed, ended): (Int64, Int64, Int64) = (1, 2, 4)
    let fingers = [
        // Not moved yet.
        try scrollEvent(across: 0, down: 0, phase: began),
        try scrollEvent(across: 4, down: 30, phase: changed),
        try scrollEvent(across: 60, down: 5, phase: changed),
        try scrollEvent(across: 0, down: 0, phase: ended),
        try scrollEvent(across: 60, down: 5, momentum: changed),
    ]
    let momentum = [
        try scrollEvent(across: 30, down: 4, momentum: changed),
        try scrollEvent(across: 5, down: 60, momentum: changed),
    ]
    let events = startsSideways ? momentum : fingers
    for event in events {
        scrolled.scrollWheel(with: event)
    }

    #expect(enclosing.received == (startsSideways ? 0 : events.count))
    #expect(startsSideways || scrolled.contentView.bounds.minX == 0)
}

/// Only the columns in sight are drawn again, which must come out as they do when all are.
@MainActor
@Test func aSidewaysPartOfATableIsDrawnAsItIsWithTheWholeOfIt() throws {
    let cells = (1...8).map { "column \($0)" }.joined(separator: " | ")
    let source = "| \(cells) |\n" + String(repeating: "|---", count: 8) + "|\n| \(cells) |"
    guard case .table(let content) = try #require(MarkdownParser.parse(source).blocks.first).kind else {
        Issue.record("not a table")
        return
    }
    let layout = TableLayout(content: content, style: Theme(DocumentStyle(design: .editorial)).table)
    let view = TableView(layout: layout)
    view.frame = CGRect(origin: .zero, size: layout.measure(fitting: 900).size)

    func drawing(of rect: CGRect) throws -> NSBitmapImageRep {
        let bitmap = try #require(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: bitmap)
        return bitmap
    }
    let whole = try drawing(of: view.bounds)
    let scale = whole.pixelsWide / Int(view.bounds.width)
    for left in [0, (view.bounds.width / 2).rounded(), view.bounds.width - 90] {
        let part = try drawing(of: CGRect(x: left, y: 0, width: 90, height: view.bounds.height))
        let differing = (0..<part.pixelsWide).filter { x in
            (0..<part.pixelsHigh).contains { y in part.colorAt(x: x, y: y) != whole.colorAt(x: Int(left) * scale + x, y: y) }
        }
        #expect(differing == [], "from \(left)")
    }
}
