/// What embeds are drawn to match.
struct EmbedLook: Equatable {
    let theme: Theme
    let isDark: Bool

    static func == (one: EmbedLook, other: EmbedLook) -> Bool {
        one.theme === other.theme && one.isDark == other.isDark
    }
}
