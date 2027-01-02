import Foundation

/// Reads code line by line from the start. What it carries from one line to the next is a small value,
/// so a copy is all it takes to go on from the same place later.
struct CodeLexer {
    private struct Frame {
        let region: CodeRegion
        /// The region's, unless its opening mark says how it is written.
        var close: CodePattern?
        /// What code directly in the region is written in.
        let language: CodeLanguage
        /// How many closing marks are still to come before the one that counts. In a field, `(` and `[`
        /// count too.
        var depth = 0
        /// Whether a field is past its `:`.
        var isFormat = false
        /// Of the line it opened on.
        var indent = 0

        init(region: CodeRegion, language: CodeLanguage) {
            self.region = region
            self.language = language
            close = region.close
        }

        /// Whether it is where code goes in a string, which may then go on over lines.
        var holdsStringOpen: Bool {
            if case .field = region.content { !isFormat } else { false }
        }
    }

    private typealias Line = ArraySlice<UInt16>

    private let language: CodeLanguage
    private let quoteDepth: Int
    private var frames: [Frame] = []
    /// Here documents opened so far, which start where the line they are on ends, the first one first.
    private var waiting: [Frame] = []
    /// The string just closed that a later line may go on with.
    private var resumable: CodeRegion?

    /// `quoteDepth` is how many quotes the code is in, whose marks at the start of each line are not code.
    init(_ language: CodeLanguage, quoteDepth: Int) {
        self.language = language
        self.quoteDepth = quoteDepth
    }

    mutating func tokens(in line: ArraySlice<UInt16>) -> [CodeToken] {
        var tokens: [CodeToken]? = []
        let content = line.prefix { !$0.isLineEnd }
        read(content, into: &tokens)
        return tokens ?? []
    }

    /// Reads any number of lines only for what they mean to those after them.
    mutating func skip(_ lines: ArraySlice<UInt16>) {
        var tokens: [CodeToken]?
        var start = lines.startIndex
        while start < lines.endIndex {
            var end = start
            while end < lines.endIndex, !lines[end].isLineEnd { end += 1 }
            read(lines[start..<end], into: &tokens)
            let isPair = end + 1 < lines.endIndex && lines[end] == 0x0D && lines[end + 1] == 0x0A
            start = end + (isPair ? 2 : 1)
        }
    }

    private func withoutQuoteMarks(_ line: Line) -> Line {
        var line = line
        for _ in 0..<quoteDepth {
            let rest = line.drop { $0.isBlank }
            guard rest.first == .init(ascii: ">") else { break }
            line = rest.dropFirst()
            if line.first?.isBlank == true { line = line.dropFirst() }
        }
        return line
    }

    private mutating func read(_ line: Line, into tokens: inout [CodeToken]?) {
        let line = withoutQuoteMarks(line)
        if let frame = frames.last, frame.region.needsIndent, let indent = indent(of: line), indent <= frame.indent {
            frames.removeLast()
        }
        var index = line.startIndex
        var boundEnd: Int?
        if frames.last?.region.condition == .hereDocument {
            index = readHereDocument(upToBindingMark(line, from: index, &boundEnd), into: &tokens)
        } else if let region = resumable {
            index = resume(region, in: line, into: &tokens)
        }
        var isContinued = false
        while index < line.endIndex {
            let part = upToBindingMark(line, from: index, &boundEnd)
            if index == part.endIndex {
                index = closeBindingRegion(at: index, into: &tokens)
                isContinued = false
            } else if let frame = frames.last, case .text(let escape, let inner) = frame.region.content {
                index = readText(part, from: index, escape: escape, inner: inner, isContinued: &isContinued, into: &tokens)
            } else if frames.last?.isFormat == true {
                index = readFormat(part, from: index, into: &tokens)
            } else {
                index = readCode(part, from: index, into: &tokens)
            }
        }
        if !isContinued {
            endLine()
        }
    }

    /// `nil` for a blank line.
    private func indent(of line: Line) -> Int? {
        line.firstIndex { !$0.isBlank }.map { $0 - line.startIndex }
    }

    /// The line, or what of it comes before the mark that ends a binding region, whatever is open within that.
    /// `end` is where that was last found to be, which holds until reading has passed it.
    private func upToBindingMark(_ line: Line, from start: Int, _ end: inout Int?) -> Line {
        guard let frame = frames.last(where: { $0.region.binding != .none }) else { return line }
        if let end, end >= start { return line[..<end] }
        var index = start
        while index < line.endIndex, !frame.region.closes(at: index, in: line) {
            index += frame.region.binding == .unlessEscaped && line[index] == .backslash ? 2 : 1
        }
        let found = min(index, line.endIndex)
        end = found
        return line[..<found]
    }

    /// Returns where reading goes on, after the closing mark at `start` unless that is not the region's to read.
    private mutating func closeBindingRegion(at start: Int, into tokens: inout [CodeToken]?) -> Int {
        guard let index = frames.lastIndex(where: { $0.region.binding != .none }) else { return start }
        let frame = frames[index]
        frames.removeSubrange(index...)
        guard frame.region.binding != .endTag else { return start }
        let end = start + (frame.close?.units.count ?? 0)
        add(frame.region.kind, start..<end, to: &tokens)
        return end
    }

    /// The closing word closes it by itself, or with the closing mark of the code around right after it, as in
    /// `EOF)`, where reading goes on.
    private mutating func readHereDocument(_ line: Line, into tokens: inout [CodeToken]?) -> Int {
        let start = line.firstIndex { !$0.isBlank } ?? line.endIndex
        if let word = frames.last?.close, word.matches(at: start, in: line) {
            let end = start + word.units.count
            if let around = frames.dropLast().last, case .code = around.region.content,
               around.close?.matches(at: end, in: line) == true {
                frames.removeLast()
                add(.literal, line.startIndex..<end, to: &tokens)
                return end
            }
            if line[end...].allSatisfy(\.isBlank) {
                frames.removeLast()
            }
        }
        add(.literal, line.startIndex..<line.endIndex, to: &tokens)
        return line.endIndex
    }

    private mutating func resume(_ region: CodeRegion, in line: Line, into tokens: inout [CodeToken]?) -> Int {
        let start = line.firstIndex { !$0.isBlank } ?? line.endIndex
        guard let mark = region.close, mark.matches(at: start, in: line) else {
            if !isOnlyComment(line[start...]) {
                resumable = nil
            }
            return line.startIndex
        }
        resumable = nil
        frames.append(Frame(region: region, language: frames.last?.language ?? language))
        let end = start + mark.units.count
        add(region.kind, start..<end, to: &tokens)
        return end
    }

    private func isOnlyComment(_ rest: Line) -> Bool {
        let rest = rest.drop { $0.isBlank }
        guard !rest.isEmpty else { return true }
        let region = (frames.last?.language ?? language).region(openingAt: rest.startIndex, in: rest)
        return region?.kind == .comment && region?.close == nil
    }

    /// Cuts off the regions that do not go on to the next line, and starts those that waited for it.
    private mutating func endLine() {
        while let last = frames.lastIndex(where: { !$0.region.spansLines }),
              !frames[(last + 1)...].contains(where: \.holdsStringOpen) {
            frames.removeSubrange(last...)
        }
        // A line that ends within a string does not end for the language.
        if case .text = frames.last?.region.content { return }
        frames += waiting.reversed()
        waiting = []
    }

    /// Each of these returns where it left off, at the latest when a region opens or closes.
    private mutating func readText(
        _ line: Line, from start: Int, escape: UInt16?, inner: [CodeRegion], isContinued: inout Bool,
        into tokens: inout [CodeToken]?
    ) -> Int {
        let frame = frames[frames.count - 1]
        let region = frame.region
        // A region that ends with its line has nothing to escape but the line end.
        if region.close == nil, let escape {
            isContinued = line.last { !$0.isBlank } == escape
            add(region.kind, start..<line.endIndex, to: &tokens)
            return line.endIndex
        }
        var index = start
        while index < line.endIndex {
            if !inner.isEmpty, let opened = inner.first(where: { $0.opens(at: index, in: line) }) {
                add(region.kind, start..<index, to: &tokens)
                return open(opened, at: index, in: line, within: frame.language, into: &tokens)
            }
            if line[index] == escape {
                isContinued = index + 1 == line.endIndex
                // A mark that is written by doubling it cannot be escaped as well.
                let isBeforeSuchMark = !isContinued
                    && inner.contains { $0.condition == .single && $0.open.units[0] == line[index + 1] }
                index += isBeforeSuchMark ? 1 : 2
            } else if let nested = region.nested, nested.matches(at: index, in: line) {
                frames[frames.count - 1].depth += 1
                index += nested.units.count
            } else if let close = frame.close, close.matches(at: index, in: line) {
                index += close.units.count
                if frames[frames.count - 1].depth > 0 {
                    frames[frames.count - 1].depth -= 1
                    continue
                }
                frames.removeLast()
                add(region.kind, start..<index, to: &tokens)
                if region.isResumable, isOnlyComment(line[index...]) {
                    resumable = region
                }
                if region.kind == .literal, case .key = frame.language.colon,
                   isColon(at: endOfBlanks(in: line, from: index), in: line) {
                    markLast(as: .type, in: &tokens)
                }
                return index
            } else {
                index += 1
            }
        }
        add(region.kind, start..<line.endIndex, to: &tokens)
        return line.endIndex
    }

    private mutating func readCode(_ line: Line, from start: Int, into tokens: inout [CodeToken]?) -> Int {
        let region = frames.last?.region
        let language = frames.last?.language ?? language
        var index = start
        while index < line.endIndex {
            if let region {
                if let close = region.close, region.closes(at: index, in: line) {
                    let end = index + close.units.count
                    if frames[frames.count - 1].depth == 0 {
                        frames.removeLast()
                        add(region.kind, index..<end, to: &tokens)
                        if let body = region.body, line[..<index].last != .init(ascii: "/") {
                            frames.append(Frame(region: body, language: body.language(within: language)))
                        }
                        return end
                    }
                    frames[frames.count - 1].depth -= 1
                    index = end
                    continue
                }
                if let nested = region.nested, nested.matches(at: index, in: line) {
                    frames[frames.count - 1].depth += 1
                    index += nested.units.count
                    continue
                }
                if case .field = region.content {
                    readFieldMark(line[index])
                    if frames[frames.count - 1].isFormat { return index + 1 }
                }
            }
            let traits = language.traits(of: line[index])
            let next = index + 1 < line.endIndex ? line[index + 1] : 0
            let isBeforeDigit = next.isDigit
            if traits.contains(.opensRegion),
               let opened = language.region(openingAt: index, in: line),
               !(opened.condition == .hereDocument && region?.isArithmetic == true) {
                return open(opened, at: index, in: line, within: language, into: &tokens)
            }
            if traits.contains(.digit) {
                let end = endOfNumber(in: line, from: index)
                add(.literal, index..<end, to: &tokens)
                index = end
            } else if traits.contains(.startsWord), !(isBeforeDigit && line[index] == .init(ascii: "-")) {
                let end = endOfWord(in: line, from: index + 1, language)
                if tokens != nil {
                    add(kind(ofWord: index..<end, in: line, language), index..<end, to: &tokens)
                }
                index = end
            } else if traits.contains(.sigil), language.traits(of: next).contains(.followsSigil),
                      !(isBeforeDigit && line[index] == .init(ascii: ".")) {
                let end = endOfWord(in: line, from: index + 1, language, .followsSigil)
                add(language.sigils[line[index]], index..<end, to: &tokens)
                index = end
            } else {
                index += 1
            }
        }
        return index
    }

    /// Counts brackets with the braces of the field, to tell its `:` from one within them.
    private mutating func readFieldMark(_ unit: UInt16) {
        let top = frames.count - 1
        if "([".utf16.contains(unit) {
            frames[top].depth += 1
        } else if ")]".utf16.contains(unit) {
            frames[top].depth = max(0, frames[top].depth - 1)
        } else if unit == .init(ascii: ":") {
            frames[top].isFormat = frames[top].depth == 0
        }
    }

    /// What is past the `:` of a field. Another field opens there, and so does whatever else the string
    /// around it reads within itself.
    private mutating func readFormat(_ line: Line, from start: Int, into tokens: inout [CodeToken]?) -> Int {
        let field = frames[frames.count - 1]
        var inner: [CodeRegion] = []
        for frame in frames.reversed() {
            if case .text(_, let regions) = frame.region.content {
                inner = regions
                break
            }
        }
        var index = start
        while index < line.endIndex {
            // Unlike in the string, a doubled mark is two fields here.
            let isField = field.region.open.matches(at: index, in: line)
            if let opened = isField ? field.region : inner.first(where: { $0.opens(at: index, in: line) }) {
                add(.literal, start..<index, to: &tokens)
                return open(opened, at: index, in: line, within: field.language, into: &tokens)
            }
            if let close = field.close, close.matches(at: index, in: line) {
                add(.literal, start..<index, to: &tokens)
                frames.removeLast()
                return index + close.units.count
            }
            index += 1
        }
        add(.literal, start..<line.endIndex, to: &tokens)
        return line.endIndex
    }

    private mutating func open(
        _ region: CodeRegion, at index: Int, in line: Line, within language: CodeLanguage, into tokens: inout [CodeToken]?
    ) -> Int {
        var frame = Frame(region: region, language: region.language(within: language))
        var end = index + region.open.units.count
        if region.needsIndent {
            frame.indent = indent(of: line) ?? 0
        }
        if region.condition == .name {
            end = endOfWord(in: line, from: end, language)
        } else if let learned = region.learnedClose(openingAt: index, in: line) {
            frame.close = learned.close
            end = learned.end
        }
        if region.condition == .hereDocument {
            waiting.append(frame)
        } else if !region.isOnlyOpening {
            frames.append(frame)
        }
        add(region.kind, index..<end, to: &tokens)
        return end
    }

    // MARK: Words and numbers

    private func endOfWord(
        in line: Line, from start: Int, _ language: CodeLanguage, _ part: CodeLanguage.Traits = .continuesWord
    ) -> Int {
        var end = start
        while end < line.endIndex, language.traits(of: line[end]).contains(part) { end += 1 }
        return end
    }

    /// Takes in a fraction, an exponent, separators and a unit.
    private func endOfNumber(in line: Line, from start: Int) -> Int {
        func isDigit(_ index: Int) -> Bool { index < line.endIndex && line[index].isDigit }
        let isHexadecimal = start + 1 < line.endIndex && line[start + 1] | 0x20 == .init(ascii: "x")
        var end = start
        while end < line.endIndex {
            let unit = line[end]
            let isPart = switch unit {
            case .init(ascii: "."): isDigit(end + 1)
            // Hexadecimal digits that are letters are separated too.
            case .init(ascii: "'"):
                isDigit(end + 1) || isHexadecimal && end + 1 < line.endIndex && line[end + 1].isLetter
            case .init(ascii: "+"), .init(ascii: "-"):
                !isHexadecimal && end > start && line[end - 1] | 0x20 == .init(ascii: "e") && isDigit(end + 1)
            default: unit.isLetter || isDigit(end) || unit == .init(ascii: "_")
            }
            guard isPart else { break }
            end += 1
        }
        return end
    }

    private func kind(ofWord range: Range<Int>, in line: Line, _ language: CodeLanguage) -> CodeToken.Kind? {
        let end = range.upperBound
        var word = String(decoding: line[range], as: UTF16.self)
        let isCapital = line[range.lowerBound].isUppercase
        // Of all capitals, a word with `_` in it is a constant.
        let isConstant = word.utf8.contains(UInt8(ascii: "_")) && !word.utf8.contains { (0x61...0x7A).contains($0) }
        if language.ignoresCase {
            word = word.lowercased()
        }

        var isLabel = false
        switch language.colon {
        case .nothing: break
        case .key:
            let colon = endOfBlanks(in: line, from: end)
            if isColon(at: colon, in: line), colon + 1 == line.endIndex || line[colon + 1].isBlank { return .type }
        case .label(let exceptions):
            isLabel = isColon(at: end, in: line) && !exceptions.contains(word)
        }
        let before = range.lowerBound - 1
        let dot = UInt16(ascii: ".")
        let isMember = before >= line.startIndex && line[before] == dot
            && !(before > line.startIndex && line[before - 1] == dot)
        if !isMember, !isLabel {
            if language.keywords.contains(word) { return .keyword }
            if language.types.contains(word) { return .type }
            if language.functions.contains(word) { return .function }
        }
        let isCalled = language.calls.contains { $0.matches(at: end, in: line) }
        let isBeforeQuote = end < line.endIndex && "\"'".utf16.contains(line[end])
        let isPrefix = isBeforeQuote && language.stringPrefixes.contains(word)
        if isCapital, !isConstant, !isPrefix {
            switch language.capital {
            case .nothing: break
            case .type: return .type
            case .typeUnlessCalled: return isCalled ? .function : .type
            }
        }
        return isCalled ? .function : language.otherWords
    }

    private func endOfBlanks(in line: Line, from start: Int) -> Int {
        line[start...].firstIndex { !$0.isBlank } ?? line.endIndex
    }

    private func isColon(at index: Int, in line: Line) -> Bool {
        let colon = UInt16(ascii: ":")
        guard index < line.endIndex, line[index] == colon else { return false }
        return index + 1 == line.endIndex || line[index + 1] != colon
    }

    // MARK: Tokens

    private func add(_ kind: CodeToken.Kind?, _ range: Range<Int>, to tokens: inout [CodeToken]?) {
        guard let kind, !range.isEmpty else { return }
        var start = range.lowerBound
        if let last = tokens?.last, last.kind == kind, last.range.upperBound == start {
            start = last.range.location
            tokens?.removeLast()
        }
        tokens?.append(CodeToken(range: NSRange(start..<range.upperBound), kind: kind))
    }

    private func markLast(as kind: CodeToken.Kind, in tokens: inout [CodeToken]?) {
        guard let last = tokens?.popLast() else { return }
        tokens?.append(CodeToken(range: last.range, kind: kind))
    }
}
