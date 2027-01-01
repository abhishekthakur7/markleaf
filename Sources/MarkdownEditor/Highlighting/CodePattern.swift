struct CodePattern: Sendable, ExpressibleByStringLiteral {
    let units: [UInt16]

    init(units: [UInt16]) {
        self.units = units
    }

    init(_ text: String) {
        units = Array(text.utf16)
    }

    init(stringLiteral text: String) {
        self.init(text)
    }

    func matches(at index: Int, in line: ArraySlice<UInt16>) -> Bool {
        guard index >= line.startIndex, index + units.count <= line.endIndex else { return false }
        for offset in units.indices where line[index + offset] != units[offset] {
            return false
        }
        return true
    }
}
