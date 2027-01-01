import AppKit

/// TextKit keeps every line it ever built, about 1 KB each, but the layout of only the last 1,200
/// or so. Scrolling back from those onto lines it still keeps makes it lay out the document from
/// the start, which drops frames and in a long one takes a second or more. Releasing lines before
/// there are that many avoids both.
@MainActor
final class LineReleaser {
    private static let linesBuiltPerRelease = 500
    /// How much to keep on either side of the view, in heights of the view.
    private static let margin: CGFloat = 5
    /// In a document with fewer lines there are never too many.
    private static let shortestDocument = 1_000

    /// Makes TextKit forget the lines in a range, to build them again when it next needs them.
    var invalidateDisplay: ((NSRange) -> Void)?

    private let storage: NSTextStorage
    private let viewport: TextViewport
    private var linesBuiltSinceRelease = 0
    private let release = OncePerTurn()

    init(storage: NSTextStorage, viewport: TextViewport) {
        self.storage = storage
        self.viewport = viewport
    }

    func lineWasBuilt() {
        linesBuiltSinceRelease += 1
    }

    /// Call after every scroll.
    func releaseIfNeeded() {
        guard linesBuiltSinceRelease >= Self.linesBuiltPerRelease, viewport.lineCount >= Self.shortestDocument
        else { return }
        // The scrolling may be part of a layout pass, which still needs its lines.
        release.schedule { [weak self] in
            self?.releaseDistantLines()
        }
    }

    private func releaseDistantLines() {
        guard let near = viewport.linesInView(margin: Self.margin) else { return }
        linesBuiltSinceRelease = 0
        viewport.keepPlace {
            invalidateDisplay?(NSRange(location: 0, length: near.location))
            invalidateDisplay?(NSRange(location: near.upperBound, length: storage.length - near.upperBound))
        }
    }
}
