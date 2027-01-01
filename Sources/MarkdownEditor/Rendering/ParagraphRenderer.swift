import AppKit
import MarkdownCore

/// Turns one line of markdown source into what the text view displays for it.
///
/// The displayed string always has the same length as the source line, so text offsets stay valid:
/// syntax is shrunk out of sight rather than removed, and an embed takes the place of one character.
struct ParagraphRenderer {
    struct Request {
        let text: String
        let place: LinePlace
        let mode: EditorMode
        let showsSyntax: Bool
        let embed: NSTextAttachment?
        let codeTokens: [CodeToken]
        /// Whether the line, shown as source, is inside a fenced code block.
        let isFencedSource: Bool

        var range: NSRange { place.range }

        /// The part of a range of the document that is in the line, counted from the start of the line.
        fileprivate func rangeInLine(_ documentRange: NSRange) -> NSRange? {
            let overlap = NSIntersectionRange(documentRange, range)
            guard overlap.length > 0 else { return nil }
            return NSRange(location: overlap.location - range.location, length: overlap.length)
        }
    }

    let theme: Theme
    /// How far the column of text is from the sides of the page.
    let outset: CGFloat

    func render(_ request: Request) -> StyledParagraph {
        let output = NSMutableAttributedString(string: request.text)
        if request.mode == .source {
            return sourceParagraph(output, request: request)
        }
        guard let block = request.place.block else {
            return paragraphBetweenBlocks(output, request: request)
        }
        if !request.showsSyntax, let embed = request.embed {
            return embedParagraph(output, attachment: request.place.beginsBlock ? embed : nil, request: request)
        }
        if !request.showsSyntax, request.place.isHiddenHeadingLine {
            return collapsedParagraph(output)
        }
        if !request.showsSyntax, block.kind == .thematicBreak {
            return ruleParagraph(output, request: request, block: block)
        }
        return textParagraph(output, request: request, block: block)
    }

    private func sourceParagraph(_ output: NSMutableAttributedString, request: Request) -> StyledParagraph {
        let whole = NSRange(location: 0, length: output.length)
        let paragraph = NSMutableParagraphStyle()
        theme.source.setLineHeight(of: paragraph)
        theme.source.setTabStops(of: paragraph)
        output.setAttributes(theme.source.attributes, range: whole)
        output.addAttribute(.paragraphStyle, value: paragraph, range: whole)
        if output.string.hasPrefix("#"), !request.isFencedSource {
            output.addAttribute(.font, value: theme.source.strongFont, range: whole)
        }
        return StyledParagraph(attributedString: output, decoration: Decoration())
    }

    private func paragraphBetweenBlocks(_ output: NSMutableAttributedString, request: Request) -> StyledParagraph {
        let whole = NSRange(location: 0, length: output.length)
        let paragraph = NSMutableParagraphStyle()
        keepToColumn(paragraph)
        output.setAttributes(theme.body.attributes, range: whole)

        var decoration = Decoration(outset: outset)
        let quoteBars = request.place.quoteBars(in: theme, outset: outset)
        let isQuoteMarker = !quoteBars.isEmpty && Self.isQuoteMarker(output.string)
        if Self.isBlank(output.string) || isQuoteMarker {
            let height = request.place.blankHeight(in: theme)
            let line = min(height, theme.body.glyphHeight)
            paragraph.minimumLineHeight = line
            paragraph.maximumLineHeight = line
            paragraph.paragraphSpacing = height - line
        } else {
            theme.body.setLineHeight(of: paragraph)
        }
        if let bar = quoteBars.last {
            decoration.quoteBars = quoteBars
            decoration.isRightToLeft = request.place.isRightToLeft
            paragraph.baseWritingDirection = decoration.isRightToLeft ? .rightToLeft : .leftToRight
            indent(paragraph, by: bar.x + theme.quoteBar.indent)
            // Of a line with more than markers, what is not a marker stays, as a definition does.
            let markers = isQuoteMarker
                ? whole : NSRange(location: 0, length: output.string.prefix { " \t>".contains($0) }.utf16.count)
            if request.mode == .read {
                hide(output, range: markers)
            } else {
                output.addAttribute(.foregroundColor, value: theme.syntax, range: markers)
                if !isQuoteMarker {
                    hangLeadingSyntax(
                        of: output, paragraph, tracking: theme.body.tracking, syntax: [markers], nesting: [markers]
                    )
                }
            }
        }
        output.addAttribute(.paragraphStyle, value: paragraph, range: whole)
        return StyledParagraph(attributedString: output, decoration: decoration)
    }

    private func textParagraph(_ output: NSMutableAttributedString, request: Request, block: Block) -> StyledParagraph {
        let whole = NSRange(location: 0, length: output.length)
        let referenceRests = request.showsSyntax ? [] : output.showCharacters(of: block, lineAt: request.range)
        let metadata = request.showsSyntax ? nil : request.place.metadata(in: theme)
        metadata?.prepare(output)
        let style = metadata?.text ?? theme.text(of: block)
        let paragraph = NSMutableParagraphStyle()
        style.setLineHeight(of: paragraph)
        keepToColumn(paragraph)

        let nesting = Nesting(of: block, in: theme, outset: outset)
        var decoration = decoration(of: request, in: nesting)
        paragraph.baseWritingDirection = decoration.isRightToLeft ? .rightToLeft : .leftToRight
        decoration.drop = style.drop
        paragraph.paragraphSpacingBefore = decoration.spaceAbove
        indent(paragraph, by: nesting.indent)
        output.setAttributes(style.attributes, range: whole)
        if block.kind == .html {
            output.addAttribute(.foregroundColor, value: theme.secondaryText, range: whole)
        }
        if block.isBoxed {
            putInBox(paragraph, &decoration, request: request, block: block, text: style, nesting: nesting)
        }
        if block.isSetAsCode {
            style.setTabStops(of: paragraph, first: request.place.columnsLeftOfSplitTab ?? TextStyle.tabColumns)
        }

        // The order matters: each step overrides or measures what those before it set.
        for span in block.spans where metadata == nil || span.style != .emphasis {
            guard let range = request.rangeInLine(span.range) else { continue }
            apply(span.style, to: output, range: range, in: style)
        }
        for range in referenceRests {
            hide(output, range: range)
        }
        for token in request.codeTokens {
            output.addAttribute(.foregroundColor, value: theme.codeColors[token.kind], range: token.range)
        }
        styleSyntax(in: output, paragraph, request: request, nesting: nesting, tracking: style.tracking)
        decoration.hasInlineCode = padInlineCode(of: block, in: output, request: request, text: style)
        output.addAttribute(.paragraphStyle, value: paragraph, range: whole)
        return StyledParagraph(attributedString: output, decoration: decoration)
    }

    /// Dims the syntax in the line, or hides it, and keeps what nests the line from moving its text.
    private func styleSyntax(
        in output: NSMutableAttributedString, _ paragraph: NSMutableParagraphStyle, request: Request, nesting: Nesting,
        tracking: CGFloat
    ) {
        let markers = nesting.list?.markers.compactMap { request.rangeInLine($0.range) } ?? []
        let nestingSyntax = nesting.nestingSyntax.compactMap(request.rangeInLine)
        let syntax = nesting.hiddenSyntax.compactMap(request.rangeInLine)
        for range in syntax {
            if request.showsSyntax {
                output.addAttribute(.foregroundColor, value: theme.syntax, range: range)
            } else {
                hide(output, range: range)
            }
        }
        // Where a tab ends depends on where it is on the line, however small it is set.
        for range in request.showsSyntax ? nestingSyntax : syntax {
            output.mutableString.replaceOccurrences(of: "\t", with: "\u{2003}", options: .literal, range: range)
        }
        if nesting.isNested {
            if request.showsSyntax {
                for range in markers {
                    output.addAttribute(.font, value: theme.body.font, range: range)
                }
                hangLeadingSyntax(of: output, paragraph, tracking: tracking, syntax: syntax, nesting: nestingSyntax)
            }
        }
    }

    /// Makes room around the inline code in the line for its boxes, and tells whether there is any.
    private func padInlineCode(
        of block: Block, in output: NSMutableAttributedString, request: Request, text: TextStyle
    ) -> Bool {
        var hasInlineCode = false
        for span in block.spans where span.style == .code {
            guard let range = request.rangeInLine(span.range) else { continue }
            hasInlineCode = true
            // Room for the ends of the box, given to the character before the code and to its last.
            let room = theme.inlineCode(in: text).box.padding.width
            for end in [range.location - 1, range.upperBound - 1] where end >= 0 {
                let kern = output.attribute(.kern, at: end, effectiveRange: nil) as? CGFloat ?? 0
                // An attribute that ends inside a character splits it in two for drawing.
                let character = (output.string as NSString).rangeOfComposedCharacterSequence(at: end)
                output.addAttribute(.kern, value: kern + room, range: character)
            }
        }
        return hasInlineCode
    }

    /// What goes around a line of any block because of the quotes and list items it is in.
    private func decoration(of request: Request, in nesting: Nesting) -> Decoration {
        var decoration = Decoration(indent: nesting.indent, spaceAbove: request.place.space(in: theme), outset: outset)
        decoration.quoteBars = request.place.quoteBars(in: theme, outset: outset)
        // A picture's source, shown as text, is set from the left as code is.
        decoration.isRightToLeft = request.place.isRightToLeft
            && !(request.showsSyntax && request.place.block?.isSetAsCode == true)
        if !request.showsSyntax, let list = nesting.list {
            decoration.markers = list.markers.filter { NSLocationInRange($0.range.location, request.range) }.map { marker in
                var checkbox = marker.checkbox
                checkbox?.range.location -= request.range.location
                return Decoration.Marker(
                    kind: marker.kind, checkbox: checkbox, textStart: nesting.indent(ofItemAt: marker.level)
                )
            }
        }
        return decoration
    }

    /// Puts the syntax that a line starts with before the text, which so stays where it is without it.
    /// A line of nothing but syntax hangs only what nests it.
    private func hangLeadingSyntax(
        of line: NSMutableAttributedString, _ paragraph: NSMutableParagraphStyle, tracking: CGFloat,
        syntax: [NSRange], nesting: [NSRange]
    ) {
        func end(of ranges: [NSRange]) -> Int {
            ranges.sorted { $0.location < $1.location }.reduce(0) { $1.location <= $0 ? max($0, $1.upperBound) : $0 }
        }
        let text = line.string as NSString
        let content = text.trimmingCharacters(in: .newlines).utf16.count
        var length = end(of: syntax)
        if length >= content {
            length = end(of: nesting + syntax.filter { Self.isQuoteMarker(text.substring(with: $0)) })
        }
        let leading = NSRange(location: 0, length: min(length, content))
        guard leading.length > 0 else { return }
        let typeset = CTLineCreateWithAttributedString(line.attributedSubstring(from: leading))
        let width = CTLineGetTypographicBounds(typeset, nil, nil, nil)
        // TextKit starts no line outside of the page.
        let excess = width - paragraph.firstLineHeadIndent
        if excess > 0, leading.length > 1 {
            // Kerning cannot take more off a character than its width, and counts as half before the
            // next one, where the caret would be off at the start of the text.
            var characters: [NSRange] = []
            text.enumerateSubstrings(in: leading, options: [.byComposedCharacterSequences, .substringNotRequired]) {
                _, character, _, _ in characters.append(character)
            }
            let starts = characters.map { CTLineGetOffsetForStringIndex(typeset, $0.location, nil) }
            for (character, (start, end)) in zip(characters, zip(starts, starts.dropFirst())) {
                let kern = tracking - (end - start) * excess / starts[starts.count - 1]
                line.addAttribute(.kern, value: kern, range: character)
            }
        }
        paragraph.firstLineHeadIndent = max(-excess, 0)
    }

    /// The lines with the fences, shown or not, are the box's padding, so that showing them moves nothing.
    private func putInBox(
        _ paragraph: NSMutableParagraphStyle, _ decoration: inout Decoration, request: Request, block: Block, text: TextStyle,
        nesting: Nesting
    ) {
        let padding = theme.codeBox.padding
        let margins = nesting.boxMargins
        let box = Decoration.BoxPart(
            isTop: request.place.beginsBlock,
            isBottom: request.place.endsBlock,
            leading: margins.leading,
            trailing: margins.trailing
        )
        decoration.box = box
        decoration.hasNoText = box.isTop
        paragraph.firstLineHeadIndent = box.leading + padding.width
        paragraph.headIndent = box.leading + padding.width
        paragraph.tailIndent = -(box.trailing + padding.width)

        let isFence = if case .codeBlock(let code) = block.kind {
            !NSLocationInRange(request.range.location, code.contentRange)
        } else {
            false
        }
        let edges = theme.codeBoxPadding
        if isFence {
            let height = request.place.beginsBlock ? edges.top : edges.bottom
            let line = min(height, text.glyphHeight)
            paragraph.minimumLineHeight = line
            paragraph.maximumLineHeight = line
            paragraph.lineSpacing = 0
            paragraph.paragraphSpacingBefore += (height - line) / 2
            paragraph.paragraphSpacing = (height - line) / 2
        } else {
            if request.place.beginsBlock {
                paragraph.paragraphSpacingBefore += edges.top
            }
            if request.place.endsBlock {
                paragraph.paragraphSpacing = edges.bottom
            }
        }
        // TextKit leaves spacing out above the first line of a document and below a last one with no end.
        if request.range.location == 0 {
            decoration.marginAbove = paragraph.paragraphSpacingBefore + paragraph.lineSpacing
            paragraph.paragraphSpacingBefore = 0
        }
        if request.text.utf16.last?.isLineEnd != true {
            decoration.marginBelow = paragraph.paragraphSpacing
            paragraph.paragraphSpacing = 0
        }
    }

    private func embedParagraph(
        _ output: NSMutableAttributedString, attachment: NSTextAttachment?, request: Request
    ) -> StyledParagraph {
        hide(output, range: NSRange(location: 0, length: output.length))
        var decoration = Decoration()
        if let attachment, output.length > 0 {
            let first = NSRange(location: 0, length: 1)
            let paragraph = NSMutableParagraphStyle()
            paragraph.paragraphSpacingBefore = request.place.space(in: theme)
            paragraph.alignment = .center
            if let block = request.place.block, case let nesting = Nesting(of: block, in: theme, outset: outset), nesting.isNested {
                decoration = self.decoration(of: request, in: nesting)
                decoration.hasNoText = true
                paragraph.baseWritingDirection = decoration.isRightToLeft ? .rightToLeft : .leftToRight
                keepToColumn(paragraph)
                indent(paragraph, by: nesting.indent)
            }
            output.replaceCharacters(in: first, with: "\u{FFFC}")
            // At the size of the hidden text there is no room below the baseline to add to the height.
            output.setAttributes([.attachment: attachment, .font: theme.hidden], range: first)
            output.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: output.length))
        }
        return StyledParagraph(attributedString: output, decoration: decoration)
    }

    private func ruleParagraph(_ output: NSMutableAttributedString, request: Request, block: Block) -> StyledParagraph {
        let whole = NSRange(location: 0, length: output.length)
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = theme.ruleHeight
        paragraph.maximumLineHeight = theme.ruleHeight
        var decoration = decoration(of: request, in: Nesting(of: block, in: theme, outset: outset))
        decoration.isRule = true
        decoration.hasNoText = true
        paragraph.paragraphSpacingBefore = decoration.spaceAbove
        hide(output, range: whole)
        output.addAttribute(.paragraphStyle, value: paragraph, range: whole)
        return StyledParagraph(attributedString: output, decoration: decoration)
    }

    /// A line with nothing to show, that takes no height.
    private func collapsedParagraph(_ output: NSMutableAttributedString) -> StyledParagraph {
        let whole = NSRange(location: 0, length: output.length)
        let paragraph = NSMutableParagraphStyle()
        // Zero would stand for no limit.
        paragraph.maximumLineHeight = 0.001
        keepToColumn(paragraph)
        hide(output, range: whole)
        output.addAttribute(.paragraphStyle, value: paragraph, range: whole)
        return StyledParagraph(attributedString: output, decoration: Decoration())
    }

    private func keepToColumn(_ paragraph: NSMutableParagraphStyle) {
        paragraph.firstLineHeadIndent = outset
        paragraph.headIndent = outset
        paragraph.tailIndent = -outset
    }

    private func indent(_ paragraph: NSMutableParagraphStyle, by distance: CGFloat) {
        paragraph.firstLineHeadIndent += distance
        paragraph.headIndent += distance
    }

    private func apply(_ span: InlineSpan.Style, to output: NSMutableAttributedString, range: NSRange, in text: TextStyle) {
        switch span {
        case .emphasis:
            // Upright where the text is italic already, or nothing would set it off.
            changeFont(of: output, range: range) { $0.withItalic(!$0.isItalic) }
        case .strong:
            changeFont(of: output, range: range) { text.strongFont.withItalic($0.isItalic) }
        case .code:
            let code = theme.inlineCode(in: text)
            output.addAttributes([.font: code.font, .inlineCode: code.box, .kern: 0], range: range)
        case .strikethrough:
            output.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: range)
        case .character:
            break
        case .link:
            output.addAttributes(
                [.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: theme.linkUnderline], range: range
            )
            if let link = theme.link {
                output.addAttribute(.foregroundColor, value: link, range: range)
            }
        }
    }

    private func changeFont(of output: NSMutableAttributedString, range: NSRange, _ change: (NSFont) -> NSFont) {
        output.enumerateAttribute(.font, in: range) { value, subrange, _ in
            guard let font = value as? NSFont else { return }
            output.addAttribute(.font, value: change(font), range: subrange)
        }
    }

    private func hide(_ output: NSMutableAttributedString, range: NSRange) {
        output.addAttributes([.font: theme.hidden, .foregroundColor: NSColor.clear], range: range)
        for key in [NSAttributedString.Key.kern, .inlineCode, .underlineStyle, .strikethroughStyle] {
            output.removeAttribute(key, range: range)
        }
    }

    private static func isBlank(_ line: String) -> Bool {
        line.utf8.allSatisfy { $0 == 0x20 || $0 == 0x09 || $0 == 0x0A || $0 == 0x0D }
    }

    private static func isQuoteMarker(_ line: String) -> Bool {
        isBlank(line.replacingOccurrences(of: ">", with: ""))
    }
}

extension Block {
    /// Whether it has a box around it when it is shown as text.
    fileprivate var isBoxed: Bool {
        switch kind {
        case .codeBlock, .table, .media: true
        default: false
        }
    }

    /// Whether its source, shown as text, is set in the code face.
    fileprivate var isSetAsCode: Bool { isBoxed || kind == .html }
}
