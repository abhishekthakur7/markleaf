import Foundation
import MarkdownCore

extension Block {
    /// The code of this fenced block as CommonMark reads it: without what the quotes and list items
    /// around it take off the start of each line, and without the fence's own indentation.
    /// `source` is the block's own markdown.
    func fencedCode(_ code: CodeContent, in source: String) -> String {
        let text = source as NSString
        let openingLine = text.lineRange(for: NSRange(location: 0, length: 0))
        let fence = text.rangeOfCharacter(from: CharacterSet(charactersIn: "`~"), range: openingLine).location

        let containers = hiddenRanges + (list.map { $0.indentation + $0.markers.map(\.range) } ?? [])
        /// By the start of each line, where what belongs to the containers ends.
        var containerEnds: [Int: Int] = [:]
        for var part in containers {
            part.location -= range.location
            // Of the opening line, the fence itself is hidden too.
            guard part.location >= openingLine.upperBound || part.upperBound <= fence else { continue }
            let line = text.lineRange(for: NSRange(location: part.location, length: 0)).location
            containerEnds[line] = max(containerEnds[line] ?? line, part.upperBound)
        }

        var content = code.contentRange
        content.location -= range.location
        // cmark counts this in characters, not columns, where the two differ.
        let fenceIndent = fence == NSNotFound ? 0 : fence - (containerEnds[0] ?? 0)

        var result = ""
        for line in text.lines(in: content) {
            var index = containerEnds[line.location] ?? line.location
            var column = text.column(of: index)
            // A quote with no space after its `>` takes one column of a tab there instead.
            let isAfterBareMarker = index > line.location && index < line.upperBound
                && text.character(at: index - 1) == 0x3E && text.character(at: index) == 0x09
            var owed = fenceIndent + (isAfterBareMarker ? 1 : 0)
            while owed > 0, index < line.upperBound {
                let character = text.character(at: index)
                guard character == 0x20 || character == 0x09 else { break }
                let width = character == 0x09 ? 4 - column % 4 : 1
                column += width
                owed -= width
                index += 1
            }
            // A tab that is only partly taken leaves the rest of its width.
            result += String(repeating: " ", count: max(-owed, 0))
            result += text.substring(with: NSRange(location: index, length: line.upperBound - index))
        }
        return result
    }
}

private extension NSString {
    /// The column that the character at `index` starts in, with tab stops every four.
    func column(of index: Int) -> Int {
        (lineRange(for: NSRange(location: index, length: 0)).location..<index).reduce(0) { column, position in
            character(at: position) == 0x09 ? column + 4 - column % 4 : column + 1
        }
    }
}
