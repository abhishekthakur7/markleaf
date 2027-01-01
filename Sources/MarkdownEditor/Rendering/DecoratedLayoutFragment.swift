import AppKit
import MarkdownCore

/// Draws what is behind the text of a line and beside it: the boxes of code, quote bars, rules and the
/// markers of list items.
final class DecoratedLayoutFragment: NSTextLayoutFragment {
    private let decoration: Decoration
    private let theme: Theme

    init(textElement: NSTextElement, range: NSTextRange?, decoration: Decoration, theme: Theme) {
        self.decoration = decoration
        self.theme = theme
        super.init(textElement: textElement, range: range)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override var topMargin: CGFloat { super.topMargin + decoration.marginAbove }

    override var bottomMargin: CGFloat { super.bottomMargin + decoration.marginBelow }

    /// The whole width of the page beside this line.
    private var page: CGRect {
        let width = textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
        return CGRect(x: -layoutFragmentFrame.minX, y: 0, width: width, height: height)
    }

    /// Without the empty line that follows a line end at the very end of the text.
    private var height: CGFloat {
        let lines = textLineFragments
        guard lines.count > 1, lines[lines.count - 1].characterRange.length == 0 else { return layoutFragmentFrame.height }
        let line = lines[lines.count - 2]
        let paragraph = line.attributedString.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        return line.typographicBounds.maxY + (paragraph?.paragraphSpacing ?? 0)
    }

    override var renderingSurfaceBounds: CGRect {
        decoration.markers.reduce(super.renderingSurfaceBounds.union(page)) { $0.union(frame(of: $1)) }
    }

    /// The checkbox drawn at `point` in the text, with its range from the start of the line.
    func checkbox(at point: CGPoint) -> Checkbox? {
        let point = CGPoint(x: point.x - layoutFragmentFrame.minX, y: point.y - layoutFragmentFrame.minY)
        return checkboxes.first { $0.frame.insetBy(dx: -4, dy: -4).contains(point) }?.checkbox
    }

    /// Frames are relative to the fragment.
    var barFrames: [CGRect] {
        decoration.quoteBars.map { frame(of: $0, in: $0.isTop ? page.inset(top: decoration.spaceAbove) : page) }
    }

    var markerFrames: [CGRect] { decoration.markers.map(frame(of:)) }

    var ruleFrame: CGRect? {
        guard decoration.isRule else { return nil }
        let area = page.inset(top: decoration.spaceAbove)
        switch theme.rule {
        case .line:
            let width = area.width - 2 * decoration.outset - decoration.indent
            return CGRect(x: x(decoration.indent, width: width), y: area.midY, width: width, height: 1)
        case .ornament:
            return CGRect(x: area.midX - 75, y: area.midY - 3.5, width: 150, height: 7)
        }
    }

    var checkboxes: [(checkbox: Checkbox, frame: CGRect)] {
        decoration.markers.compactMap { marker in
            marker.checkbox.map { ($0, frame(of: marker)) }
        }
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        context.saveGState()
        let line = page.offsetBy(dx: point.x, dy: point.y)
        let area = line.inset(top: decoration.spaceAbove)
        if let box = decoration.box {
            draw(box, in: area, context)
        }
        context.setFillColor(theme.quoteBar.color.cgColor)
        for bar in barFrames {
            context.fill(context.alignedToPixels(bar.offsetBy(dx: point.x, dy: point.y)))
        }
        if let ruleFrame {
            drawRule(in: ruleFrame.offsetBy(dx: point.x, dy: point.y), context)
        }
        if decoration.hasInlineCode {
            drawInlineCode(at: point, context)
        }
        for marker in decoration.markers {
            draw(marker, in: frame(of: marker).offsetBy(dx: point.x, dy: point.y), context)
        }
        context.restoreGState()
        super.draw(at: point, in: context)
    }

    private func draw(_ part: Decoration.BoxPart, in area: CGRect, _ context: CGContext) {
        var area = area
        area.origin.x += part.leading
        area.size.width -= part.leading + part.trailing
        // Lines meet without a seam only on whole pixels.
        let visible = context.alignedToPixels(area)
        var whole = visible
        let beyond = 2 * theme.codeBox.radius
        if !part.isTop {
            whole.origin.y -= beyond
            whole.size.height += beyond
        }
        if !part.isBottom {
            whole.size.height += beyond
        }
        context.saveGState()
        context.clip(to: visible)
        theme.codeBox.draw(in: whole, of: context)
        context.restoreGState()
    }

    /// Relative to the fragment.
    private func frame(of part: Decoration.BarPart, in area: CGRect) -> CGRect {
        let bar = theme.quoteBar
        let top = part.isTop ? area.minY + decoration.drop + bar.inset : area.minY
        let bottom = part.isBottom ? min(area.maxY + decoration.drop - bar.inset, area.maxY) : area.maxY
        return CGRect(x: x(part.x, width: bar.width), y: top, width: bar.width, height: bottom - top)
    }

    /// Where, in the fragment, something `width` wide is that is `distance` into the column from the
    /// side that the text starts at.
    private func x(_ distance: CGFloat, width: CGFloat) -> CGFloat {
        decoration.isRightToLeft
            ? page.maxX - decoration.outset - distance - width
            : page.minX + decoration.outset + distance
    }

    /// Relative to the fragment.
    private func frame(of marker: Decoration.Marker) -> CGRect {
        let list = theme.list
        let size: CGSize
        var gap = list.gap
        if marker.checkbox != nil {
            size = CGSize(width: list.checkbox.size, height: list.checkbox.size)
        } else {
            switch (marker.kind, list.bullet) {
            case (.bullet, .dot(let diameter)):
                size = CGSize(width: diameter, height: diameter)
                gap = list.bulletGap
            case (.bullet, .character):
                size = label(of: marker).size()
                gap = list.bulletGap
            case (.number, _):
                size = label(of: marker).size()
            }
        }
        return CGRect(
            x: x(marker.textStart - gap - size.width, width: size.width), y: middleOfFirstLine - size.height / 2,
            width: size.width, height: size.height
        )
    }

    private var middleOfFirstLine: CGFloat {
        guard !decoration.hasNoText, let line = textLineFragments.first else {
            return decoration.spaceAbove + theme.body.lineHeight / 2
        }
        // Hidden text sits at the bottom of its line.
        guard line.typographicBounds.width > 1 else { return line.typographicBounds.midY }
        let font = theme.list.number.font
        return line.typographicBounds.minY + line.glyphOrigin.y - (font.ascender + font.descender) / 2
    }

    private func label(of marker: Decoration.Marker) -> NSAttributedString {
        let list = theme.list
        var attributes = list.number.attributes
        switch marker.kind {
        case .bullet:
            attributes[.foregroundColor] = list.bulletColor
            return NSAttributedString(string: "•", attributes: attributes)
        case .number(let number):
            // Between right-to-left marks the period goes on the side of the text.
            let label = decoration.isRightToLeft ? "\u{200F}\(number).\u{200F}" : "\(number)."
            return NSAttributedString(string: label, attributes: attributes)
        }
    }

    private func draw(_ marker: Decoration.Marker, in frame: CGRect, _ context: CGContext) {
        if let checkbox = marker.checkbox {
            draw(checkbox, in: context.alignedToPixels(frame), context)
        } else if case .bullet = marker.kind, case .dot = theme.list.bullet {
            context.setFillColor(theme.list.bulletColor.cgColor)
            context.fillEllipse(in: frame)
        } else {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            label(of: marker).draw(at: frame.origin)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private func draw(_ checkbox: Checkbox, in frame: CGRect, _ context: CGContext) {
        let style = theme.list.checkbox
        let inset = checkbox.isChecked ? 0 : style.border.width / 2
        let radius = style.radius - inset
        context.addPath(CGPath(
            roundedRect: frame.insetBy(dx: inset, dy: inset), cornerWidth: radius, cornerHeight: radius, transform: nil
        ))
        guard checkbox.isChecked else {
            context.setStrokeColor(style.border.color.cgColor)
            context.setLineWidth(style.border.width)
            context.strokePath()
            return
        }
        context.setFillColor(style.fill.cgColor)
        context.fillPath()
        context.addLines(between: [(0.26, 0.525), (0.43, 0.69), (0.74, 0.315)].map {
            CGPoint(x: frame.minX + $0 * frame.width, y: frame.minY + $1 * frame.height)
        })
        context.setStrokeColor(style.check.cgColor)
        context.setLineWidth(0.125 * frame.width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }

    private func drawRule(in frame: CGRect, _ context: CGContext) {
        switch theme.rule {
        case .line(let color):
            context.setFillColor(color.cgColor)
            context.fill(context.alignedToPixels(frame))
        case .ornament(let color):
            let gap: CGFloat = 9
            let half = frame.height / 2
            let line = context.alignedToPixels(CGRect(x: frame.minX, y: frame.midY - 0.5, width: frame.width, height: 1))
            let side = (frame.width - 2 * gap) / 2
            context.setFillColor(color.withAlphaComponent(0.55).cgColor)
            context.fill(CGRect(x: line.minX, y: line.minY, width: side, height: 1))
            context.fill(CGRect(x: line.maxX - side, y: line.minY, width: side, height: 1))
            context.setFillColor(color.cgColor)
            context.addLines(between: [
                CGPoint(x: line.midX, y: line.midY - half), CGPoint(x: line.midX + half, y: line.midY),
                CGPoint(x: line.midX, y: line.midY + half), CGPoint(x: line.midX - half, y: line.midY),
            ])
            context.fillPath()
        }
    }

    private func drawInlineCode(at point: CGPoint, _ context: CGContext) {
        for line in textLineFragments {
            let text = line.attributedString
            let range = NSIntersectionRange(line.characterRange, NSRange(location: 0, length: text.length))
            text.enumerateAttribute(.inlineCode, in: range) { value, code, _ in
                guard let box = value as? Theme.Box,
                      let font = text.attribute(.font, at: code.location, effectiveRange: nil) as? NSFont
                else { return }
                // The room for the padding is kerning, half of which counts as before a location.
                let start = line.locationForCharacter(at: code.location).x - box.padding.width / 2
                let end = code.upperBound < range.upperBound
                    ? line.locationForCharacter(at: code.upperBound).x + box.padding.width / 2
                    : line.typographicBounds.width
                let origin = line.typographicBounds.origin
                let baseline = origin.y + line.glyphOrigin.y
                let sides = decoration.isRightToLeft
                    ? extents(of: code).map { ($0.lowerBound - box.padding.width / 2, $0.upperBound + box.padding.width / 2) }
                    : [(origin.x + start, origin.x + end)]
                for (left, right) in sides {
                    let rect = CGRect(
                        x: point.x + left,
                        y: point.y + baseline - font.ascender - box.padding.height,
                        width: right - left,
                        height: font.ascender - font.descender + 2 * box.padding.height
                    )
                    box.draw(in: context.alignedToPixels(rect), of: context)
                }
            }
        }
    }

    /// Where, across the fragment, the characters of `range` are set. In text that runs both ways
    /// their ends do not tell.
    private func extents(of range: NSRange) -> [ClosedRange<CGFloat>] {
        guard let textLayoutManager, let content = textLayoutManager.textContentManager,
              let start = content.location(rangeInElement.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length),
              let textRange = NSTextRange(location: start, end: end)
        else { return [] }
        var extents: [ClosedRange<CGFloat>] = []
        textLayoutManager.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            extents.append((frame.minX - layoutFragmentFrame.minX)...(frame.maxX - layoutFragmentFrame.minX))
            return true
        }
        return extents
    }
}

extension CGRect {
    fileprivate func inset(top: CGFloat) -> CGRect {
        CGRect(x: minX, y: minY + top, width: width, height: max(height - top, 0))
    }
}

extension CGContext {
    fileprivate func alignedToPixels(_ rect: CGRect) -> CGRect {
        let device = convertToDeviceSpace(rect)
        let left = device.minX.rounded()
        let top = device.minY.rounded()
        return convertToUserSpace(CGRect(
            x: left,
            y: top,
            width: max(device.maxX.rounded() - left, 1),
            height: max(device.maxY.rounded() - top, 1)
        ))
    }
}
