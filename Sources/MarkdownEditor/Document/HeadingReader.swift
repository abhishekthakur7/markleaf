import Foundation
import MarkdownCore

/// Reads outline items off the heading blocks of a text.
struct HeadingReader {
    let text: NSString

    func items(among blocks: some Sequence<Block>, firstID: Int = 0) -> [DocumentOutline.Item] {
        var items: [DocumentOutline.Item] = []
        for block in blocks {
            guard case .heading(let level) = block.kind, let titleRange = block.titleRange else { continue }
            items.append(DocumentOutline.Item(
                id: firstID + items.count,
                level: level,
                title: title(of: block, in: titleRange),
                location: text.lineRange(for: NSRange(location: titleRange.location, length: 0)).location
            ))
        }
        return items
    }

    /// The title's text as a rendered view shows it, on one line.
    private func title(of block: Block, in range: NSRange) -> String {
        var position = range.location
        var title = ""
        // Replacements are sorted by where they start, and can overlap.
        for (replaced, shown) in block.replacements
        where replaced.upperBound > position && replaced.location < range.upperBound {
            if replaced.location > position {
                title += text.substring(with: NSRange(location: position, length: replaced.location - position))
            }
            title += shown
            position = replaced.upperBound
        }
        if position < range.upperBound {
            title += text.substring(with: NSRange(location: position, length: range.upperBound - position))
        }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard title.contains(where: \.isNewline) else { return title }
        return title.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: " ")
    }
}
