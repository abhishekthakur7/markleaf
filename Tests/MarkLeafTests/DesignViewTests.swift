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
