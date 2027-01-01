/// Reads the link definitions a paragraph's text starts with, by the parser's own rules.
///
/// The parser takes these off the paragraph once it is complete, without a trace of where the rest
/// begins.
struct LeadingLinkDefinitions {
    private static let longestLabel = 1000
    private static let deepestParentheses = 32

    /// How many lines of `text` the definitions take up. Lines in `text` end with a line feed.
    static func lineCount(in text: [UInt8]) -> Int {
        var scan = LeadingLinkDefinitions(text: text)
        var end = 0
        while scan.skipDefinition() {
            end = scan.index
        }
        return text[..<end].count { $0 == lineFeed }
    }

    private static let lineFeed = UInt8(ascii: "\n")

    private let text: [UInt8]
    private var index = 0

    private init(text: [UInt8]) {
        self.text = text
    }

    private var next: UInt8? { index < text.count ? text[index] : nil }

    private mutating func skipDefinition() -> Bool {
        let definesAttributes = skip(UInt8(ascii: "^"))
        guard skipLabel(), skip(UInt8(ascii: ":")) else { return false }
        skipBlanksAndLineEnd()
        if definesAttributes {
            let start = index
            while let byte = next, byte != Self.lineFeed {
                index += 1
            }
            return index > start && skip(Self.lineFeed)
        }
        guard skipDestination() else { return false }
        let destinationEnd = index
        skipBlanksAndLineEnd()
        if index > destinationEnd, skipTitle(), skipRestOfLine() {
            return true
        }
        index = destinationEnd
        return skipRestOfLine()
    }

    private mutating func skip(_ byte: UInt8) -> Bool {
        guard next == byte else { return false }
        index += 1
        return true
    }

    private mutating func skipBlanks() {
        while next?.isBlank == true {
            index += 1
        }
    }

    private mutating func skipBlanksAndLineEnd() {
        skipBlanks()
        if skip(Self.lineFeed) {
            skipBlanks()
        }
    }

    private mutating func skipRestOfLine() -> Bool {
        skipBlanks()
        return skip(Self.lineFeed)
    }

    /// Steps over one character, or two when the first escapes the second.
    private mutating func skipCharacter() {
        let escapes = next == UInt8(ascii: "\\") && index + 1 < text.count && text[index + 1].isASCIIPunctuation
        index += escapes ? 2 : 1
    }

    private mutating func skipLabel() -> Bool {
        guard skip(UInt8(ascii: "[")) else { return false }
        let start = index
        while let byte = next, byte != UInt8(ascii: "["), byte != UInt8(ascii: "]") {
            skipCharacter()
        }
        let label = text[start..<index]
        return label.count <= Self.longestLabel
            && label.contains { !$0.isBlank && $0 != Self.lineFeed }
            && skip(UInt8(ascii: "]"))
    }

    private mutating func skipDestination() -> Bool {
        if skip(UInt8(ascii: "<")) {
            while let byte = next, byte != UInt8(ascii: ">") {
                if byte == Self.lineFeed || byte == UInt8(ascii: "<") { return false }
                index += byte == UInt8(ascii: "\\") ? 2 : 1
            }
            return skip(UInt8(ascii: ">"))
        }
        let start = index
        var depth = 0
        while let byte = next, !byte.isBlank, byte != Self.lineFeed {
            if byte == UInt8(ascii: "(") {
                depth += 1
                if depth > Self.deepestParentheses { return false }
            } else if byte == UInt8(ascii: ")") {
                if depth == 0 { break }
                depth -= 1
            }
            skipCharacter()
        }
        return index > start
    }

    /// A closing character after a backslash ends the title only when no later one does.
    private mutating func skipTitle() -> Bool {
        guard let opening = next,
              [UInt8(ascii: "\""), UInt8(ascii: "'"), UInt8(ascii: "(")].contains(opening)
        else { return false }
        let closing = opening == UInt8(ascii: "(") ? UInt8(ascii: ")") : opening
        var end: Int?
        for position in (index + 1)..<text.count where text[position] == closing || text[position] == opening {
            let isEscaped = text[position - 1] == UInt8(ascii: "\\")
            if text[position] == closing {
                end = position + 1
            }
            if !isEscaped { break }
        }
        guard let end else { return false }
        index = end
        return true
    }
}

private extension UInt8 {
    var isASCIIPunctuation: Bool {
        switch self {
        case UInt8(ascii: "!")...UInt8(ascii: "/"), UInt8(ascii: ":")...UInt8(ascii: "@"),
             UInt8(ascii: "[")...UInt8(ascii: "`"), UInt8(ascii: "{")...UInt8(ascii: "~"): true
        default: false
        }
    }
}
