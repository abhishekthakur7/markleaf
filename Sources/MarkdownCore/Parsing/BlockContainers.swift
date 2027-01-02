/// The quotes and list items around a block, and what they take off the start of each of its lines.
///
/// The parser matches a line against the open containers from the outside in: a quote needs its
/// marker, a list item needs its indentation. A paragraph can go on lazily on a line that matches
/// only some of them, and what the others would have taken off is then part of its text, be it
/// indentation or a `>`.
struct BlockContainers {
    private enum Container {
        /// A run of quotes, each directly in the one before. Counting them keeps the cost of entering
        /// one the same at any depth.
        case quotes(Int)
        /// `width` is how many columns the item's marker and indentation take up.
        case item(firstLine: Int, width: Int, isTight: Bool)
    }

    /// What opens a list item, in the source's bytes.
    struct Marker {
        var line: Int
        /// The marker with the blanks and the checkbox that belong to it.
        var range: Range<Int>
        var checkbox: Range<Int>?
    }

    /// What a line of a block holds besides the containers' share of it.
    struct LineContent {
        /// The quote markers taken off the line, each with the space after it.
        var quoteMarkers: [Range<Int>] = []
        /// The indentation taken off the line. A tab taken only in part is left out.
        var indentation: [Range<Int>] = []
        /// The blanks between the containers' share and the text. On a line that opens an item they
        /// belong to its marker instead.
        var ownIndentation = 0..<0
        /// Where the text a paragraph keeps of the line starts.
        var textStart = 0
        /// How many spaces the parser puts before that text, for a tab a container took only part of.
        var addedSpaces = 0
        /// What the containers leave of a tab they take only part of, before any lazy or code indentation.
        var columnsLeftOfTab = 0
    }

    private let lines: LineIndex
    private var containers: [Container] = []

    init(lines: LineIndex) {
        self.lines = lines
    }

    var quoteDepth: Int {
        containers.reduce(0) { depth, container in
            if case .quotes(let count) = container { depth + count } else { depth }
        }
    }

    var listLevel: Int {
        containers.count { if case .item = $0 { true } else { false } }
    }

    /// Where the lists among the containers put a block, or `nil` when there are none.
    var listPlacement: ListPlacement? {
        var level = 0
        var isInnermostTight = false
        var quoteLevels: [Int] = []
        for container in containers {
            switch container {
            case .quotes(let count):
                if level > 0 { quoteLevels += repeatElement(level, count: count) }
            case .item(_, _, let isTight):
                level += 1
                isInnermostTight = isTight
            }
        }
        return level > 0 ? ListPlacement(level: level, isTight: isInnermostTight, quoteLevels: quoteLevels) : nil
    }

    func enteringQuote() -> BlockContainers {
        var inner = self
        if case .quotes(let count) = containers.last {
            inner.containers[containers.count - 1] = .quotes(count + 1)
        } else {
            inner.containers.append(.quotes(1))
        }
        return inner
    }

    func entering(item: SyntaxNode, isTight: Bool) -> (containers: BlockContainers, marker: Marker)? {
        guard let start = item.range?.lowerBound else { return nil }
        let line = min(max(start.line, 1), lines.lineCount) - 1
        let (marker, width) = readMarker(onLine: line)
        var inner = self
        inner.containers.append(.item(firstLine: line, width: width, isTight: isTight))
        return (inner, marker)
    }

    func content(ofLine line: Int) -> LineContent {
        var (cursor, content, matchesAll) = match(line)
        if !opensItem(line) {
            content.ownIndentation = cursor.offset..<cursor.blanksAhead.end
        }
        content.columnsLeftOfTab = cursor.columnsLeftOfTab
        if matchesAll {
            cursor.skipBlanks()
        }
        let addedSpaces = cursor.columnsLeftOfTab
        content.textStart = cursor.offset + (addedSpaces > 0 ? 1 : 0)
        content.addedSpaces = addedSpaces
        return content
    }

    /// Whether the parser takes `line` for the underline of a heading in these containers, which it
    /// does not when the line goes on lazily or is indented like code.
    func underlinesHeading(_ line: Int) -> Bool {
        let (cursor, _, matchesAll) = match(line)
        let (indentation, start) = cursor.blanksAhead
        guard matchesAll, indentation <= 3, let mark = cursor.byte(at: start),
              mark == UInt8(ascii: "=") || mark == UInt8(ascii: "-")
        else { return false }
        let end = lines.utf8Range(ofLine: line).upperBound
        let marksEnd = start + lines.bytes.runLength(of: mark, from: start, to: end)
        let blanksEnd = lines.bytes.runEnd(from: marksEnd, to: end, while: \.isBlank)
        return blanksEnd == end || lines.bytes[blanksEnd].isLineEnd
    }

    /// Whether one of the items begins on `line`.
    func opensItem(_ line: Int) -> Bool {
        containers.contains { if case .item(line, _, _) = $0 { true } else { false } }
    }

    private func match(_ line: Int) -> (cursor: LineCursor, content: LineContent, matchesAll: Bool) {
        var cursor = LineCursor(bytes: lines.bytes, bounds: lines.utf8Range(ofLine: line))
        var content = LineContent()
        for container in containers {
            switch container {
            case .quotes(let count):
                for _ in 0..<count {
                    let (indentation, next) = cursor.blanksAhead
                    guard indentation <= 3, cursor.byte(at: next) == UInt8(ascii: ">") else {
                        return (cursor, content, false)
                    }
                    content.indentation.appendJoining(cursor.offset..<next)
                    let hasSpace = cursor.byte(at: next + 1) == UInt8(ascii: " ")
                    content.quoteMarkers.append(next..<(next + (hasSpace ? 2 : 1)))
                    cursor.advance(columns: indentation + 1)
                    if cursor.blanksAhead.columns > 0 {
                        cursor.advance(columns: 1)
                    }
                }
            case .item(let firstLine, let width, _):
                let (indentation, next) = cursor.blanksAhead
                guard line == firstLine || indentation >= width else {
                    return (cursor, content, false)
                }
                let start = cursor.offset
                cursor.advance(columns: width)
                content.indentation.appendJoining(start..<min(next, cursor.offset))
            }
        }
        return (cursor, content, true)
    }

    /// Also gives how many columns the marker takes up with the blanks around it.
    private func readMarker(onLine line: Int) -> (marker: Marker, width: Int) {
        var cursor = match(line).cursor
        let (indentation, marker) = cursor.blanksAhead
        var markerEnd = marker
        while cursor.byte(at: markerEnd)?.mayBeInListMarker == true {
            markerEnd += 1
            if !lines.bytes[markerEnd - 1].isDigit { break }
        }
        let markerWidth = markerEnd - marker
        cursor.advance(columns: indentation + markerWidth)
        let (padding, content) = cursor.blanksAhead
        let isEmpty = cursor.byte(at: content)?.isLineEnd ?? true
        // With nothing after the marker, or indented code, only one column of blanks belongs to it.
        let ownPadding = isEmpty || padding >= 5 ? 1 : padding
        cursor.advance(columns: ownPadding)
        if isEmpty {
            cursor.skipBlanks()
        }
        var result = Marker(line: line, range: marker..<max(markerEnd, cursor.offset))
        if ownPadding == padding, let checkbox = lines.bytes.checkbox(at: content, before: lines.utf8Range(ofLine: line).upperBound) {
            cursor.advance(columns: checkbox.count)
            cursor.skipBlanks()
            result.checkbox = checkbox
            result.range = marker..<cursor.offset
        }
        return (result, indentation + markerWidth + ownPadding)
    }
}

/// A place in a line, counted in columns as well as bytes, which can be partway through a tab.
private struct LineCursor {
    private static let tabStop = 4

    private let bytes: [UInt8]
    private let end: Int
    private(set) var offset: Int
    private var column = 0
    private var isInsideTab = false

    init(bytes: [UInt8], bounds: Range<Int>) {
        self.bytes = bytes
        offset = bounds.lowerBound
        end = bounds.upperBound
    }

    func byte(at index: Int) -> UInt8? {
        index < end ? bytes[index] : nil
    }

    /// The width of the blanks from here on, and where they end.
    var blanksAhead: (columns: Int, end: Int) {
        var index = offset
        var reached = column
        while let byte = byte(at: index), byte.isBlank {
            reached += byte == UInt8(ascii: "\t") ? Self.tabStop - reached % Self.tabStop : 1
            index += 1
        }
        return (reached - column, index)
    }

    /// What is left of a tab the cursor is partway through.
    var columnsLeftOfTab: Int {
        isInsideTab ? Self.tabStop - column % Self.tabStop : 0
    }

    mutating func skipBlanks() {
        advance(columns: blanksAhead.columns)
    }

    mutating func advance(columns count: Int) {
        var remaining = count
        while remaining > 0, let byte = byte(at: offset), !byte.isLineEnd {
            let width = byte == UInt8(ascii: "\t") ? Self.tabStop - column % Self.tabStop : 1
            let step = min(width, remaining)
            isInsideTab = step < width
            offset += isInsideTab ? 0 : 1
            column += step
            remaining -= step
        }
    }
}
