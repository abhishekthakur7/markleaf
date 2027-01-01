import AppKit
@testable import MarkdownEditor

/// Opens `text` in a window and shows it in `mode`, as the kind of document that mode is for. A document
/// to be shown as source is made to count as too long to edit live, which `liveEditLineLimit` also does
/// for one that starts out read.
@MainActor
func openDocument(
    _ text: String, mode: EditorMode = .read, liveEditLineLimit: Int? = nil, style: DocumentStyle? = nil,
    appearance: NSAppearance.Name? = nil, baseURL: URL? = nil, width: CGFloat = 900, height: CGFloat = 600,
    youTube: YouTubeAccess = .live,
    beforeLoading prepare: (DocumentProbe) -> Void = { _ in }
) async -> DocumentProbe {
    startApplication()
    let limit = liveEditLineLimit ?? (mode == .source ? 1 : nil)
    let controller = DocumentViewController(
        liveEditLineLimit: limit ?? DocumentViewController.defaultLiveEditLineLimit, youTube: youTube
    )
    if let style {
        controller.style = style
    }
    // Without a title bar: while a titled window is resized its views can be taller than it for a moment,
    // and a scroll view then counts itself as under the title bar and makes room for it.
    let window = NSWindow(contentRect: .zero, styleMask: [], backing: .buffered, defer: false)
    if let appearance {
        window.appearance = NSAppearance(named: appearance)
    }
    window.contentViewController = controller
    // The window takes the size of the view it is given, so it is sized after that.
    window.setContentSize(NSSize(width: width, height: height))
    let document = DocumentProbe(controller: controller, window: window)
    prepare(document)
    await controller.load(text: text, kind: mode.kind, baseURL: baseURL)
    if mode.isEditable {
        await controller.setPresentation(.editing)
    }
    document.renderNow()
    return document
}

func offset(of needle: String, in text: String) -> Int {
    (text as NSString).range(of: needle).location
}
