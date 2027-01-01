/// All the lexer knows about a language. Adding one takes another value of this type in
/// `CodeLanguages.swift`, listed in `byName` there.
final class CodeLanguage: Sendable {
    /// What a colon right after a word says about it.
    enum Colon: Sendable {
        case nothing
        /// The word is a label even if it is a keyword elsewhere, except for these.
        case label(except: Set<String> = [])
        /// The word or the string is a key. After a word it takes a blank too, as in `key: value`.
        case key
    }

    /// What a capital at the start of a word says about it.
    enum Capital: Sendable {
        case nothing
        case type
        /// Of functions too, so that one that is called is a function.
        case typeUnlessCalled
    }

    let names: [String]
    let keywords: Set<String>
    let types: Set<String>
    let functions: Set<String>
    /// Whether keywords, types and functions are given in lowercase and mean the same in any case.
    let ignoresCase: Bool
    let capital: Capital
    let colon: Colon
    /// What follows the name of a function where it is called.
    let calls: [CodePattern]
    /// Characters that make the word after them one of a kind, and are part of it.
    let sigils: [UInt16: CodeToken.Kind]
    /// The kind of a word that is nothing else.
    let otherWords: CodeToken.Kind?
    /// Words that right before a quote belong to the string, so a capital says nothing about them.
    let stringPrefixes: Set<String>

    private let regions: [CodeRegion]
    private let traits: [Traits]

    struct Traits: OptionSet {
        let rawValue: UInt8
        static let startsWord = Traits(rawValue: 1)
        static let continuesWord = Traits(rawValue: 2)
        static let digit = Traits(rawValue: 4)
        static let sigil = Traits(rawValue: 8)
        static let opensRegion = Traits(rawValue: 16)
        static let followsSigil = Traits(rawValue: 32)
    }

    /// `wordStarts` can begin a word, `wordParts` only go on with one, and `sigilParts` do so after a
    /// sigil; each is besides letters, digits and `_`.
    init(
        _ names: [String],
        keywords: String = "",
        types: String = "",
        functions: String = "",
        ignoresCase: Bool = false,
        capital: Capital = .nothing,
        colon: Colon = .nothing,
        calls: [CodePattern] = ["("],
        sigils: KeyValuePairs<Character, CodeToken.Kind> = [:],
        wordStarts: String = "",
        wordParts: String = "",
        sigilParts: String = "",
        hasNumbers: Bool = true,
        otherWords: CodeToken.Kind? = nil,
        stringPrefixes: Set<String> = [],
        regions: [CodeRegion]
    ) {
        func words(_ list: String) -> Set<String> {
            Set(list.split(whereSeparator: \.isWhitespace).map(String.init))
        }
        self.names = names
        self.keywords = words(keywords)
        self.types = words(types)
        self.functions = words(functions)
        self.ignoresCase = ignoresCase
        self.capital = capital
        self.colon = colon
        self.calls = calls
        self.sigils = Dictionary(uniqueKeysWithValues: sigils.map { ($0.key.utf16.first!, $0.value) })
        self.otherWords = otherWords
        self.stringPrefixes = stringPrefixes
        // Of openings as long as each other, the one listed first is tried first.
        self.regions = regions.enumerated()
            .sorted { ($0.element.open.units.count, $1.offset) > ($1.element.open.units.count, $0.offset) }
            .map(\.element)

        var traits = [Traits](repeating: [], count: 128)
        func add(_ trait: Traits, to characters: some Sequence<UInt16>) {
            for character in characters {
                traits[Int(character)].insert(trait)
            }
        }
        add([.startsWord, .continuesWord, .followsSigil], to: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_".utf16)
        add([.startsWord, .continuesWord], to: wordStarts.utf16)
        add(.continuesWord, to: wordParts.utf16)
        add([hasNumbers ? .digit : .startsWord, .continuesWord, .followsSigil], to: "0123456789".utf16)
        add(.followsSigil, to: sigilParts.utf16)
        add(.sigil, to: self.sigils.keys)
        add(.opensRegion, to: regions.map { $0.open.units[0] })
        self.traits = traits
    }

    func traits(of unit: UInt16) -> Traits {
        unit < 128 ? traits[Int(unit)] : [.startsWord, .continuesWord, .followsSigil]
    }

    func region(openingAt index: Int, in line: ArraySlice<UInt16>) -> CodeRegion? {
        regions.first { $0.opens(at: index, in: line) }
    }
}
