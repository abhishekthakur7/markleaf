import Foundation
import MarkdownCore

struct TableEmbedProvider: EmbedProvider {
    func canEmbed(_ block: Block) -> Bool {
        if case .table = block.kind {
            return true
        }
        return false
    }

    func makeAttachment(for block: Block, source: String, context: EmbedContext) -> EmbedAttachment? {
        guard case .table(let content) = block.kind else { return nil }
        return TableAttachment(content: content)
    }

    func estimatedHeight(of block: Block, in theme: Theme, pageWidth: CGFloat) -> CGFloat {
        guard case .table(let content) = block.kind else { return 0 }
        return theme.table.height(of: content)
    }
}
