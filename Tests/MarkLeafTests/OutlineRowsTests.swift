import Testing
@testable import MarkdownEditor
@testable import MarkLeaf

struct OutlineRowsTests {
    private func rows(_ levels: [Int]) -> OutlineRows {
        OutlineRows(levels.enumerated().map { .init(id: $0, level: $1, title: "H\($0)", location: $0) })
    }

    @Test func collapsingHidesEverythingBelowAndMarksTheSectionInstead() throws {
        let outline = rows([1, 2, 3, 4, 2])
        let section = try #require(outline.visible(collapsed: []).first { $0.id == 1 })
        let shown = outline.visible(collapsed: [outline.path(of: section.id)])
        #expect(shown.map(\.id) == [0, 1, 4])
        #expect(outline.id(standingFor: 3, in: shown) == 1)
        #expect(outline.id(standingFor: nil, in: shown) == nil)
    }

    @Test func sectionsWithOneTitleCollapseEachOnItsOwn() {
        let titles = [(1, "Guide"), (2, "Example"), (3, "Input"), (2, "Example"), (3, "Output")]
        let outline = OutlineRows(titles.enumerated().map {
            .init(id: $0, level: $1.0, title: $1.1, location: $0)
        })
        #expect(outline.visible(collapsed: [outline.path(of: 3)]).map(\.id) == [0, 1, 2, 3])
    }
}
