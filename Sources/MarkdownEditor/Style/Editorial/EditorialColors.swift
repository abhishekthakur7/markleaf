enum EditorialColors {
    static let page = Shade(0xFCF9F3, 0x161412)
    static let ink = Shade(0x2B2621, 0xD9D1C3)
    static let muted = Shade(0x6E655A, 0x9D9485)
    static let hairline = Shade(0xE2DACB, 0x302C27)
    static let rule = Shade(0xA89D8C, 0x6A6256)
    static let accent = Shade(0x963A24, 0xE29A72)
    static let tint = Shade(0xF4EEE2, 0x1F1C19)
    /// Comes to `tint` on the page, and lets a selection behind it show.
    static let codeBox = Shade(0xAC8B49, 0xCAB49E, alpha: (0.1, 0.05))
    static let code = CodeColors(
        comment: Shade(0x746A5D, 0x9D9485), keyword: Shade(0x8C3522, 0xE29A72), type: Shade(0x2C5F6B, 0x8FBFC4),
        function: Shade(0x7A5310, 0xD6B976), literal: Shade(0x6B4A86, 0xBFA3D6)
    )
    static let selection = Shade(0xECD9C4, 0x4A3528)
    static let series = [
        Shade(0xE0B5A4, 0x7C4A35), Shade(0xB4CDD0, 0x3E5F63), Shade(0xE3CC9C, 0x6E5B33),
        Shade(0xCDBCDB, 0x5C4B69), Shade(0xC5CDB0, 0x505A3C), Shade(0xD8CFC0, 0x4F4940),
    ]
}
