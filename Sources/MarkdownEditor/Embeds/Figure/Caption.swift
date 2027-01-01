import AppKit

/// The text is laid out only to measure and to draw it, as a long document can have many captions.
final class Caption {
    private let text: String
    private let style: FigureStyle
    private var measured: (width: CGFloat, size: CGSize)?

    init(_ text: String, style: FigureStyle) {
        self.text = text
        self.style = style
    }

    func size(fitting width: CGFloat) -> CGSize {
        if let measured, measured.width == width { return measured.size }
        let string = attributedString
        func measure(_ width: CGFloat) -> CGFloat {
            string.boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading]
            ).height.rounded(.up)
        }
        let height = measure(width)
        var size = CGSize(width: width, height: height)
        if style.isBalanced, height > 1.5 * style.captionText.lineHeight {
            var tooNarrow = width / 2
            while size.width - tooNarrow > 4 {
                let middle = ((tooNarrow + size.width) / 2).rounded()
                if measure(middle) > height { tooNarrow = middle } else { size.width = middle }
            }
        }
        measured = (width, size)
        return size
    }

    func draw(in bounds: CGRect) {
        attributedString.draw(
            with: bounds.offsetBy(dx: 0, dy: -style.captionText.drop), options: [.usesLineFragmentOrigin, .usesFontLeading]
        )
    }

    private var attributedString: NSAttributedString {
        NSAttributedString(string: text, attributes: style.captionText.drawingAttributes(alignment: style.alignment))
    }
}
