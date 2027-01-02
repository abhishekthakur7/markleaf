import AppKit
import MarkdownCore

/// One scrollable text view that can show a markdown document in any of the markdown `EditorMode`s,
/// or another text as it is written.
///
/// The text storage always holds the raw text. What is drawn for each line is produced on demand
/// by `LineStyler`, and TextKit 2 only asks for lines near the viewport, so the cost of styling
/// follows what is on screen rather than the size of the document.
@MainActor
final class MarkdownPane: NSObject {
    let scrollView: PageScrollView
    let textView: MarkdownTextView
    let viewport: TextViewport
    /// Shared by the panes of a document, though only an editable one adds to it.
    let history: UndoManager
    private var mode: EditorMode
    /// The styler's may be an older one, which for the kind of document shown looks the same.
    private var style: DocumentStyle

    var onEdit: ((TextEdit) -> Void)?
    var onScroll: (() -> Void)?
    /// Called with each reparse that is taken in, how many edits it covers, and the text it describes.
    var onReparse: ((Reparse, _ edits: Int, _ text: NSString) -> Void)?

    let youTube: YouTubeAccess
    private let parse: LiveParse
    private let styler: LineStyler
    private var embeds: EmbedStore { styler.embeds }
    private var reveal = SyntaxReveal()
    private let releaser: LineReleaser
    private var pendingInvalidation: NSRange?
    private var hasUnfinishedEdit = false
    private var isApplyingExternalChange = false
    private var observers: [any NSObjectProtocol] = []

    init(mode: EditorMode, style: DocumentStyle, history: UndoManager, youTube: YouTubeAccess) {
        self.mode = mode
        self.style = style
        self.history = history
        self.youTube = youTube
        let textView = MarkdownTextView(usingTextLayoutManager: true)
        styler = LineStyler(style: style, isDark: textView.effectiveAppearance.isDark, youTube: youTube)
        guard let storage = textView.textStorage else {
            fatalError("The text view has no storage")
        }
        self.textView = textView
        scrollView = PageScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.documentView = textView
        viewport = TextViewport(scrollView: scrollView, textView: textView)
        parse = LiveParse(of: storage)
        releaser = LineReleaser(storage: storage, viewport: viewport)
        super.init()
        configureTextView()
        observeEnvironment()
        applyModeSettings()
    }

    isolated deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    var text: String { textView.string }
    var document: ParsedDocument { parse.document }
    var kind: DocumentKind { mode.kind }

    // MARK: View

    /// What to put on screen.
    var view: NSView { scrollView }

    var hasKeyboard: Bool {
        (textView.window?.firstResponder as? NSView)?.isDescendant(of: view) ?? false
    }

    /// Unlike `hasKeyboard`, not so while the find bar has it.
    var isBeingTypedIn: Bool {
        textView.window?.firstResponder === textView
    }

    func takeKeyboard() {
        textView.window?.makeFirstResponder(textView)
    }

    var topFadeHeight: CGFloat {
        get { scrollView.topFadeHeight }
        set { viewport.keepPlaceThroughReflow { scrollView.topFadeHeight = newValue } }
    }

    /// How far the column of text would be from the sides of the view, if it were `width` wide.
    func leadingMargin(forWidth width: CGFloat, measures: PageMeasures) -> CGFloat {
        let scrollBar = scrollView.frame.width - viewport.openRect.width
        return PageLayout(width: width - scrollBar, measures: measures, isSource: false).inset.width
    }

    // MARK: Place

    /// Called after each layout, which every scroll and every change leads to.
    var onLayout: (() -> Void)? {
        get { viewport.onLayout }
        set { viewport.onLayout = newValue }
    }

    /// Where the line at the top of the view starts. Lays out first.
    var currentTopLineOffset: Int { viewport.currentTopLineOffset }

    /// Like `currentTopLineOffset`, but as of the last layout instead of making one.
    var lastTopLineOffset: Int? { viewport.lastTopLineOffset }

    func scrollToCharacter(_ offset: Int) {
        viewport.scrollToCharacter(offset)
    }

    // MARK: Content

    /// Replaces the document with another one, whose relative paths resolve against `baseURL`.
    func setContent(text: String, document: ParsedDocument, mode newMode: EditorMode, baseURL: URL?) {
        embeds.reset(to: EmbedContext(baseURL: baseURL))
        mode = newMode
        if styler.style != style {
            styler.style = style
        }
        applyModeSettings()
        replaceText(with: text, parsedAs: document)
        // What is typed into an empty line is set as the kind of document has it.
        applyTheme()
    }

    /// Has the relative paths of the text shown resolve against `baseURL`.
    func setBaseURL(_ baseURL: URL?) {
        viewport.keepPlace {
            embeds.reset(to: EmbedContext(baseURL: baseURL))
            embeds.update(for: document, text: text as NSString)
            invalidateDisplay()
        }
    }

    /// Runs `replace`, which has `newer`, a later version of the text, take the place of the one shown,
    /// and leaves the line at the top of the view and the selection as near to where they were as that
    /// allows.
    func keepPlace(into newer: String, _ replace: () -> Void) {
        let old = text as NSString
        let edit = TextEdit(turning: old as String, into: newer)
        let selection = textView.selectedRange()
        let start = edit.newLocation(of: selection.location, in: old, becoming: newer as NSString)
        let end = edit.newLocation(of: selection.upperBound, in: old, becoming: newer as NSString)
        viewport.keepPlace {
            viewport.textWillChange(edit)
            replace()
            // Lines that became fewer can put the end before the start.
            textView.setSelectedRange(NSRange(location: start, length: max(end - start, 0)))
        }
    }

    /// Replaces the document with the one `other` shows, taking over its embeds.
    func setContent(takingOver other: MarkdownPane) {
        takeEmbeds(from: other)
        replaceText(with: other.text, parsedAs: other.document)
    }

    /// Takes over the embeds of `other`, which shows the same text, so that each block goes on showing
    /// what it did. `other` has none until it takes them back, and is to show source meanwhile.
    func takeEmbeds(from other: MarkdownPane) {
        embeds.takeAttachments(from: other.embeds)
    }

    private func replaceText(with text: String, parsedAs document: ParsedDocument) {
        isApplyingExternalChange = true
        show(document, of: text as NSString)
        reveal = SyntaxReveal()
        textView.string = text
        isApplyingExternalChange = false
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        viewport.scroll(toY: 0)
        embeds.viewDidMove()
    }

    func performFind(_ action: NSTextFinder.Action) {
        let item = NSMenuItem()
        item.tag = action.rawValue
        textView.performTextFinderAction(item)
    }

    /// Replays edits made elsewhere, together with the reparse of this document that they lead to.
    func apply(_ edits: [TextEdit], reparse: Reparse) {
        guard let storage = textView.textStorage else { return }
        viewport.keepPlace {
            // Before the text changes, so that the new lines are estimated from the parse of them.
            let update = parse.take(reparse)
            isApplyingExternalChange = true
            textView.textContentStorage?.performEditingTransaction {
                for edit in edits {
                    viewport.textWillChange(edit)
                    storage.replaceCharacters(in: edit.range, with: edit.replacement)
                }
            }
            isApplyingExternalChange = false
            // The lines of each edit were estimated before the ones after it had put the text where the
            // parse has it.
            if edits.count > 1 {
                for range in edits.writtenRanges {
                    viewport.estimateHeights(of: range)
                }
            }
            follow(update, covering: edits.count)
            finishEdit()
        }
    }

    /// Switches mode, keeping the text at the top of the view in place.
    ///
    /// Pass `document` when a current parse is already at hand; otherwise one is made if needed.
    func setMode(_ newMode: EditorMode, document newDocument: ParsedDocument? = nil) {
        viewport.keepPlace {
            if let newDocument {
                show(newDocument, of: text as NSString)
            } else if newMode.isRendered, parse.isOutdated {
                show(MarkdownParser.parse(text), of: text as NSString)
            }
            let switchesRendering = mode.isRendered != newMode.isRendered
            mode = newMode
            applyModeSettings()
            if switchesRendering {
                viewport.estimateHeights()
            }
            moveReveal()
            invalidateDisplay()
        }
    }

    /// Shows the same text in another style, keeping what is at the top of the view there.
    func setStyle(_ newStyle: DocumentStyle) {
        style = newStyle
        guard !newStyle.looks(like: styler.style, for: mode.kind) else { return }
        viewport.restyle {
            styler.style = newStyle
            applyTheme()
            styler.fit = updateInsets()
            invalidateDisplay()
        }
    }

    /// Text follows the appearance by itself; diagrams have to be made again.
    private func appearanceDidChange() {
        let isDark = textView.effectiveAppearance.isDark
        guard isDark != styler.isDark else { return }
        styler.isDark = isDark
        viewport.keepPlace { invalidateDisplay() }
        embeds.viewDidMove()
    }

    private func show(_ newDocument: ParsedDocument, of text: NSString) {
        parse.replace(with: newDocument)
        embeds.update(for: newDocument, text: text)
    }

    /// Takes in what a reparse changed. It is drawn once the edit is finished.
    private func follow(_ update: ParseUpdate, covering edits: Int) {
        guard let storage = textView.textStorage else { return }
        let reparse = update.reparse
        hasUnfinishedEdit = true
        if let reshaped = update.reshaped {
            viewport.estimateHeights(of: reshaped)
        }
        embeds.update(for: reparse, text: storage.mutableString)
        onReparse?(reparse, edits, storage.mutableString)
        // Without a block that changed, one may be gone from between two others.
        let changed = reparse.document.rangeWithSpacing(
            around: reparse.changedRange ?? NSRange(location: reparse.change.range.location, length: 0),
            of: storage.mutableString
        )
        invalidateWhenEditIsFinished(changed)
    }

    private func invalidateWhenEditIsFinished(_ range: NSRange) {
        pendingInvalidation = pendingInvalidation.map { NSUnionRange($0, range) } ?? range
    }

    // MARK: Setup

    private func configureTextView() {
        textView.autoresizingMask = [.width, .height]
        textView.delegate = self
        textView.textStorage?.delegate = self
        textView.textContentStorage?.delegate = self
        textView.textLayoutManager?.delegate = self

        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.textContainer?.lineFragmentPadding = 0
        textView.font = styler.theme.body.font
        scrollView.drawsBackground = true
        applyTheme()
        textView.appearanceDidChange = { [weak self] in self?.appearanceDidChange() }
        textView.takesClick = { [weak self] in self?.toggleCheckbox(at: $0) ?? false }
        textView.willShowMatch = { [weak self] in self?.finderWillShow($0) }

        embeds.visibleRange = { [weak self] in
            guard let self, mode.isRendered else { return nil }
            return viewport.linesInView(margin: 0)
        }
        viewport.estimateLines = { [weak self] in self?.estimateLines(in: $0) ?? [] }
        embeds.onChange = { [weak self] range in
            self?.viewport.keepPlace { self?.invalidateDisplay(range) }
        }
        releaser.invalidateDisplay = { [weak self] in self?.invalidateDisplay($0) }
        parse.onCorrection = { [weak self] correction in
            self?.follow(correction, covering: 0)
            self?.finishEdit()
        }
    }

    private func observeEnvironment() {
        let center = NotificationCenter.default
        scrollView.contentView.postsBoundsChangedNotifications = true
        observers = [
            center.addObserver(
                forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.onScroll?()
                    self?.embeds.viewDidMove()
                    self?.releaser.releaseIfNeeded()
                }
            },
            center.addObserver(
                forName: NSView.frameDidChangeNotification, object: scrollView.contentView, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.viewDidResize() }
            },
        ]
        // A sidebar over the scroll view takes room from the page, and the find bar moves what is at
        // the top, without changing the frame.
        scrollView.coverDidChange = { [weak self] in self?.viewDidResize() }
    }

    private func viewDidResize() {
        viewport.keepPlaceThroughReflow { fitToWidth() }
    }

    private func applyTheme() {
        let theme = styler.theme
        textView.backgroundColor = theme.page
        scrollView.backgroundColor = theme.page
        textView.insertionPointColor = theme.caret
        textView.selectedTextAttributes = [.backgroundColor: theme.selection]
        textView.typingAttributes = mode.kind == .plainText ? theme.plainAttributes : theme.body.attributes
    }

    private func applyModeSettings() {
        let isEditable = mode.isEditable
        // A find bar goes on offering Replace once the text can no longer be edited, until it is reopened.
        let reopensFindBar = !isEditable && textView.isEditable && scrollView.isFindBarVisible
        // Showing the bar gives it the keyboard, which is not to be taken from outside the pane.
        let elsewhere = reopensFindBar && !hasKeyboard ? textView.window?.firstResponder : nil
        if reopensFindBar { performFind(.hideFindInterface) }
        textView.isEditable = isEditable
        if reopensFindBar { performFind(.showFindInterface) }
        if let elsewhere { textView.window?.makeFirstResponder(elsewhere) }
        fitToWidth()
    }

    /// Code, tables and pictures reach past the column only where there is room for all of it, as
    /// where the column is on the page is part of how each line is rendered.
    private func fitToWidth() {
        let fit = updateInsets()
        guard fit != styler.fit else { return }
        styler.fit = fit
        invalidateDisplay()
    }

    /// Returns how the text fits the page as it is now.
    private func updateInsets() -> PageFit {
        let measures = styler.theme.measures(of: mode.kind)
        let width = viewport.openRect.width
        let page = PageLayout(width: width, measures: measures, isSource: mode == .source)
        if textView.textContainerInset != page.inset {
            textView.textContainerInset = page.inset
        }
        let column = width - 2 * (page.inset.width + page.outset)
        return PageFit(outset: page.outset, column: column, theme: styler.theme)
    }

    /// Checks or unchecks the task whose checkbox is at `point`, if one is and the text can be edited.
    private func toggleCheckbox(at point: CGPoint) -> Bool {
        let point = CGPoint(x: point.x - textView.textContainerOrigin.x, y: point.y - textView.textContainerOrigin.y)
        guard mode == .live, let contentStorage = textView.textContentStorage,
              let fragment = textView.textLayoutManager?.textLayoutFragment(for: CGPoint(x: 0, y: point.y)),
              let checkbox = (fragment as? DecoratedLayoutFragment)?.checkbox(at: point)
        else { return false }
        let line = contentStorage.offset(of: fragment.rangeInElement.location)
        let mark = NSRange(location: line + checkbox.tickLocation, length: 1)
        let replacement = checkbox.isChecked ? " " : "x"
        textView.breakUndoCoalescing()
        guard textView.shouldChangeText(in: mark, replacementString: replacement) else { return true }
        textView.textStorage?.replaceCharacters(in: mark, with: replacement)
        textView.didChangeText()
        return true
    }

    // MARK: Display

    /// Reveals what the mode and the selection call for, and returns what has to be drawn again for that.
    @discardableResult
    private func moveReveal() -> [NSRange] {
        guard let storage = textView.textStorage else { return [] }
        let selection = mode == .live ? textView.selectedRange() : nil
        return reveal.move(to: selection, in: storage.mutableString, parsedAs: document)
    }

    private func updateReveal() {
        let changed = moveReveal()
        guard !changed.isEmpty else { return }
        viewport.keepPlace {
            for range in changed {
                invalidateDisplay(range)
            }
        }
    }

    private func finderWillShow(_ match: NSRange) {
        guard mode.isRendered else { return }
        revealMatch(isOutOfSight(match) ? match : nil)
    }

    /// Whether any of `range` is in syntax that is hidden, or in a block that an embed stands for.
    private func isOutOfSight(_ range: NSRange) -> Bool {
        document.blocks(overlapping: range).contains { block in
            embeds.attachment(forBlockAt: block.range.location) != nil
                || block.replacements.contains { NSIntersectionRange($0.range, range).length > 0 }
        }
    }

    private func revealMatch(_ match: NSRange?) {
        let top = viewport.currentTopLineOffset
        reveal.match = match
        updateReveal()
        // A line that an embed takes the place of again has no room of its own, so the place is the embed's.
        if let block = document.blocks(overlapping: NSRange(location: top, length: 1)).first,
           block.range.location < top, !reveal.includes(block),
           embeds.attachment(forBlockAt: block.range.location) != nil {
            viewport.scrollToCharacter(block.range.location)
        }
    }

    private func invalidateDisplay() {
        invalidateDisplay(NSRange(location: 0, length: textView.textStorage?.length ?? 0))
    }

    /// Makes TextKit ask again for the lines in `range`, without changing the text.
    private func invalidateDisplay(_ range: NSRange) {
        guard let storage = textView.textStorage else { return }
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: storage.length))
        guard clamped.length > 0 else { return }
        // Reporting an attribute edit is what makes the content storage drop its cached lines;
        // invalidating layout alone redraws the old ones.
        textView.textContentStorage?.performEditingTransaction {
            storage.edited(.editedAttributes, range: clamped, changeInLength: 0)
        }
        textView.needsLayout = true
        textView.needsDisplay = true
    }

    private func estimateLines(in range: NSRange) -> [LineHeights.Line] {
        guard let text = textView.textStorage?.mutableString, let container = textView.textContainer else { return [] }
        if range.length == text.length {
            parse.heightsWereEstimated()
        }
        return styler.estimatedLines(in: range, of: text, parsedAs: document, mode: mode, width: container.size.width)
    }

    private func finishEdit() {
        guard hasUnfinishedEdit else { return }
        hasUnfinishedEdit = false
        viewport.keepPlace {
            if let range = pendingInvalidation {
                pendingInvalidation = nil
                invalidateDisplay(range)
            }
            updateReveal()
        }
    }
}

// MARK: - TextKit

extension MarkdownPane: @preconcurrency NSTextContentStorageDelegate {
    func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        guard let storage = textContentStorage.textStorage else { return nil }
        releaser.lineWasBuilt()
        return styler.paragraph(for: range, of: storage.mutableString, parsedAs: document, mode: mode, reveal: reveal)
    }
}

extension MarkdownPane: @preconcurrency NSTextLayoutManagerDelegate {
    func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: any NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        styler.layoutFragment(for: textElement)
    }
}

extension MarkdownPane: @preconcurrency NSTextStorageDelegate {
    func textStorage(
        _ textStorage: NSTextStorage,
        didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        let replaced = NSRange(location: editedRange.location, length: editedRange.length - delta)
        let change = TextChange(range: replaced, newLength: editedRange.length)
        // Several edits can be made before they are drawn, as when one step of undo holds them.
        pendingInvalidation = pendingInvalidation.map(change.newRange(of:))
        // Parsed first, so that the new lines are estimated from the parse of them.
        let update = !isApplyingExternalChange && mode == .live ? parse.follow(change) : nil
        viewport.textDidChange(change)
        let restyled = styler.textDidChange(change, in: textStorage.mutableString)
        reveal.textDidChange(change)
        guard !isApplyingExternalChange else { return }

        let edit = TextEdit(range: replaced, replacement: textStorage.mutableString.substring(with: editedRange))
        if let update {
            follow(update, covering: 1)
        } else {
            parse.markOutdated()
            if let restyled {
                // All the way down, as TextKit keeps lines that it built for what was in view before.
                invalidateWhenEditIsFinished(NSRange(location: restyled, length: textStorage.length - restyled))
            }
        }

        hasUnfinishedEdit = true
        onEdit?(edit)
        // `textDidChange` normally finishes the edit; this covers changes that never report one.
        DispatchQueue.main.async { [weak self] in
            self?.finishEdit()
        }
    }
}

extension MarkdownPane: NSTextViewDelegate {
    func undoManager(for view: NSTextView) -> UndoManager? { history }

    func textDidChange(_ notification: Notification) {
        finishEdit()
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        guard !hasUnfinishedEdit, let storage = textView.textStorage else { return }
        // The finder, where it selects a match, does so before it shows it.
        if reveal.isMatchLeft(by: textView.selectedRange(), in: storage.mutableString, parsedAs: document) {
            revealMatch(nil)
        } else {
            updateReveal()
        }
    }
}
