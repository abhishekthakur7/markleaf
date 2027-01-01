import Foundation
import MarkdownCore

/// One kind of rich content that can stand in for a markdown block.
///
/// A new kind of embed takes a provider, an attachment, and the provider's place in `EmbedStore`'s list.
/// `canEmbed` can tell blocks apart only as far as `MarkdownCore` does.
@MainActor
protocol EmbedProvider {
    func canEmbed(_ block: Block) -> Bool
    /// `source` is the block's own markdown. Returns `nil` when the block cannot be embedded after all.
    func makeAttachment(for block: Block, source: String, context: EmbedContext) -> EmbedAttachment?
    /// How tall the attachment of a block is taken to be before it is laid out, on a page `pageWidth`
    /// wide. Only asked about blocks it can embed.
    func estimatedHeight(of block: Block, in theme: Theme, pageWidth: CGFloat) -> CGFloat
}
