import Foundation

/// Reparses a window of the text around a change and splices the result into the old blocks.
///
/// Block structure is decided line by line, going forward, so a parse can start at any line where
/// the old parse began a top-level node, as long as that line itself is unchanged. It can stop where
/// it begins a top-level node on a line where the old parse began one too, after the change: from
/// there on both saw the same text from the same state. Until such a line turns up the window grows,
/// which is how a change with far-reaching effect, like opening a code fence, is handled.
///
/// Link reference definitions are the one thing with effect at a distance in both directions. Those
/// outside the window are parsed along with it, and a change that could touch one gives up.
struct PartialReparse {
    let document: ParsedDocument
    let change: TextChange
    let text: NSString

    private var blocks: [Block] { document.blocks }
    private var delta: Int { change.lengthDelta }

    /// `nil` when only a full parse will do, or when `allowance` ran out. What was parsed is taken
    /// off `allowance` either way.
    func run(allowance: inout Int) -> Reparse? {
        let oldLength = text.length - delta
        guard let definitions = document.linkDefinitions,
              change.range.location >= 0, change.newLength >= 0, change.range.upperBound <= oldLength
        else { return nil }

        let restart = restartIndex()
        let start = restart.map { blocks[$0].range.location } ?? 0
        let kept = restart ?? 0

        var resumable: [Int] = []
        var next = blocks.partitioningIndex { $0.range.location >= change.range.upperBound }
        var reach = 2
        while true {
            while resumable.count <= reach, next < blocks.count {
                if blocks[next].beginsTopLevelNode {
                    resumable.append(next)
                }
                next += 1
            }
            let reachesEnd = resumable.count <= reach
            let oldEnd = reachesEnd ? oldLength : blocks[resumable[reach]].range.location
            guard !definitions.contains(where: { $0.location < oldEnd && $0.upperBound > start }) else { return nil }
            let currentDefinitions = definitions.map { $0.location >= oldEnd ? $0.moved(by: delta) : $0 }
            let window = NSRange(location: start, length: oldEnd + delta - start)
            guard window.length <= allowance else { return nil }
            allowance -= window.length
            guard let parsed = parse(window, with: currentDefinitions) else { return nil }

            if reachesEnd {
                return splice(parsed[...], from: kept, to: blocks.count, end: text.length, definitions: currentDefinitions)
            }
            for position in 0..<reach {
                let old = blocks[resumable[position]..<resumable[position + 1]]
                if let match = index(of: old, in: parsed) {
                    return splice(
                        parsed[..<match],
                        from: kept,
                        to: old.startIndex,
                        end: blocks[old.startIndex].range.location + delta,
                        definitions: currentDefinitions
                    )
                }
            }
            reach *= 4
        }
    }

    /// The block to start parsing at: a top-level one, with another between it and the change so
    /// that its own first line is certain to be read as before. `nil` means the start of the text.
    private func restartIndex() -> Int? {
        var index = blocks.partitioningIndex { $0.range.location > change.range.location } - 1
        var found = 0
        while index >= 0 {
            if blocks[index].beginsTopLevelNode {
                found += 1
                if found == 2 { return index }
            }
            index -= 1
        }
        return nil
    }

    private func parse(_ window: NSRange, with definitions: [NSRange]) -> [Block]? {
        var source = ""
        for definition in definitions {
            source += text.substring(with: definition)
            source += source.utf16.last == 0x0A ? "\n" : "\n\n"
        }
        // The parser drops a byte order mark on its first line only, so the window's first line has to
        // be the first one here exactly when it is in the whole text.
        if window.length > 0, text.character(at: window.location) == 0xFEFF {
            if window.location == 0 {
                guard source.isEmpty else { return nil }
            } else if source.isEmpty {
                source = "\n"
            }
        }
        let prefixLength = source.utf16.count
        source += text.substring(with: window)
        let parsed = MarkdownParser.parse(source)
        guard let found = parsed.linkDefinitions,
              found.allSatisfy({ $0.upperBound <= prefixLength }),
              parsed.blocks.allSatisfy({ $0.range.location >= prefixLength })
        else { return nil }
        return parsed.blocks.map { $0.moved(by: window.location - prefixLength) }
    }

    /// Where in `parsed` the top-level node `old` shows up again, unchanged apart from its position.
    private func index(of old: ArraySlice<Block>, in parsed: [Block]) -> Int? {
        let location = blocks[old.startIndex].range.location + delta
        let start = parsed.partitioningIndex { $0.range.location >= location }
        let end = start + old.count
        guard end <= parsed.count, end == parsed.count || parsed[end].beginsTopLevelNode else { return nil }
        for offset in 0..<old.count where !parsed[start + offset].matches(old[old.startIndex + offset], movedBy: delta) {
            return nil
        }
        return start
    }

    private func splice(
        _ parsed: ArraySlice<Block>,
        from kept: Int,
        to resumed: Int,
        end: Int,
        definitions: [NSRange]
    ) -> Reparse {
        var result: [Block] = []
        result.reserveCapacity(kept + parsed.count + blocks.count - resumed)
        result += blocks[..<kept]
        result += parsed
        result += blocks[resumed...].lazy.map { $0.moved(by: delta) }
        return Reparse(
            change: change,
            document: ParsedDocument(blocks: result, linkDefinitions: definitions),
            changedRange: Reparse.changedRange(from: blocks[kept..<resumed], to: parsed, change: change, end: end)
        )
    }
}
