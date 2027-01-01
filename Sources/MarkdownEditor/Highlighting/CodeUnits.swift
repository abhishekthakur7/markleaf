extension UInt16 {
    static let backslash = UInt16(ascii: "\\")

    init(ascii: Unicode.Scalar) {
        self = UInt16(UInt8(ascii: ascii))
    }

    var isBlank: Bool { self == 0x20 || self == 0x09 }
    var isLetter: Bool { (0x41...0x5A).contains(self) || (0x61...0x7A).contains(self) }
    var isUppercase: Bool { (0x41...0x5A).contains(self) }
    var isDigit: Bool { (0x30...0x39).contains(self) }
    var isWordPart: Bool { isLetter || isDigit || self == .init(ascii: "_") || self == .init(ascii: "$") || self >= 0x80 }
}
