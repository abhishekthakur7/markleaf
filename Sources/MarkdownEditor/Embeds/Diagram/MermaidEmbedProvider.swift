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
        return DiagramAttachment(source: block.fencedCode(code, in: source))
    }

    func estimatedHeight(of block: Block, in theme: Theme, pageWidth: CGFloat) -> CGFloat {
        EmbedAttachment.estimatedPictureHeight
    }
}
