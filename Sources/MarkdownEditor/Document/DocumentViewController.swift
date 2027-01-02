import AppKit
import MarkdownCore

/// Shows one document, markdown or plain text, for reading or editing.
///
/// Reading is the default. Editing markdown is live (rendered in place) for a document that has up to
/// `liveEditLineLimit` lines when editing starts, and plain source beside a rendered preview above that.
/// Plain text is shown as it is written and edited in place.
@MainActor
public final class DocumentViewController: NSViewController {
    public enum Presentation: Sendable {
        case reading, editing
    }

    private let liveEditLineLimit: Int
    private var presentation: Presentation = .reading
    /// Called after every change the user makes to the text.
    public var onChange: (() -> Void)?
    /// Changing it restyles the open document in place and keeps the reading position.
    public var style = DocumentStyle(design: .native) {
        didSet {
            primary.setStyle(style)
            preview?.setStyle(style)
            measureLeadingPage()
        }
    }
    public let outline = DocumentOutline()
    /// How far below what covers the top of the view, a toolbar or the find bar, the document fades
    /// out. The scroll bars start below that, and what is gone to is put below it.
    public var topFadeHeight: CGFloat = 0 {
        didSet { fadeTops() }
    }

    let primary: MarkdownPane
    var preview: MarkdownPane? { synchronizer?.preview }
    private var synchronizer: PreviewSynchronizer? {
        didSet {
            measureLeadingPage()
            fadeTops()
        }
    }
    private let leadingPage = LeadingPage()
    private let history = DocumentHistory()
    private let transitions = OneAtATime()
    private let splitView = PageSplitView()
    private let currentSectionUpdate = OncePerTurn()

    /// Live editing costs each keystroke time in proportion to the size of the document. At this
    /// size that is about half a frame at 60 Hz.
    nonisolated static let defaultLiveEditLineLimit = 75_000

    public convenience init() {
        self.init(liveEditLineLimit: Self.defaultLiveEditLineLimit)
    }

    init(liveEditLineLimit: Int, youTube: YouTubeAccess = .live) {
        self.liveEditLineLimit = liveEditLineLimit
        primary = MarkdownPane(mode: .read, style: style, history: history, youTube: youTube)
        super.init(nibName: nil, bundle: nil)
        measureLeadingPage()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    public var text: String { primary.text }

    public override var undoManager: UndoManager? { history }

    /// Takes `undo:` and `redo:` for a list of the document's sections and the like, so that they stay the
    /// document's while such a view has the keyboard.
    public var undoTarget: AnyObject { history }

    public override func loadView() {
        splitView.frame = NSRect(x: 0, y: 0, width: 900, height: 640)
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.addArrangedSubview(primary.view)
        view = splitView
        primary.onEdit = { [weak self] edit in
            if let self, let synchronizer {
                synchronizer.record(edit)
                outline.textRanAhead(by: edit.change)
            }
            self?.onChange?()
        }
        keepOutlineCurrent(with: primary)
        primary.onLayout = { [weak self] in
            self?.updateCurrentSection()
        }
        primary.onScroll = { [weak self] in
            self?.synchronizer?.syncScroll()
        }
    }

    /// Replaces the document and presents it for reading. `baseURL` is the folder that relative image and video paths resolve against.
    /// With `keepingPlace`, `text` is a newer version of what is shown, and the reader stays where they were in it.
    public func load(text: String, kind: DocumentKind = .markdown, baseURL: URL?, keepingPlace: Bool = false) async {
        // What is on screen is given up, though it stays there while the new text is read.
        history.removeAllActions()
        loadViewIfNeeded()
        await transitions.run {
            await present(.reading, takingKeyboard: false)
            let document = kind == .markdown ? await Self.parse(text) : ParsedDocument()
            let headings = Task.detached(priority: .userInitiated) {
                HeadingReader(text: text as NSString).items(among: document.blocks)
            }
            outline.replace(with: [])
            // The source can be typed in until reading is presented.
            history.removeAllActions()
            let mode: EditorMode = kind == .markdown ? .read : .plain(isEditable: false)
            let show = { self.primary.setContent(text: text, document: document, mode: mode, baseURL: baseURL) }
            if keepingPlace {
                primary.keepPlace(into: text, show)
            } else {
                show()
            }
            measureLeadingPage()
            outline.replace(with: await headings.value)
            updateCurrentSection()
        }
    }

    /// Has relative paths resolve against `baseURL` from now on, for a document whose file has moved.
    public func move(to baseURL: URL?) {
        // The preview has the embeds while there is one, and hands them back with the folder they go by.
        (preview ?? primary).setBaseURL(baseURL)
    }

    /// Puts the heading's line at the top of the view, below any fade, or as near to it as the end of the
    /// document allows.
    public func scroll(to item: DocumentOutline.Item) {
        guard let heading = outline.find(item) else { return }
        primary.scrollToCharacter(heading.location)
        outline.choose(heading.id, top: primary.currentTopLineOffset)
    }

    /// Does what the Find menu asks with the text view's own find bar. That is in the pane that has the
    /// keyboard, except that replacing is in the one that can be edited.
    public func performFind(_ action: NSTextFinder.Action) {
        var pane = primary
        if action != .showReplaceInterface, let preview, preview.hasKeyboard {
            pane = preview
        }
        pane.performFind(action)
    }

    /// How much room is clear of text at the leading edge of the view when it is `width` wide, for
    /// what a window lays over it there. The answer is observable, and cheap enough to ask for at each
    /// step of a resize.
    public func leadingMargin(forWidth width: CGFloat) -> CGFloat {
        guard let measures = leadingPage.measures else { return 0 }
        return primary.leadingMargin(forWidth: width, measures: measures)
    }

    /// Gives the document's text the keyboard, if it is in a window.
    public func takeKeyboard() {
        primary.takeKeyboard()
    }

    /// Requests made while an earlier one, or a `load`, is still under way take effect after it.
    /// `takingKeyboard` is for a change the reader asks for, which gives the document the keyboard.
    /// Without it the document has the keyboard afterwards only if its text had it before.
    public func setPresentation(_ newPresentation: Presentation, takingKeyboard: Bool = true) async {
        await transitions.run { await present(newPresentation, takingKeyboard: takingKeyboard) }
    }

    private func present(_ newPresentation: Presentation, takingKeyboard: Bool) async {
        guard newPresentation != presentation else { return }
        presentation = newPresentation
        history.isOffered = newPresentation == .editing
        // Asked now, as leaving the preview takes its text view out of the window.
        let hadKeyboard = primary.isBeingTypedIn || preview?.isBeingTypedIn == true
        // Set if the preview is shown or hidden. That changes the width, which reflows the text.
        var place: TextViewport.ScrollAnchor?
        switch newPresentation {
        case _ where primary.kind == .plainText:
            primary.setMode(.plain(isEditable: newPresentation == .editing))
        case .editing where MarkdownParser.lineCount(of: primary.text) <= liveEditLineLimit:
            primary.setMode(.live)
        case .editing:
            place = primary.viewport.place
            showPreview()
            primary.setMode(.source)
        case .reading:
            let document = await synchronizer?.finish()
            // The view can be scrolled until then.
            if synchronizer != nil { place = primary.viewport.place }
            hidePreview()
            primary.setMode(.read, document: document)
        }
        if let place {
            splitView.layoutSubtreeIfNeeded()
            primary.viewport.show(place)
            preview?.viewport.show(place)
        }
        if takingKeyboard || hadKeyboard {
            primary.takeKeyboard()
        }
    }

    private func showPreview() {
        let synchronizer = PreviewSynchronizer(source: primary, style: style)
        splitView.addArrangedSubview(synchronizer.preview.view)
        splitView.layoutSubtreeIfNeeded()
        splitView.setPosition(splitView.safeAreaRect.midX, ofDividerAt: 0)
        keepOutlineCurrent(with: synchronizer.preview)
        self.synchronizer = synchronizer
    }

    private func hidePreview() {
        preview?.view.removeFromSuperview()
        synchronizer = nil
    }

    private func measureLeadingPage() {
        leadingPage.measures = synchronizer == nil ? PageMeasures(for: style, kind: primary.kind) : nil
    }

    private func fadeTops() {
        splitView.dividerStaysBelowCover = topFadeHeight > 0
        for pane in [primary, preview].compactMap({ $0 }) {
            pane.topFadeHeight = topFadeHeight
        }
    }

    private func keepOutlineCurrent(with pane: MarkdownPane) {
        pane.onReparse = { [weak self] reparse, edits, text in
            self?.outline.follow(reparse, covering: edits, in: text)
            self?.updateCurrentSection()
        }
    }

    /// One scroll can take several layouts, with other lines at the top before it is done.
    private func updateCurrentSection() {
        currentSectionUpdate.schedule { [weak self] in
            guard let self, let top = primary.lastTopLineOffset else { return }
            outline.topDidMove(to: top)
        }
    }

    private static func parse(_ text: String) async -> ParsedDocument {
        await Task.detached(priority: .userInitiated) { MarkdownParser.parse(text) }.value
    }
}

private final class PageSplitView: NSSplitView {
    /// Where the page fades out under a toolbar, a line between the panes would cut through it.
    var dividerStaysBelowCover = false {
        didSet { needsDisplay = true }
    }

    override func drawDivider(in rect: NSRect) {
        let top = dividerStaysBelowCover ? safeAreaInsets.top : 0
        super.drawDivider(in: rect.intersection(bounds.divided(atDistance: top, from: .minYEdge).remainder))
    }
}

/// What `leadingMargin(forWidth:)` goes by, apart from the controller so that it can be observed.
@MainActor
@Observable
private final class LeadingPage {
    /// `nil` while source is at the leading edge, which runs to it.
    var measures: PageMeasures?
}
