import Foundation
import MarkdownCore

extension NSMutableAttributedString {
    /// Puts the character of each reference of `block` in this line, which is at `line`, over the
    /// start of the reference. The text has to keep its length, so what is left of each reference
    /// stays, and is returned to be hidden.
    func showCharacters(of block: Block, lineAt line: NSRange) -> [NSRange] {
        block.spans.compactMap { span in
            guard case .character(let character) = span.style, NSLocationInRange(span.range.location, line) else {
                return nil
            }
            // A line break would end the paragraph here, though the source does not.
            let shown = String(character.map { $0.isNewline ? " " : $0 })
            let start = span.range.location - line.location
            let length = shown.utf16.count
            replaceCharacters(in: NSRange(location: start, length: length), with: shown)
            return NSRange(location: start + length, length: span.range.length - length)
        }
    }
}
