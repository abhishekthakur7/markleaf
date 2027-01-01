import Foundation
import MarkdownEditor
import Testing
@testable import MarkLeaf

@MainActor
struct AppSettingsTests {
    @Test func choicesLastAndEachDesignKeepsItsOwnType() throws {
        // A suite named by a path is kept there, and not left behind among the user's preferences.
        let name = FileManager.default.temporaryDirectory.appendingPathComponent("AppSettingsTests.\(UUID().uuidString)").path
        let store = try #require(UserDefaults(suiteName: name))
        defer { store.removePersistentDomain(forName: name) }

        let settings = AppSettings(store: store)
        settings.style.textSize = 21
        settings.design = .editorial
        settings.appearance = .dark
        settings.icon = .acidGreen
        settings.style.headingFont = .family("Optima")
        settings.showsFilesSection = false
        settings.showsOutlineSection = false
        settings.sidebarSplit = 0.3

        let reopened = AppSettings(store: store)
        #expect(reopened.design == .editorial)
        #expect(reopened.appearance == .dark)
        #expect(reopened.icon == .acidGreen)
        #expect(reopened.style.headingFont == .family("Optima"))
        #expect(reopened.style.textSize == DocumentStyle(design: .editorial).textSize)
        #expect(!reopened.showsFilesSection)
        #expect(!reopened.showsOutlineSection)
        #expect(reopened.sidebarSplit == 0.3)
        reopened.design = .native
        #expect(reopened.style.textSize == 21)
    }

    @Test(arguments: [
        (DocumentKind.markdown, \DocumentStyle.textSize, DocumentStyle.textSizes),
        (.plainText, \DocumentStyle.plainTextSize, DocumentStyle.plainTextSizes),
    ] as [(DocumentKind, KeyPath<DocumentStyle, Double> & Sendable, ClosedRange<Double>)])
    func eachKindOfFileHasATextSizeOfItsOwn(
        kind: DocumentKind, size: KeyPath<DocumentStyle, Double> & Sendable, limits: ClosedRange<Double>
    ) {
        let settings = AppSettings(store: nil)
        let untouched = settings.style
        settings.changeTextSize(by: 100, of: kind)
        #expect(settings.style[keyPath: size] == limits.upperBound)
        #expect(!settings.canChangeTextSize(by: 1, of: kind))
        #expect(settings.canChangeTextSize(by: -1, of: kind))
        let other = kind == .markdown ? \DocumentStyle.plainTextSize : \DocumentStyle.textSize
        #expect(settings.style[keyPath: other] == untouched[keyPath: other])
        settings.restoreTextSize(of: kind)
        #expect(settings.style == untouched)
    }

    @Test(arguments: [DocumentKind.markdown, .plainText])
    func restoringDefaultsLeavesTheOtherKindOfFileAsItIs(kind: DocumentKind) {
        let settings = AppSettings(store: nil)
        let defaults = settings.style
        settings.style.textSize += 2
        settings.style.plainTextSize += 2
        let changed = settings.style
        #expect(!settings.usesDefaultStyle(of: kind))

        settings.restoreDefaultStyle(of: kind)

        #expect(settings.usesDefaultStyle(of: kind))
        #expect(settings.style.textSize == (kind == .markdown ? defaults.textSize : changed.textSize))
        #expect(settings.style.plainTextSize == (kind == .plainText ? defaults.plainTextSize : changed.plainTextSize))
    }
}
