extension UInt8 {
    var isBlank: Bool { self == UInt8(ascii: " ") || self == UInt8(ascii: "\t") }
    var isLineEnd: Bool { self == 0x0A || self == 0x0D }

    /// Whether a line ends after this byte, which `next` follows. A carriage return ahead of a line
    /// feed leaves that to the line feed.
    func endsLine(before next: UInt8?) -> Bool {
        self == 0x0A || (self == 0x0D && next != 0x0A)
    }

    /// Whether this ticks a task when it stands in its checkbox.
    var isCheck: Bool { self == UInt8(ascii: "x") || self == UInt8(ascii: "X") }

    var isASCIIPunctuation: Bool {
        switch self {
        case UInt8(ascii: "!")...UInt8(ascii: "/"), UInt8(ascii: ":")...UInt8(ascii: "@"),
             UInt8(ascii: "[")...UInt8(ascii: "`"), UInt8(ascii: "{")...UInt8(ascii: "~"): true
        default: false
        }
    }

    var isDigit: Bool { UInt8(ascii: "0")...UInt8(ascii: "9") ~= self }

    var mayBeInListMarker: Bool {
        switch self {
        case UInt8(ascii: "."), UInt8(ascii: ")"), UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "+"): true
        default: isDigit
        }
    }
}

extension [UInt8] {
    /// Where the bytes that `belongs` accepts, from `start` on, stop, looking no further than `end`.
    func runEnd(from start: Int, to end: Int, while belongs: (UInt8) -> Bool) -> Int {
        var index = start
        while index < end, belongs(self[index]) {
            index += 1
        }
        return index
    }

    /// How many times `byte` repeats from `start` on, looking no further than `end`.
    func runLength(of byte: UInt8, from start: Int, to end: Int) -> Int {
        runEnd(from: start, to: end) { $0 == byte } - start
    }

    func indexAfterQuoteMarkers(in bounds: Range<Int>) -> Int {
        runEnd(from: bounds.lowerBound, to: bounds.upperBound) { $0.isBlank || $0 == UInt8(ascii: ">") }
    }

    /// The `[ ]` or `[x]` of a task, if there is one at `start`.
    ///
    /// The parser misses checkboxes behind a quote marker or another list marker, and takes one for
    /// checked when `[x]` comes up later, so they are read from the source.
    func checkbox(at start: Int, before end: Int) -> Range<Int>? {
        guard start + 3 <= end,
              self[start] == UInt8(ascii: "["),
              self[start + 1] == UInt8(ascii: " ") || self[start + 1].isCheck,
              self[start + 2] == UInt8(ascii: "]"),
              start + 3 == end || self[start + 3].isBlank || self[start + 3].isLineEnd
        else { return nil }
        return start..<(start + 3)
    }
}
