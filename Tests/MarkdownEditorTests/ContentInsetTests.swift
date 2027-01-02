import AppKit
@testable import MarkdownEditor
import Testing

private let longText = unevenDocument(sections: 200)

/// A window's toolbar, and its sidebar, lie over a scroll view that runs under them.
private let toolbarHeight: CGFloat = 52
private let sidebarWidth: CGFloat = 250

@MainActor
@Suite struct ContentInsetTests {
    /// Where a line is, how wide the text is, and what the scroll bar and the outline say.
    private struct Sight {
        var line: CGPoint
        var textWidth: CGFloat
        var currentItem: Int?
        var knobProportion: CGFloat
    }

    /// On opening, and after going to a heading.
    private func sights(of document: DocumentProbe) async throws -> [Sight] {
        var sights: [Sight] = []
        func look(at offset: Int) async throws {
            try await document.settle()
            sights.append(Sight(
                line: try #require(document.position(ofLineAt: offset)),
                textWidth: try #require(document.textWidth),
                currentItem: document.controller.outline.currentItemID,
                knobProportion: try #require(document.scrollKnobProportion)
            ))
        }
        try await look(at: 0)
        let item = document.controller.outline.items[100]
        document.controller.scroll(to: item)
        try await look(at: item.location)
        return sights
    }

    @Test func aCoveredViewShowsWhatAViewOfTheUncoveredSizeWould() async throws {
        let bare = await openDocument(longText, width: 900, height: 600)
        let under = await openDocument(longText, width: 900 + sidebarWidth, height: 600 + toolbarHeight) {
            $0.cover(top: toolbarHeight, left: sidebarWidth)
        }

        for (expected, seen) in zip(try await sights(of: bare), try await sights(of: under)) {
            #expect(abs(seen.line.x - sidebarWidth - expected.line.x) < 1)
            #expect(abs(seen.line.y - toolbarHeight - expected.line.y) < 1)
            #expect(abs(seen.textWidth - expected.textWidth) < 1)
            #expect(seen.currentItem == expected.currentItem)
            #expect(abs(seen.knobProportion - expected.knobProportion) < 0.001)
        }
    }

    @Test func theScrollBarsOfBothPanesStartBelowAFadedTop() async throws {
        let document = await openDocument(longText, mode: .source) {
            $0.cover(top: toolbarHeight, left: 0)
            $0.controller.topFadeHeight = 22
        }
        let preview = try #require(document.controller.preview)
        for pane in [document.controller.primary, preview] {
            pane.scrollView.scrollerStyle = .legacy
            let scroller = try #require(pane.scrollView.verticalScroller)
            #expect(scroller.frame.minY == pane.scrollView.contentInsets.top + 22)
        }
    }

    @Test(arguments: [false, true])
    func aHeadingGoneToIsBelowTheFadeUnderWhateverCoversTheTop(findBarIsOpen: Bool) async throws {
        let document = await openDocument(longText) {
            $0.cover(top: toolbarHeight, left: 0)
            $0.useScrollBarThatTakesRoom()
        }
        let scrollView = document.controller.primary.scrollView
        var covered = toolbarHeight
        if findBarIsOpen {
            let showFind = NSMenuItem()
            showFind.tag = NSTextFinder.Action.showFindInterface.rawValue
            document.controller.primary.textView.performTextFinderAction(showFind)
            covered = try #require(scrollView.findBarView).frame.maxY
        }
        document.scrollToCharacter(0)
        try await document.settle()
        let start = try #require(document.position(ofLineAt: 0))

        document.controller.topFadeHeight = 22
        document.scrollToCharacter(0)
        try await document.settle()
        #expect(document.position(ofLineAt: 0) == start)
        #expect(scrollView.verticalScroller?.frame.minY == covered + 22)
        #expect(scrollView.fade.frame.maxY == covered + 22)
        if let findBar = scrollView.findBarView, findBarIsOpen {
            let order = scrollView.subviews
            #expect(try #require(order.firstIndex(of: scrollView.fade)) < #require(order.firstIndex(of: findBar)))
        }

        let item = document.controller.outline.items[100]
        document.controller.scroll(to: item)
        try await document.settle()
        #expect(abs(try #require(document.position(ofLineAt: item.location)).y - covered - 22) < 1)
        #expect(document.topCharacterOffset == item.location)
        #expect(document.controller.outline.currentItemID == item.id)
    }

    /// At the start of the document, and part way down it.
    @Test(arguments: [0, 100])
    func theFindBarComingOrGoingKeepsTheLineAtTheTopBelowIt(section: Int) async throws {
        let document = await openDocument(longText) {
            $0.cover(top: toolbarHeight, left: 0)
            $0.controller.topFadeHeight = 22
        }
        let scrollView = document.controller.primary.scrollView
        let place = section == 0 ? 0 : document.controller.outline.items[section].location
        document.scrollToCharacter(place)

        /// How far below what covers the top the line is.
        func drop() async throws -> CGFloat {
            try await document.settle()
            let covered = max(toolbarHeight, scrollView.isFindBarVisible ? scrollView.findBarView?.frame.maxY ?? 0 : 0)
            return try #require(document.position(ofLineAt: place)).y - covered
        }
        let before = try await drop()
        document.controller.performFind(.showFindInterface)
        #expect(scrollView.isFindBarVisible)
        #expect(abs(try await drop() - before) < 1)
        document.controller.performFind(.hideFindInterface)
        #expect(!scrollView.isFindBarVisible)
        #expect(abs(try await drop() - before) < 1)
    }

    /// As find does with a match, and the text view with the caret.
    @Test func whatIsScrolledIntoViewComesOutOfTheFade() async throws {
        let document = await openDocument(longText) {
            $0.cover(top: toolbarHeight, left: 0)
            $0.controller.topFadeHeight = 22
        }
        let textView = document.controller.primary.textView
        let item = document.controller.outline.items[100]
        document.scrollToCharacter(item.location)
        document.scroll(toY: document.scrollOffset + 15)
        try await document.settle()

        textView.scrollRangeToVisible(NSRange(location: item.location, length: 4))
        try await document.settle()
        // The text itself starts a little below the top of a heading's line.
        #expect(abs(try #require(document.position(ofLineAt: item.location)).y - toolbarHeight - 22) < 2)

        // A selection that starts far above the view is not traded for its start.
        let first = document.controller.outline.items[90].location
        textView.scrollRangeToVisible(NSRange(location: first, length: item.location + 100 - first))
        try await document.settle()
        let y = try #require(document.position(ofLineAt: item.location)).y
        #expect(y > toolbarHeight && y < toolbarHeight + document.viewportHeight)
    }

    /// Page Down through to the end, and Page Up back.
    @Test(arguments: [(UInt16(121), "\u{F72D}"), (UInt16(116), "\u{F72C}")])
    func pagingShowsEveryLineClearOfTheToolbarAndTheFade(keyCode: UInt16, character: String) async throws {
        let text = unevenDocument(sections: 12)
        let document = await openDocument(text) {
            $0.cover(top: toolbarHeight, left: 0)
            $0.controller.topFadeHeight = 22
        }
        let textView = document.controller.primary.textView
        _ = document.layoutEntireDocument()
        try await document.settle()
        var lines: [CGRect] = []
        let layoutManager = try #require(textView.textLayoutManager)
        layoutManager.enumerateTextLayoutFragments(from: layoutManager.documentRange.location, options: []) {
            let origin = $0.layoutFragmentFrame.origin.y + textView.textContainerOrigin.y
            lines += $0.textLineFragments.map { $0.typographicBounds.offsetBy(dx: 0, dy: origin) }
            return true
        }
        let isDown = keyCode == 121
        document.scroll(toY: isDown ? 0 : textView.frame.height)
        try await document.settle()

        var seen: [ClosedRange<CGFloat>] = []
        var previous = -CGFloat.infinity
        while abs(document.scrollOffset - previous) >= 1 {
            previous = document.scrollOffset
            seen.append((previous + 22 - 0.5)...(previous + document.viewportHeight + 0.5))
            textView.keyDown(with: try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                windowNumber: document.window.windowNumber, context: nil, characters: character,
                charactersIgnoringModifiers: character, isARepeat: false, keyCode: keyCode
            )))
            try await document.settle()
        }

        #expect(seen.count > 2)
        let skipped = lines.filter { line in !seen.contains { $0.contains(line.minY) && $0.contains(line.maxY) } }
        #expect(skipped.isEmpty)
    }

    /// Option and Page Down and Up, which AppKit leaves undone, and their variants with Shift.
    @Test(arguments: [false, true])
    func aPageTakesTheCaretOrTheMovingEndOfTheSelectionAlong(extending: Bool) async throws {
        let document = await openDocument(longText, mode: .live) {
            $0.cover(top: toolbarHeight, left: 0)
            $0.controller.topFadeHeight = 22
        }
        let textView = document.controller.primary.textView
        let anchor = offset(of: "## Section 6", in: longText)
        textView.setSelectedRange(NSRange(location: anchor, length: 0))
        textView.scrollRangeToVisible(textView.selectedRange())
        try await document.settle()

        /// Pages, and tells where in the text the end that moved is, which is to be in view.
        func page(_ forward: Bool) async throws -> Int {
            let command = switch (forward, extending) {
            case (true, false): #selector(NSResponder.pageDown(_:))
            case (false, false): #selector(NSResponder.pageUp(_:))
            case (true, true): #selector(NSResponder.pageDownAndModifySelection(_:))
            case (false, true): #selector(NSResponder.pageUpAndModifySelection(_:))
            }
            textView.doCommand(by: command)
            try await document.settle()
            let selection = textView.selectedRange()
            if extending {
                #expect(selection.location == anchor || selection.upperBound == anchor)
            } else {
                #expect(selection.length == 0)
            }
            let end = selection.location == anchor ? selection.upperBound : selection.location
            let line = try #require(document.position(ofCharacterAt: end))
            let drop = line.y + textView.textContainerOrigin.y - document.scrollOffset
            #expect(drop >= 22 && drop < document.viewportHeight)
            return end
        }

        var down = [anchor]
        for _ in 0..<3 {
            down.append(try await page(true))
        }
        // Many lines at a time, which here are at most 80 characters long.
        #expect(zip(down, down.dropFirst()).allSatisfy { $1 - $0 > 300 })

        // Back to within a line of where it was, and once more to the other side of where it started.
        for earlier in down.dropLast().reversed() {
            #expect(abs(try await page(false) - earlier) < 160)
        }
        #expect(try await page(false) < anchor - 300)
    }

    /// As when the design changes under a document in a tab that is not in front.
    @Test func aTopThatStartsToFadeKeepsTheLineAtTheTopBelowTheFade() async throws {
        let document = await openDocument(longText) {
            $0.cover(top: toolbarHeight, left: 0)
        }
        let item = document.controller.outline.items[100]
        document.controller.scroll(to: item)
        try await document.settle()

        let view = document.controller.view
        let content = try #require(view.superview)
        view.removeFromSuperview()
        document.controller.style = DocumentStyle(design: .editorial)
        document.controller.topFadeHeight = 22
        content.addSubview(view)
        try await document.settle()

        #expect(abs(try #require(document.position(ofLineAt: item.location)).y - toolbarHeight - 22) < 1)
    }

    @Test func theColumnKeepsItsWidthWhenTheScrollBarTakesRoom() async throws {
        let document = await openDocument(longText)
        let width = try #require(document.textWidth)
        let room = document.viewportWidth

        document.useScrollBarThatTakesRoom()
        try await document.settle()
        #expect(document.viewportWidth < room)
        #expect(document.textWidth == width)
    }
}
