struct CodePattern: Sendable, ExpressibleByStringLiteral {
    let units: [UInt16]
    /// Whether the units, given in lowercase, stand for ASCII letters of either case.
    private let ignoresCase: Bool

    init(units: [UInt16]) {
        self.units = units
        ignoresCase = false
    }

    init(_ text: String, ignoresCase: Bool = false) {
        units = Array(text.utf16)
        self.ignoresCase = ignoresCase
    }

    init(stringLiteral text: String) {
        self.init(text)
    }

    func matches(at index: Int, in line: ArraySlice<UInt16>) -> Bool {
        guard index >= line.startIndex, index + units.count <= line.endIndex else { return false }
        for offset in units.indices {
            var unit = line[index + offset]
            if ignoresCase, unit.isUppercase { unit |= 0x20 }
            if unit != units[offset] { return false }
        }
        return true
    }
}
