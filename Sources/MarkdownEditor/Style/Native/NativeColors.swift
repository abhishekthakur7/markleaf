/// What most text is drawn in has no tint at all: AppKit keeps a line without any colour in a quarter of
/// the memory.
enum NativeColors {
    static let page = Shade(0xFFFFFF, 0x1E1E20)
    static let text = Shade(0x1D1D1D, 0xE6E6E6)
    static let secondaryText = Shade(0x636363, 0xB3B3B3)
    static let syntax = Shade(0x6C6C6C, 0x939393)
    static let line = Shade(0x000000, 0xFFFFFF, alpha: (0.12, 0.14))
    static let link = Shade(0x005BC0, 0x74BBFF)
    static let linkUnderline = Shade(0x005BC0, 0x74BBFF, alpha: (0.4, 0.4))
    /// Comes to #F5F5F5 and #29292C on the page, and lets a selection behind it show.
    static let codeBox = Shade(0x000000, 0xFFFFFF, alpha: (0.038, 0.05))
    static let chip = Shade(0x000000, 0xFFFFFF, alpha: (0.055, 0.1))
    static let code = CodeColors(
        comment: Shade(0x5D6C79, 0x95A1AD), keyword: Shade(0x9B2393, 0xFF7AB2), type: Shade(0x4B21B0, 0xD0A8FF),
        function: Shade(0x286A72, 0x78C2B3), literal: Shade(0x1C00CF, 0xD9C97C)
    )
    static let quoteBar = Shade(0xB6B6B6, 0x5F5F5F)
    static let node = Shade(0xF5F5F7, 0x2C2C30)
    static let nodeLine = Shade(0xB4B4BB, 0x5D5D65)
    static let wire = Shade(0x7A7A81, 0x94949C)
    static let tint = Shade(0xE3F1FF, 0x17324D)
    static let tintLine = Shade(0x6FB5F7, 0x3D7FBD)
    static let series = [
        Shade(0xA9D3FB, 0x2A5F8F), Shade(0xC9B8F0, 0x5B4A8C), Shade(0xA8DCD0, 0x2F6B60),
        Shade(0xF3C6DF, 0x86476B), Shade(0xEADFA6, 0x75692F), Shade(0xCDD3DA, 0x56606B),
    ]
}
