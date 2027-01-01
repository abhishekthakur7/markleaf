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

        let reopened = AppSettings(store: store)
        #expect(reopened.design == .editorial)
        #expect(reopened.appearance == .dark)
        #expect(reopened.icon == .acidGreen)
        #expect(reopened.style.headingFont == .family("Optima"))
        #expect(reopened.style.textSize == DocumentStyle(design: .editorial).textSize)
        reopened.design = .native
        #expect(reopened.style.textSize == 21)
    }
}
