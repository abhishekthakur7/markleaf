/// A stretch of code between two marks that is read in a way of its own.
final class CodeRegion: Sendable {
    enum Content: Sendable {
        /// Is all of the region's kind, but for the regions within it.
        case text(escape: UInt16? = nil, inner: [CodeRegion] = [])
        /// In another language, or `nil` for the one around it.
        case code(CodeLanguage?)
        /// In the language around it up to a `:` outside brackets. What follows is text of the string around it
        /// that says how to write the value, where another field opens with a single mark.
        case field
        /// In the language around it, but `<<` shifts, so no here document opens.
        case arithmetic
    }

    /// Where the opening mark is not one, or is more than itself.
    enum Condition: Sendable {
        case none
        /// Not within a word or right after one.
        case apartFromWords
        /// Not doubled, which is how some languages write the character itself.
        case single
        /// Closes after a single character, as opposed to a lifetime.
        case character
        /// Is not a division, going by what is before it.
        case regularExpression
        /// Goes on with a name, which belongs to the mark.
        case name
        /// Goes on with a word, which on a line by itself closes the region. That starts on the next line, so
        /// the rest of this one is code.
        case hereDocument
        /// Goes on with any number of `#` and the quotes the closing mark starts with. That one has as many
        /// `#` after its own.
        case hashes
        /// Goes on with a delimiter and `(`. The closing mark has `)` and the delimiter before it.
        case delimiter
        /// Goes on with a tag, which may be empty, and the opening mark once more, not within a word. The closing
        /// mark is all of that.
        case dollarTag
        /// Is not a subscript, going by what is around it, and closes on the same line.
        case bracketedName
        /// Only where its last character comes once more.
        case doubled
        /// As `apartFromWords`, and right after a `)` unless that ends a substitution, which is part of a word.
        case shellComment
        /// Stands where a command starts and has `in` further on. Its closing mark is a whole word.
        case caseStatement
        /// Goes on with a delimiter, which before a quote closes it: the other of a pair for a bracket.
        case quoteDelimiter
        /// As `dollarTag`, where `$$` also starts a name. Before one, it is a quote only after `as` or `do`, or
        /// with a `$$` further on that no name follows.
        case dollarTagOrName
        /// First on its line and goes on with a name.
        case startsLine
        /// Is where the value of a key or an item of a list begins.
        case startsValue
    }

    let open: CodePattern
    /// `nil` for the end of the line.
    let close: CodePattern?
    /// Within the region, calls for one more closing mark.
    let nested: CodePattern?
    let kind: CodeToken.Kind?
    let content: Content
    let condition: Condition
    let spansLines: Bool
    /// Whether, once closed, it goes on where its closing mark begins a later line, with nothing but blanks and
    /// comments between.
    let isResumable: Bool
    /// Whether its closing mark ends it wherever it is, along with all that was opened within.
    let isBinding: Bool
    /// Whether, still open, it ends before a line indented no further than the one it opened on.
    let needsIndent: Bool

    init(
        _ open: CodePattern, _ close: CodePattern?, nested: CodePattern? = nil, _ kind: CodeToken.Kind?,
        _ content: Content = .text(), when condition: Condition = .none, spansLines: Bool = false,
        isResumable: Bool = false, isBinding: Bool = false,
        needsIndent: Bool = false
    ) {
        self.open = open
        self.close = close
        self.nested = nested
        self.kind = kind
        self.content = content
        self.condition = condition
        self.spansLines = spansLines
        self.isResumable = isResumable
        self.isBinding = isBinding
        self.needsIndent = needsIndent
    }

    /// A token that is nothing but its opening mark, so nothing goes on within it.
    static func token(_ mark: CodePattern, _ kind: CodeToken.Kind? = nil) -> CodeRegion {
        CodeRegion(mark, "", kind)
    }

    var isOnlyOpening: Bool { close?.units.isEmpty == true }

    var isArithmetic: Bool {
        if case .arithmetic = content { true } else { false }
    }

    func closes(at index: Int, in line: ArraySlice<UInt16>) -> Bool {
        guard let close, close.matches(at: index, in: line) else { return false }
        let end = index + close.units.count
        return condition != .caseStatement || end == line.endIndex || !line[end].isWordPart
    }

    func opens(at index: Int, in line: ArraySlice<UInt16>) -> Bool {
        guard open.matches(at: index, in: line) else { return false }
        let next = index + open.units.count
        func unit(_ index: Int) -> UInt16? { line.indices.contains(index) ? line[index] : nil }

        switch condition {
        case .none:
            return true
        case .apartFromWords:
            return isApartFromWords(index, in: line)
        case .shellComment:
            if isApartFromWords(index, in: line) { return true }
            return unit(index - 1) == .init(ascii: ")") && unit(index - 2) != .backslash
                && !endsSubstitution(index - 1, in: line)
        case .doubled:
            return unit(next) == open.units.last
        case .caseStatement:
            // Looking no further keeps a very long line quick.
            return isCommandStart(index, in: line) && unit(next)?.isBlank == true && hasIn(line[next...].prefix(200))
        case .startsLine:
            return line[..<index].allSatisfy(\.isBlank) && unit(next)?.isLetter == true
        case .startsValue:
            return isValueStart(index, in: line)
        case .dollarTagOrName:
            return learnedClose(openingAt: index, in: line) != nil && !isName(at: index, in: line)
        case .single:
            let before = line[..<index].reversed().prefix { $0 == open.units[0] }
            return unit(next) != open.units[0] && before.count.isMultiple(of: 2)
        case .character:
            if unit(next) == .backslash { return true }
            return close?.units.first.map { unit(next + 1) == $0 || unit(next + 2) == $0 && UTF16.isLeadSurrogate(line[next]) } ?? false
        case .regularExpression:
            let before = line[..<index].last { !$0.isBlank }
            guard before.map({ "(,=:[!&|?{};+*%~^>".utf16.contains($0) }) ?? true else { return false }
            guard let first = unit(next), !first.isBlank, first != .init(ascii: ">") else { return false }
            return line[next...].contains(open.units[0])
        case .name:
            return unit(next).map(\.isLetter) ?? false
        case .bracketedName:
            if let before = unit(index - 1), before.isWordPart || ")]\"'`".utf16.contains(before) { return false }
            guard let first = unit(next), first.isWordPart && !first.isDigit || "#@".utf16.contains(first),
                  let mark = close?.units.first
            else { return false }
            return line[next...].contains(mark)
        case .hereDocument, .hashes, .delimiter, .dollarTag, .quoteDelimiter:
            return learnedClose(openingAt: index, in: line) != nil
        }
    }

    /// For the conditions under which the opening mark says how the closing one is written: that one, which
    /// for a here document is the word on its line, and where the opening one ends.
    func learnedClose(openingAt index: Int, in line: ArraySlice<UInt16>) -> (close: CodePattern, end: Int)? {
        let start = index + open.units.count
        let closeUnits = close?.units ?? []
        switch condition {
        case .hereDocument:
            return hereDocumentWord(openingAt: index, in: line)
        case .hashes:
            let hashes = line[start...].prefix { $0 == .init(ascii: "#") }
            let quotes = closeUnits.prefix { $0 == .init(ascii: "\"") }
            guard line[hashes.endIndex...].starts(with: quotes) else { return nil }
            return (CodePattern(units: closeUnits + hashes), hashes.endIndex + quotes.count)
        case .delimiter:
            // The language allows no more than 16.
            let delimiter = line[start...].prefix(17).prefix { !$0.isBlank && !"()\\".utf16.contains($0) }
            guard delimiter.count <= 16, line[delimiter.endIndex...].first == .init(ascii: "(") else { return nil }
            return (CodePattern(units: [.init(ascii: ")")] + delimiter + closeUnits), delimiter.endIndex + 1)
        case .quoteDelimiter:
            guard start < line.endIndex, !line[start].isBlank else { return nil }
            let other: UInt16 = switch line[start] {
            case .init(ascii: "["): .init(ascii: "]")
            case .init(ascii: "{"): .init(ascii: "}")
            case .init(ascii: "("): .init(ascii: ")")
            case .init(ascii: "<"): .init(ascii: ">")
            default: line[start]
            }
            return (CodePattern(units: [other] + closeUnits), start + 1)
        case .dollarTag, .dollarTagOrName:
            if line[..<index].last?.isWordPart == true { return nil }
            let tag = line[start...].prefix { $0.isWordPart && $0 != open.units[0] }
            guard tag.first?.isDigit != true, line[tag.endIndex...].first == open.units[0] else { return nil }
            return (CodePattern(units: open.units + tag + open.units), tag.endIndex + 1)
        case .none, .apartFromWords, .single, .character, .regularExpression, .name, .bracketedName, .doubled,
             .shellComment, .caseStatement, .startsLine, .startsValue:
            return nil
        }
    }

    private func isApartFromWords(_ index: Int, in line: ArraySlice<UInt16>) -> Bool {
        line[..<index].last.map { $0.isBlank || "([{,;:|&=".utf16.contains($0) } ?? true
    }

    /// Whether the `)` at `end` closes `$(`, `<(` or the like, going by the line alone.
    private func endsSubstitution(_ end: Int, in line: ArraySlice<UInt16>) -> Bool {
        var depth = 0
        for index in line[...end].indices.reversed() {
            if line[index] == .init(ascii: ")") {
                depth += 1
            } else if line[index] == .init(ascii: "(") {
                depth -= 1
                if depth == 0 {
                    return index > line.startIndex && "$<>=@?*+!".utf16.contains(line[index - 1])
                }
            }
        }
        return false
    }

    private func word(endingBefore index: Int, in line: ArraySlice<UInt16>) -> String {
        let before = line[..<index].reversed().drop { $0.isBlank }
        return String(decoding: before.prefix { $0.isWordPart }.reversed(), as: UTF16.self)
    }

    private func isCommandStart(_ index: Int, in line: ArraySlice<UInt16>) -> Bool {
        guard let before = line[..<index].last(where: { !$0.isBlank }) else { return true }
        return ";(|&{)`".utf16.contains(before) || ["then", "do", "else"].contains(word(endingBefore: index, in: line))
    }

    private func hasIn(_ rest: ArraySlice<UInt16>) -> Bool {
        let word = CodePattern("in")
        return rest.indices.dropFirst().contains { index in
            rest[index - 1].isBlank && word.matches(at: index, in: rest)
                && (index + 2 == rest.endIndex || rest[index + 2].isBlank)
        }
    }

    private func isValueStart(_ index: Int, in line: ArraySlice<UInt16>) -> Bool {
        // The brackets of flow collections are part of the value, so what counts is before them.
        var before = line[..<index]
        var isBracketed = false
        while let last = before.lastIndex(where: { !$0.isBlank }), "[{".utf16.contains(before[last]) {
            before = before[..<last]
            isBracketed = true
        }
        guard let last = before.lastIndex(where: { !$0.isBlank }) else { return isBracketed }
        let isApart = last + 1 < before.endIndex
        return switch before[last] {
        case .init(ascii: ":"): isApart
        case .init(ascii: "-"): isApart && before[..<last].allSatisfy { $0.isBlank || $0 == .init(ascii: "-") }
        default: false
        }
    }

    /// Whether the `$$` at `index` starts a name, such as Oracle's `$$plsql_unit`, rather than a quote.
    private func isName(at index: Int, in line: ArraySlice<UInt16>) -> Bool {
        func startsName(_ index: Int) -> Bool {
            index < line.endIndex && (line[index].isLetter || line[index] == .init(ascii: "_"))
        }
        let marks = CodePattern("$$")
        // Looking through the rest of a very long line for each would take far too long.
        guard line.endIndex - index <= 5_000, marks.matches(at: index, in: line), startsName(index + 2),
              !["as", "do"].contains(word(endingBefore: index, in: line).lowercased())
        else { return false }
        return !line[(index + 2)...].indices.contains { marks.matches(at: $0, in: line) && !startsName($0 + 2) }
    }

    private func hereDocumentWord(
        openingAt index: Int, in line: ArraySlice<UInt16>
    ) -> (close: CodePattern, end: Int)? {
        var rest = line[(index + open.units.count)...]
        if rest.first == .init(ascii: "-") { rest = rest.dropFirst() }
        rest = rest.drop { $0.isBlank }
        // In quotes the word may be anything.
        if let quote = rest.first, "'\"".utf16.contains(quote) {
            let word = rest.dropFirst().prefix { $0 != quote }
            guard !word.isEmpty, word.endIndex < line.endIndex else { return nil }
            return (CodePattern(units: Array(word)), word.endIndex + 1)
        }
        if rest.first == .backslash { rest = rest.dropFirst() }
        // Not all the shell allows, so that the right side of a shift is seldom taken for one.
        guard let first = rest.first, first.isLetter || "_!.@%+*?:,~^".utf16.contains(first) else { return nil }
        let word = rest.prefix { !$0.isBlank && !";&|<>()'\"`\\".utf16.contains($0) }
        return (CodePattern(units: Array(word)), word.endIndex)
    }
}
