import Foundation
import MarkdownCore

struct MermaidEmbedProvider: EmbedProvider {
    func canEmbed(_ block: Block) -> Bool {
        if case .codeBlock(let code) = block.kind {
            return code.language == "mermaid"
        }
        return false
    }

    func makeAttachment(for block: Block, source: String, context: EmbedContext) -> EmbedAttachment? {
        guard case .codeBlock(let code) = block.kind else { return nil }
        let local = NSRange(location: code.contentRange.location - block.range.location, length: code.contentRange.length)
        return DiagramAttachment(source: (source as NSString).substring(with: local))
    }

    func estimatedHeight(of block: Block, in theme: Theme, pageWidth: CGFloat) -> CGFloat {
        EmbedAttachment.estimatedPictureHeight
    }
}
