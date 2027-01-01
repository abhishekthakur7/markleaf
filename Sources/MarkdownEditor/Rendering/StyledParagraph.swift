import AppKit

final class StyledParagraph: NSTextParagraph {
    let decoration: Decoration

    init(attributedString: NSAttributedString, decoration: Decoration) {
        self.decoration = decoration
        super.init(attributedString: attributedString)
    }
}
