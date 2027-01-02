import AppKit
import SwiftUI
import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

@MainActor
struct DesignViewTests {
    @Test func collapsedSectionsBelongToTheirDocument() async throws {
        let desk = try Desk()
        let first = try desk.file("first.md", "# Guide\n\n## Usage\n\n### Flags\n")
        let second = try desk.file("second.md", "# Other\n\n## Usage\n\n### Flags\n")
        await desk.session.open(first)
        let controller = desk.session.documentController
        let list = OutlineSidebar(session: desk.session, folds: OutlineFolds(), style: .sidebar).makeCoordinator()
        let table = try #require(list.scrollView.documentView as? NSTableView)
        func cells() -> [NSTableCellView] {
            (1..<table.numberOfRows).compactMap {
                table.view(atColumn: 0, row: $0, makeIfNecessary: true) as? NSTableCellView
            }
        }
        func titles() -> [String] { cells().compactMap { $0.textField?.stringValue } }
        func expectTitles(_ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) async throws {
            // The outline reports an edit a moment after it is made.
            for _ in 0..<200 where titles() != expected {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(titles() == expected, sourceLocation: sourceLocation)
        }

        let chevron = try #require(cells()[1].subviews.compactMap { $0 as? NSButton }.first)
        chevron.performClick(nil)
        try await expectTitles(["Guide", "Usage"])

        await desk.session.setEditing(true)
        controller.primary.textView.insertText("## Intro\n\n", replacementRange: NSRange(location: 9, length: 0))
        desk.session.save()
        try await expectTitles(["Guide", "Intro", "Usage"])

        await desk.session.open(second)
        try await expectTitles(["Other", "Usage", "Flags"])
    }

    @Test func theCurrentSectionStaysMarkedWhenTheSelectionIsCleared() throws {
        let list = OutlineList(style: .sidebar, folds: OutlineFolds(), undoTarget: NSObject()) { _ in }
        let table = try #require(list.scrollView.documentView as? NSTableView)
        list.show([.init(id: 0, level: 1, title: "Guide", location: 0), .init(id: 1, level: 2, title: "Usage", location: 9)])
        list.mark(1)
        let marked = table.selectedRow
        // What a click below the last row does.
        table.deselectAll(nil)
        #expect(table.selectedRow == marked)
    }

    /// Three tabs with room for all of them, with no room for the front one beside the menu of the
    /// others, and one tab with no room for it alone.
    @Test(arguments: [
        (count: 3, room: 500.0, shown: 0..<3, widths: [100.0, 100, 100]),
        (3, 150, 2..<3, [90]),
        (1, 100, 0..<1, [80]),
    ])
    func theEditorialTabRowNeverTakesMoreThanItsRoom(
        _ row: (count: Int, room: Double, shown: Range<Int>, widths: [Double])
    ) {
        let (gap, menu) = (20.0, 40.0)
        let fit = EditorialTabRow(
            labels: Array(repeating: 100, count: row.count), gap: gap, menu: menu, front: row.count - 1, first: 0,
            room: row.room
        )
        #expect(fit.shown == row.shown)
        #expect(fit.widths == row.widths.map { CGFloat($0) })
        let tabs = fit.widths.reduce(0) { $0 + $1 + gap }
        #expect(fit.ends + tabs + (fit.shown.count < row.count ? menu + fit.ends : 0) <= row.room)
    }

    @Test(.timeLimit(.minutes(5)))
    func everyEditorialTabHasANameAndSameNamedFilesAreToldApart() async throws {
        let desk = try Desk()
        let folder = String(repeating: "long folder ", count: 10)
        let first = try desk.file("a/\(folder)/README.md", "# A\n")
        let second = try desk.file("b/\(folder)/README.md", "# B\n")
        func tabs() -> [EditorialTab.Item] {
            desk.workspace.tabs.map { EditorialTab.Item($0, in: desk.workspace, face: .system(.serif)) }
        }
        // A tab with no document, as one whose document was emptied.
        #expect(tabs().map(\.name) == [desk.workspace.front.title])

        await desk.workspace.open([first])
        await desk.workspace.preview(second)
        let both = tabs()
        #expect(Set(both.map(\.toolTip)).count == 2)
        #expect(both.map(\.menuDetail) == [folder, "Preview · \(folder)"])
        #expect(both.allSatisfy { $0.width <= EditorialTab.widest })
    }

    @Test func theDocumentEndsAboveWhatCoversTheBottomOfThePage() throws {
        let desk = try Desk()
        let controller = desk.session.documentController
        let host = NSHostingView(
            rootView: DocumentHost(controller: controller, coveredBottom: 150).frame(width: 600, height: 400)
        )
        host.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = host
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        #expect(controller.view.convert(controller.view.bounds, to: nil) == NSRect(x: 0, y: 150, width: 600, height: 250))
    }

    @Test(.timeLimit(.minutes(5)))
    func aCaretInSightStaysInSightAsTheTypeSheetComesUp() async throws {
        let desk = try Desk()
        let controller = desk.session.documentController
        let size = NSRect(x: 0, y: 0, width: 600, height: 400)
        func page(isCovered: Bool) -> some View {
            CoveredPage(controller: controller, isCovered: isCovered).frame(width: size.width, height: size.height)
        }
        let host = NSHostingView(rootView: page(isCovered: false))
        host.frame = size
        let window = NSWindow(contentRect: size, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = host
        await desk.session.open(try desk.file("long.md", String(repeating: "A line of text.\n\n", count: 200)))
        await desk.session.setEditing(true)
        host.layoutSubtreeIfNeeded()
        let textView = controller.primary.textView
        window.makeFirstResponder(textView)
        let low = NSPoint(x: textView.bounds.midX, y: textView.visibleRect.maxY - 30)
        textView.setSelectedRange(NSRange(location: textView.characterIndexForInsertion(at: low), length: 0))
        func caretShows() -> Bool {
            let line = textView.firstRect(forCharacterRange: textView.selectedRange(), actualRange: nil)
            let place = textView.convert(window.convertFromScreen(line), from: nil)
            return textView.visibleRect.contains(NSPoint(x: place.minX, y: place.midY))
        }
        try #require(caretShows())

        host.rootView = page(isCovered: true)
        try await wait { controller.view.frame.height == 200 }

        #expect(caretShows())
    }

    @Test func theTypeControlsOfOneDesignAreNotAskedForInTheNext() {
        _ = NSApplication.shared
        let model = AppModel(settings: AppSettings(store: nil))
        model.showsTypeControls = true
        model.settings.design = .editorial
        #expect(!model.showsTypeControls)
    }

    @Test(arguments: [FontFace.family("Optima"), nil])
    func aPairingPreviewsTheHeadingItGivesTheDocument(headingFace: FontFace?) {
        let pairing = FontPairing(name: "", heading: headingFace, body: .system(.serif))
        var style = DocumentStyle(design: .editorial)
        pairing.apply(to: &style)
        #expect(pairing.headingFont(ofSize: 26).fontName == Theme(style).headings[0].font.fontName)
    }

    @Test(arguments: [(height: 360.0, scrolls: true), (height: 640.0, scrolls: false)])
    func typeSheetStaysWithinItsSpace(height: Double, scrolls: Bool) throws {
        _ = NSApplication.shared
        let settings = AppSettings(store: nil)
        settings.design = .editorial
        var sheet = CGRect.zero
        let host = NSHostingView(
            rootView: TypeSheet(settings: settings, colors: PageColors(settings.style.palette), kind: .markdown) {}
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named("space")) }) { sheet = $0 }
                .frame(width: 480, height: height, alignment: .bottom)
                .coordinateSpace(.named("space"))
        )
        host.frame = NSRect(x: 0, y: 0, width: 480, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = host
        for _ in 0..<3 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        #expect(sheet.minY >= 0)
        func scrollViews(in view: NSView) -> [NSScrollView] {
            (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(scrollViews)
        }
        /// What scrolls up and down. It is looked for outside other scroll views only.
        let body = scrollViews(in: host).first { ($0.documentView?.frame.height ?? 0) > $0.contentSize.height }
        #expect((body != nil) == scrolls)
        if let body {
            // The header stays above it.
            #expect(body.convert(body.bounds, to: host).minY > sheet.minY)
        }
    }
}

/// A page that is covered from below by one height and at once by a lower one, as the type sheet says how
/// tall it is more than once while it comes up.
private struct CoveredPage: View {
    let controller: DocumentViewController
    let isCovered: Bool
    @State private var cover = 0.0

    var body: some View {
        DocumentHost(controller: controller, coveredBottom: cover)
            .onChange(of: isCovered) { cover = 250 }
            .onChange(of: cover) { cover = min(cover, 200) }
    }
}
