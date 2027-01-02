import AppKit
import MarkdownCore

/// Scrolls a text view by position in the text rather than in points.
///
/// TextKit only guesses the height of text it has not laid out, from the few lines that come next,
/// and guesses again whenever it lays out or invalidates anything nearby. A scroll offset in points
/// therefore stops meaning the same place, and the height of the document jumps about. This keeps the
/// line at the top of the view where it is, and places the scroll bar by heights of its own.
@MainActor
final class TextViewport {
    /// Makes up lines with estimated heights for a range of whole lines.
    var estimateLines: ((NSRange) -> [LineHeights.Line])?
    /// Called after each layout, which every scroll and every change leads to.
    var onLayout: (() -> Void)?

    /// Being off by less than this many points counts as being in the right place.
    private static let tolerance: CGFloat = 0.5
    /// How much of one page is on the next one too.
    private static let pageOverlap: CGFloat = 20

    private let scrollView: PageScrollView
    private let textView: MarkdownTextView
    private let scroller = DocumentScroller()
    private var heights = LineHeights()
    /// The width that the heights of lines out of view were estimated for, if they are up to date.
    private var estimatedWidth: CGFloat?
    /// Runs until the style has stopped changing.
    private var restyling: Task<Void, Never>?
    /// The line that was at the top after the last layout. TextKit may move it until the next one, when
    /// a caret far above it is laid out for example.
    private var topLine: TopLine?
    /// What to put back at the top once a change is done.
    private var keptPlace: ScrollAnchor?
    /// The resize anchor to go with `keptPlace`, unless the text changes.
    private var keptResizeAnchor: ScrollAnchor?
    /// How far down the view the last page left the caret, and how far down it was aiming.
    private var lastPaging: (selection: NSRange, drop: CGFloat, aim: CGFloat)?

    init(scrollView: PageScrollView, textView: MarkdownTextView) {
        self.scrollView = scrollView
        self.textView = textView
        scrollView.verticalScroller = scroller
        textView.willLayOut = { [weak self] in self?.followTopLine() }
        textView.didLayOut = { [weak self] in self?.takeInLayout() }
        textView.didScrollRangeToVisible = { [weak self] in self?.bringOutOfFade($0) }
        textView.endLiveResize = { [weak self] end in
            if let self { keepPlaceThroughReflow(end) } else { end() }
        }
        scroller.position = { [weak self] in self?.scrollerPosition }
        scroller.onMove = { [weak self] in self?.scroll(toScrollerValue: $0) }
        scroller.onPage = { [weak self] in self?.scrollByPage(forward: $0) }
        textView.scrollByPage = { [weak self] in self?.scrollByPage(forward: $0) }
        textView.moveByPage = { [weak self] in self?.moveByPage(forward: $0, extending: $1) }
    }

    /// The part of the text view that no toolbar, sidebar or find bar lies over. Text shows through
    /// behind those, but is not where the reader reads. This is what "the view" means throughout, except
    /// that its top, for where a place in the text is, is below any fade.
    var openRect: NSRect {
        let bounds = scrollView.contentView.bounds
        let covered = scrollView.coveredInsets
        return NSRect(
            x: bounds.minX + covered.left,
            y: bounds.minY + covered.top,
            width: bounds.width - covered.left - covered.right,
            height: bounds.height - covered.top - covered.bottom
        )
    }

    /// Where the line at the top of the view starts. Lays out first.
    var currentTopLineOffset: Int {
        scrollAnchor()?.offset ?? 0
    }

    /// Like `currentTopLineOffset`, but as of the last layout instead of making one.
    var lastTopLineOffset: Int? { topLine?.offset }

    var lineCount: Int { heights.count }

    /// The whole lines that are in view or within `margin` heights of the view from it.
    func linesInView(margin: CGFloat) -> NSRange? {
        guard let topLine else { return nil }
        // What is in the fade is still seen.
        let top = heights.top(ofLineAt: topLine.offset) - fade
        let start = heights.line(at: top - margin * viewHeight).offset
        let end = heights.line(at: top + (margin + 1) * viewHeight)
        return NSRange(location: start, length: end.offset + end.length - start)
    }

    // MARK: Scrolling

    /// The start of the text comes with the empty space above it.
    func scrollToCharacter(_ offset: Int) {
        restore(ScrollAnchor(offset: offset, distance: offset > 0 ? 0 : -spaceAboveText))
    }

    /// The place being read, for `show` to go back to once the text is set another way, here or in
    /// another view of it: as far into the top line in proportion to its height. Lays out first.
    var place: ScrollAnchor? {
        let last = scrollAnchor()
        var place = topLine?.resizeAnchor ?? last
        place?.followsLineHeight = true
        return place
    }

    func show(_ place: ScrollAnchor?) {
        guard let place else { return }
        restore(place)
        topLine?.resizeAnchor = place
    }

    /// Scrolls by what can be read at once, less an overlap. A line that the edge left behind cuts
    /// through is whole on the new page. Returns how much of the page the end of the document left no
    /// room for.
    @discardableResult
    func scrollByPage(forward: Bool) -> CGFloat {
        layOut()
        let readable = viewHeight - fade
        let step = max(readable - Self.pageOverlap, readable / 2)
        let top = openRect.minY
        var target = top + (forward ? step : -step)
        if forward {
            if let cut = line(across: top + viewHeight), cut.minY - fade > top + Self.tolerance {
                target = min(target, cut.minY - fade)
            }
        } else if let cut = line(across: top + fade), cut.maxY - viewHeight < top - Self.tolerance {
            target = max(target, cut.maxY - viewHeight)
        }
        scroll(toY: target)
        return target - clampedOffset(target)
    }

    /// Scrolls a page and moves the caret to the line that comes to where its line was. It gets there
    /// line by line, as only AppKit's own moves keep the column and know which end of a selection stays.
    private func moveByPage(forward: Bool, extending: Bool) {
        layOut()
        var selection = textView.selectedRange()
        let movesStart = extending ? textView.selectionAffinity == .upstream : !forward
        var end = movesStart ? selection.location : selection.upperBound
        // One that no line move is needed for would otherwise stay.
        if !extending, selection.length > 0 {
            selection = NSRange(location: end, length: 0)
            textView.setSelectedRange(selection)
        }
        if let line = lineFrame(at: end), line.maxY <= openRect.minY + fade || line.minY >= openRect.maxY {
            textView.scrollRangeToVisible(NSRange(location: end, length: 0))
            layOut()
        }
        guard let caret = lineFrame(at: end) else { return }
        // Taken anew from the caret after each page, rounding to whole lines would make it creep.
        let drop = caret.midY - openRect.minY
        let isPagingOn = lastPaging.map { $0.selection == selection && abs($0.drop - drop) < Self.tolerance } ?? false
        let aim = isPagingOn ? lastPaging?.aim ?? drop : drop
        let rest = scrollByPage(forward: forward)
        layOut()
        var y = openRect.minY + aim + rest
        if rest == 0 {
            // A line cut by an edge would be scrolled into view, and the page so by more than it is.
            y = min(max(y, openRect.minY + fade + caret.height), openRect.maxY - caret.height)
        }
        let target = y < textView.textContainerOrigin.y ? nil : line(nearest: y)
        let goal = target.map { forward ? $0.range.location : $0.range.upperBound - 1 }
            ?? (forward ? textView.textStorage?.length ?? 0 : 0)
        let command = switch (forward, extending) {
        case (true, false): #selector(NSResponder.moveDown(_:))
        case (false, false): #selector(NSResponder.moveUp(_:))
        case (true, true): #selector(NSResponder.moveDownAndModifySelection(_:))
        case (false, true): #selector(NSResponder.moveUpAndModifySelection(_:))
        }
        keepPlace {
            while forward ? end < goal : end > goal {
                textView.doCommand(by: command)
                let moved = textView.selectedRange()
                guard moved != selection else { break }
                let startMoved = forward ? moved.upperBound == selection.upperBound : moved.location != selection.location
                end = startMoved ? moved.location : moved.upperBound
                selection = moved
            }
        }
        // Lines that show their syntax now may have pushed the caret out.
        textView.scrollRangeToVisible(NSRange(location: end, length: 0))
        lastPaging = lineFrame(at: end).map { (selection, $0.midY - openRect.minY, aim) }
    }

    /// The laid out line that has some of itself on either side of `y`, both in the coordinates of the
    /// text view.
    private func line(across y: CGFloat) -> CGRect? {
        line(nearest: y).map(\.frame).flatMap { $0.minY < y && $0.maxY > y ? $0 : nil }
    }

    /// The line at `y`, or the nearer one where `y` is between two: the characters it has, and where it
    /// is in the coordinates of the text view. Looks from the start of the viewport on, and finds none
    /// past the end of the text.
    private func line(nearest y: CGFloat) -> (range: NSRange, frame: CGRect)? {
        guard let layoutManager = textView.textLayoutManager,
              let viewport = layoutManager.textViewportLayoutController.viewportRange
        else { return nil }
        let origin = textView.textContainerOrigin.y
        var above: (range: NSRange, frame: CGRect)?
        var found: (range: NSRange, frame: CGRect)?
        layoutManager.enumerateTextLayoutFragments(from: viewport.location, options: [.ensuresLayout]) { fragment in
            let top = fragment.layoutFragmentFrame.minY + origin
            let start = offset(of: fragment.rangeInElement.location)
            for line in fragment.textLineFragments {
                let frame = line.typographicBounds.offsetBy(dx: 0, dy: top)
                let range = NSRange(location: start + line.characterRange.location, length: line.characterRange.length)
                guard frame.maxY > y else {
                    above = (range, frame)
                    continue
                }
                let isNearerAbove = above.map { y - $0.frame.maxY < frame.minY - y } ?? false
                found = isNearerAbove ? above : (range, frame)
                return false
            }
            return true
        }
        return found
    }

    /// Where the line with the character at `offset` is, in the coordinates of the text view.
    private func lineFrame(at offset: Int) -> CGRect? {
        guard let layoutManager = textView.textLayoutManager, let start = location(at: offset) else { return nil }
        layoutManager.ensureLayout(for: NSTextRange(location: start))
        var line: CGRect?
        layoutManager.enumerateTextSegments(in: NSTextRange(location: start), type: .standard) { _, frame, _, _ in
            line = frame.offsetBy(dx: 0, dy: textView.textContainerOrigin.y)
            return false
        }
        return line
    }

    /// Puts the top of the view `y` points down the text view, or as near to that as it goes.
    func scroll(toY y: CGFloat) {
        let clipView = scrollView.contentView
        let covered = scrollView.coveredInsets
        clipView.scroll(to: NSPoint(x: -covered.left, y: clampedOffset(y) - covered.top))
        scrollView.reflectScrolledClipView(clipView)
    }

    /// Runs a change that affects layout, then puts the same text back at the top of the view.
    func keepPlace(_ change: () -> Void) {
        guard keptPlace == nil, let anchor = scrollAnchor() else {
            change()
            return
        }
        keptResizeAnchor = topLine?.resizeAnchor
        keptPlace = anchor
        change()
        if let place = keptPlace {
            keptPlace = nil
            restore(place)
            topLine?.resizeAnchor = keptResizeAnchor
        }
    }

    func layOut() {
        let laysOutItself = textView.needsLayout
        textView.layoutSubtreeIfNeeded()
        if !laysOutItself {
            followTopLine()
        }
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        takeInLayout()
    }

    /// AppKit counts what is in the fade as in view, so it leaves a match or the caret there.
    private func bringOutOfFade(_ range: NSRange) {
        guard fade > 0 else { return }
        // A range that starts further up is one that reaches into view from there.
        guard let line = lineFrame(at: range.location), line.maxY > openRect.minY,
              line.minY < openRect.minY + fade - Self.tolerance
        else { return }
        scroll(toY: line.minY - fade)
    }

    // MARK: Changes

    /// Runs `adjust`, which may reflow the text, and puts about the same words back at the top. Also for
    /// when the view already has another size, with `adjust` for what has to follow from that. The text
    /// may then have reflowed and AppKit may have scrolled, so where lines and the view are now says
    /// nothing about what was in view.
    func keepPlaceThroughReflow(_ adjust: () -> Void) {
        guard keptPlace == nil, var anchor = topLine?.resizeAnchor ?? lastAnchor else {
            adjust()
            return
        }
        anchor.followsLineHeight = true
        adjust()
        restore(anchor)
        topLine?.resizeAnchor = anchor
    }

    /// Runs a change to how the whole text looks. Such changes come many to a second while a slider is
    /// dragged, and estimating a long document takes longer than showing what is in view, so that
    /// waits until they stop.
    func restyle(_ change: () -> Void) {
        estimatedWidth = nil
        restyling?.cancel()
        restyling = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            self?.restyling = nil
            self?.takeInLayout()
        }
        keepPlaceThroughReflow(change)
    }

    /// Call before each replacement made in the change that `keepPlace` runs.
    func textWillChange(_ edit: TextEdit) {
        guard let place = keptPlace, let text = textView.textStorage?.mutableString else { return }
        // At the start of the document, what is put there is to be seen.
        guard place.offset > 0 || place.distance > Self.tolerance - place.margin else { return }
        keptPlace?.offset = edit.newLocation(ofLineAt: place.offset, in: text)
    }

    /// Call right after every change to the text.
    func textDidChange(_ change: TextChange) {
        topLine?.resizeAnchor = nil
        keptResizeAnchor = nil
        if let line = topLine, change.range.location < line.offset {
            topLine = change.range.upperBound <= line.offset ? line : nil
            topLine?.offset += change.lengthDelta
        }
        guard estimatedWidth == textWidth else {
            estimateHeights()
            return
        }
        heights.replaceLines(touching: change.range) { lines in
            estimateLines?(NSRange(location: lines.location, length: lines.length + change.lengthDelta)) ?? []
        }
    }

    /// Call when the blocks of the lines in `range` have changed, which makes their heights out of date
    /// even where they were measured.
    func estimateHeights(of range: NSRange) {
        heights.estimateAgain(range) { estimateLines?($0) ?? [] }
    }

    /// Call when lines are to be shown in another way than before.
    func estimateHeights() {
        guard let text = textView.textStorage else { return }
        estimatedWidth = textWidth
        heights = LineHeights()
        heights.replaceLines(touching: NSRange(location: 0, length: 0)) { _ in
            estimateLines?(NSRange(location: 0, length: text.length)) ?? []
        }
    }

    // MARK: Place

    struct ScrollAnchor {
        var offset: Int
        /// How far the top of the view is below the top of the anchored line.
        var distance: CGFloat
        /// How tall the line was.
        var height: CGFloat = 0
        /// How much empty space was above the text.
        var margin: CGFloat = 0
        /// Whether the text is to be as far into the line as it was in proportion to its height, which
        /// after a reflow is about the same words.
        var followsLineHeight = false

        func distance(inLineOfHeight newHeight: CGFloat, below newMargin: CGFloat) -> CGFloat {
            let (old, new) = distance > 0 ? (height, newHeight) : (margin, newMargin)
            let distance = followsLineHeight && old > 0 ? distance * new / old : distance
            return min(distance, max(newHeight - 1, 0))
        }
    }

    private struct TopLine {
        var offset: Int
        var minY: CGFloat
        var height: CGFloat
        var margin: CGFloat
        /// The top of the view when the line was there.
        var visibleTop: CGFloat
        /// What a resize was to show here, until the view is scrolled. A wider or taller view may not
        /// get that far down, but a later resize can.
        var resizeAnchor: ScrollAnchor?
    }

    private func scrollAnchor() -> ScrollAnchor? {
        // Invalidated lines have no frames until they are laid out again.
        layOut()
        return lastAnchor
    }

    /// What was at the top after the last layout.
    private var lastAnchor: ScrollAnchor? {
        topLine.map { ScrollAnchor(offset: $0.offset, distance: $0.visibleTop - $0.minY, height: $0.height, margin: $0.margin) }
    }

    private func restore(_ anchor: ScrollAnchor) {
        guard let layoutManager = textView.textLayoutManager,
              let storage = textView.textStorage,
              let location = location(at: min(max(anchor.offset, 0), storage.length))
        else { return }
        // Laying out the viewport can move the anchored line again, and the text view applies offset
        // corrections of its own during that pass, so repeat until the line stays where it was put.
        var viewportIsLaidOut = false
        for _ in 0..<4 {
            layoutManager.ensureLayout(for: NSTextRange(location: location))
            guard let fragment = layoutManager.textLayoutFragment(for: location) else { return }
            let minY = fragment.layoutFragmentFrame.minY
            let height = fragment.layoutFragmentFrame.height
            let distance = anchor.distance(inLineOfHeight: height, below: spaceAboveText)
            let target = clampedOffset(minY + textView.textContainerOrigin.y + distance - fade)
            topLine = TopLine(
                offset: offset(of: fragment.rangeInElement.location),
                minY: minY,
                height: height,
                margin: spaceAboveText,
                visibleTop: target + fade - textView.textContainerOrigin.y
            )
            if abs(openRect.minY - target) >= Self.tolerance {
                scroll(toY: target)
            } else if viewportIsLaidOut {
                break
            }
            layOut()
            viewportIsLaidOut = true
        }
    }

    private func followTopLine() {
        guard keptPlace == nil, let layoutManager = textView.textLayoutManager else { return }
        var isWhereItWas = false
        for _ in 0..<8 {
            // After a jump to elsewhere the line has nothing to do with what is in view.
            guard let line = topLine, abs(visibleTop - line.visibleTop) <= viewHeight,
                  let location = location(at: line.offset),
                  let before = laidOutFragment(at: location)
            else { return }
            // TextKit puts off moving lines until it is asked what is at a point below them, and may
            // lay out more to answer that, which moves them again. Once the text has reflowed and the
            // line is far from where it was, answering can mean laying out thousands of lines.
            let atTop = abs(before.layoutFragmentFrame.minY - line.minY) <= viewHeight
                ? layoutManager.textLayoutFragment(for: CGPoint(x: 0, y: max(visibleTop, 0)))
                : nil
            guard let fragment = laidOutFragment(at: location) else { return }
            let minY = fragment.layoutFragmentFrame.minY
            if abs(minY - line.minY) >= Self.tolerance {
                topLine?.minY = minY
                topLine?.visibleTop += minY - line.minY
                let target = openRect.minY + minY - line.minY
                // The text view gets its new height only at the end of a layout.
                if textView.frame.height < target + viewHeight {
                    textView.setFrameSize(NSSize(width: textView.frame.width, height: target + viewHeight))
                }
                scroll(toY: target)
                isWhereItWas = false
            } else if isWhereItWas || atTop === fragment {
                return
            } else {
                isWhereItWas = true
            }
        }
    }

    // MARK: Heights

    /// Takes the heights of the lines in view from the layout that was just made.
    private func takeInLayout() {
        guard let layoutManager = textView.textLayoutManager,
              let viewport = layoutManager.textViewportLayoutController.viewportRange
        else { return }
        if estimatedWidth != textWidth, !textView.inLiveResize, restyling == nil {
            estimateHeights()
        }
        let visibleTop = visibleTop
        var top: NSTextLayoutFragment?
        layoutManager.enumerateTextLayoutFragments(from: viewport.location, options: []) { fragment in
            guard fragment.rangeInElement.location.compare(viewport.endLocation) == .orderedAscending else { return false }
            let frame = fragment.layoutFragmentFrame
            heights.setHeight(frame.height, ofLineAt: offset(of: fragment.rangeInElement.location))
            if top == nil, frame.maxY > visibleTop + Self.tolerance {
                top = fragment
            }
            return true
        }
        let isScrolled = topLine.map { abs(visibleTop - $0.visibleTop) > Self.tolerance } ?? true
        topLine = top.map {
            TopLine(
                offset: offset(of: $0.rangeInElement.location),
                minY: $0.layoutFragmentFrame.minY,
                height: $0.layoutFragmentFrame.height,
                margin: spaceAboveText,
                visibleTop: visibleTop,
                resizeAnchor: isScrolled ? nil : topLine?.resizeAnchor
            )
        }
        scroller.update()
        onLayout?()
    }

    /// Where reading starts, in the coordinates of the text.
    private var visibleTop: CGFloat {
        openRect.minY + fade - textView.textContainerOrigin.y
    }

    private var fade: CGFloat { scrollView.topFadeHeight }

    /// How much of the space above the text shows below the fade at the start of the document.
    private var spaceAboveText: CGFloat { textView.textContainerInset.height - fade }

    private var textWidth: CGFloat { textView.textContainer?.size.width ?? 0 }

    private var viewHeight: CGFloat { openRect.height }

    private var contentHeight: CGFloat {
        heights.total + 2 * textView.textContainerInset.height
    }

    private var scrollerPosition: DocumentScroller.Position? {
        guard let topLine, contentHeight > 0 else { return nil }
        let hidden = contentHeight - viewHeight
        let top = heights.top(ofLineAt: topLine.offset) + visibleTop - topLine.minY + spaceAboveText
        // Past either end, the knob gets shorter.
        let overshoot = max(-top, top - max(hidden, 0), 0)
        return DocumentScroller.Position(
            value: hidden > 0 ? min(max(top / hidden, 0), 1) : 0,
            proportion: min(max((viewHeight - overshoot) / contentHeight, 0), 1)
        )
    }

    private func scroll(toScrollerValue value: Double) {
        measureLastViewful()
        guard value < 1 else {
            // Further down the last line than any view goes, so that the end of the document stops it.
            let last = (textView.textStorage?.length ?? 0) - 1
            restore(ScrollAnchor(offset: last, distance: .greatestFiniteMagnitude))
            return
        }
        let top = value * (contentHeight - viewHeight) - spaceAboveText
        let line = heights.line(at: top)
        restore(ScrollAnchor(offset: line.offset, distance: top - line.top))
    }

    /// The knob's travel ends at the real end of the document, so it has to lead there over heights that
    /// are as real.
    private func measureLastViewful() {
        guard let layoutManager = textView.textLayoutManager else { return }
        var measured: CGFloat = 0
        layoutManager.enumerateTextLayoutFragments(
            from: layoutManager.documentRange.endLocation, options: [.reverse, .ensuresLayout]
        ) { fragment in
            let height = fragment.layoutFragmentFrame.height
            heights.setHeight(height, ofLineAt: offset(of: fragment.rangeInElement.location))
            measured += height
            return measured < viewHeight
        }
    }

    // MARK: Helpers

    private func clampedOffset(_ y: CGFloat) -> CGFloat {
        min(max(y, 0), max(textView.frame.height - viewHeight, 0))
    }

    private func laidOutFragment(at location: any NSTextLocation) -> NSTextLayoutFragment? {
        textView.textLayoutManager?.ensureLayout(for: NSTextRange(location: location))
        return textView.textLayoutManager?.textLayoutFragment(for: location)
    }

    private func location(at offset: Int) -> (any NSTextLocation)? {
        textView.textContentStorage?.location(at: offset)
    }

    private func offset(of location: any NSTextLocation) -> Int {
        textView.textContentStorage?.offset(of: location) ?? 0
    }
}
