import Foundation
import MarkdownCore

/// Tells the colours of code one line at a time, in any order.
///
/// What a line means can depend on everything above it in its block, such as the start of a comment. So
/// for long blocks the state of the lexer is kept every so often on the way down, as far as anyone has
/// looked, and a line is read from the last of those above it. An edit drops only those below it.
@MainActor
final class CodeHighlighter {
    /// In UTF-16 units, as are all lengths here.
    private static let spacing = 2_048
    /// Blocks looked at last. A view rarely shows more than one that is long enough to be here.
    private static let mostTrails = 4
    /// Text this long without a line end is not written to be read, and each colour in it costs memory.
    private static let longestLine = 5_000

    private struct Trail {
        struct Mark {
            let offset: Int
            let lexer: CodeLexer
        }

        var start: Int
        let language: CodeLanguage
        let quoteDepth: Int
        /// By offset from `start`, always at the start of a line.
        var marks: [Mark]
    }

    private var trails: [Trail] = []
    private var units: [UInt16] = []

    /// Empty for a line that is not code or is in no known language.
    func tokens(in line: NSRange, of block: Block?, text: NSString) -> [CodeToken] {
        guard let block, case .codeBlock(let code) = block.kind,
              NSLocationInRange(line.location, code.contentRange),
              line.length <= Self.longestLine,
              let language = code.language.flatMap(CodeLanguage.named)
        else { return [] }
        var lexer = lexer(
            at: line.location, in: language, quoteDepth: block.quoteDepth, from: code.contentRange.location, text: text
        )
        load(line, of: text)
        return lexer.tokens(in: units[...])
    }

    func textDidChange(_ change: TextChange) {
        trails = trails.compactMap { trail in
            var trail = trail
            if change.range.location >= trail.start {
                trail.marks.removeAll { $0.offset > change.range.location - trail.start }
            } else if change.range.upperBound <= trail.start {
                trail.start += change.lengthDelta
            } else {
                return nil
            }
            return trail
        }
    }

    private func lexer(
        at location: Int, in language: CodeLanguage, quoteDepth: Int, from start: Int, text: NSString
    ) -> CodeLexer {
        let beginning = CodeLexer(language, quoteDepth: quoteDepth)
        guard location - start >= Self.spacing else {
            var lexer = beginning
            load(NSRange(location: start, length: location - start), of: text)
            lexer.skip(units[...])
            return lexer
        }

        var trail = takeTrail(from: start, in: language, quoteDepth: quoteDepth)
        defer { trails.append(trail) }
        let target = location - start
        let above = trail.marks.lastIndex { $0.offset <= target }
        let extendsTrail = above == trail.marks.indices.last
        var (offset, lexer) = above.map { (trail.marks[$0].offset, trail.marks[$0].lexer) } ?? (0, beginning)
        while offset < target {
            var end = target
            if target - offset > Self.spacing {
                text.getParagraphStart(
                    nil, end: &end, contentsEnd: nil, for: NSRange(location: start + offset + Self.spacing - 1, length: 0)
                )
                end = min(end - start, target)
            }
            load(NSRange(location: start + offset, length: end - offset), of: text)
            lexer.skip(units[...])
            if extendsTrail, end - offset >= Self.spacing {
                trail.marks.append(Trail.Mark(offset: end, lexer: lexer))
            }
            offset = end
        }
        return lexer
    }

    /// Takes out the one there is, or makes one in place of the one unused for longest.
    private func takeTrail(from start: Int, in language: CodeLanguage, quoteDepth: Int) -> Trail {
        if let index = trails.firstIndex(where: {
            $0.start == start && $0.language === language && $0.quoteDepth == quoteDepth
        }) {
            return trails.remove(at: index)
        }
        if trails.count >= Self.mostTrails {
            trails.removeFirst()
        }
        return Trail(start: start, language: language, quoteDepth: quoteDepth, marks: [])
    }

    private func load(_ range: NSRange, of text: NSString) {
        units.removeAll(keepingCapacity: range.length <= 4 * Self.spacing)
        guard range.length > 0 else { return }
        units.append(contentsOf: repeatElement(0, count: range.length))
        units.withUnsafeMutableBufferPointer { text.getCharacters($0.baseAddress!, range: range) }
    }
}
