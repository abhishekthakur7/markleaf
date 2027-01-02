extension CodeLanguage {
    private static let byName: [String: CodeLanguage] = {
        let languages = [
            swift, python, javaScript, typeScript, json, shell, zsh, c, cPlusPlus, rust, go, html, css, yaml,
            sql, postgreSQL, sqlite, mySQL, xml,
        ]
        return Dictionary(uniqueKeysWithValues: languages.flatMap { language in language.names.map { ($0, language) } })
    }()

    /// `tag` is the first word after the fence, in lowercase. Some tools add to the name, as in `rust,ignore`, or
    /// put it in braces, as in `{.python}`.
    static func named(_ tag: String) -> CodeLanguage? {
        byName[tag] ?? byName[String(tag.drop { "{.".contains($0) }.prefix { !",:{}".contains($0) })]
    }

    private static let swift = CodeLanguage(
        ["swift"],
        keywords: """
            actor any as associatedtype async await borrowing break case catch class consuming continue convenience default
            defer deinit didSet do dynamic else enum extension fallthrough false fileprivate final for func get guard if
            import in indirect infix init inout internal is isolated lazy let macro mutating nil nonisolated nonmutating
            open operator optional override package postfix precedencegroup prefix private protocol public repeat required
            rethrows return self Self sending set some static struct subscript super switch throw throws true try
            typealias unowned var weak where while willSet
            """,
        capital: .type,
        colon: .label(except: ["default", "false", "nil", "self", "true"]),
        sigils: ["@": .keyword, "#": .keyword],
        regions: [
            .lineComment("//"),
            .blockComment(nests: true),
            .string("#", "\"\"\"#", escape: nil, when: .hashes, spansLines: true),
            .string("#", "\"#", escape: nil, when: .hashes),
            .string("\"\"\"", inner: [.interpolation("\\(", ")", nested: "(")], spansLines: true),
            .string("\"", inner: [.interpolation("\\(", ")", nested: "(")]),
        ]
    )

    /// `letter` by itself and with `r` on either side of it, each in either case.
    private static func pythonPrefixes(with letter: String) -> [String] {
        [letter, letter.uppercased()].flatMap { letter in
            [letter] + ["r", "R"].flatMap { r in [r + letter, letter + r] }
        }
    }

    private static let pythonFormatPrefixes = ["f", "t"].flatMap(pythonPrefixes)
    private static let pythonPlainPrefixes = ["r", "R", "u", "U"] + pythonPrefixes(with: "b")

    private static let python = CodeLanguage(
        ["python", "py", "python3", "pyi"],
        keywords: """
            and as assert async await break case class continue def del elif else except False finally for from global if
            import in is lambda match None nonlocal not or pass raise return self True try while with yield
            """,
        types: "bool bytearray bytes complex dict float frozenset int list object set str tuple type",
        functions: "print",
        capital: .type,
        sigils: ["@": .keyword],
        stringPrefixes: Set(pythonPlainPrefixes),
        regions: [.lineComment("#")]
            + pythonFormatPrefixes.flatMap(pythonFormatStrings)
            + [.string("\"\"\"", spansLines: true), .string("'''", spansLines: true), .string("\""), .string("'")]
    )

    /// The strings with fields in them that start with `prefix`.
    private static func pythonFormatStrings(_ prefix: String) -> [CodeRegion] {
        var inner = [CodeRegion("{", "}", nested: "{", nil, .field, when: .single, spansLines: true)]
        if !prefix.lowercased().contains("r") {
            // The name of a character, whose braces are not a field.
            inner.append(.string("\\N{", "}"))
        }
        return ["\"\"\"", "'''", "\"", "'"].map { quote in
            .string(
                CodePattern(prefix + quote), CodePattern(quote),
                inner: inner, spansLines: quote.count > 1
            )
        }
    }

    private static let javaScript = script(["javascript", "js", "jsx", "mjs", "cjs", "node"])
    private static let typeScript = script(
        ["typescript", "ts", "tsx", "mts", "cts"],
        keywords: """
            abstract as asserts declare enum implements infer interface is keyof module namespace override private
            protected public readonly satisfies type
            """,
        types: "any bigint boolean never number object string symbol unknown"
    )

    private static func script(_ names: [String], keywords: String = "", types: String = "") -> CodeLanguage {
        CodeLanguage(
            names,
            keywords: """
                async await break case catch class const continue debugger default delete do else export extends false
                finally for from function get if import in instanceof let new null of return set static super switch this
                throw true try typeof undefined var void while with yield
                \(keywords)
                """,
            types: types,
            capital: .type,
            colon: .label(except: ["default", "false", "null", "true", "undefined"]),
            sigils: ["@": .keyword],
            wordStarts: "$",
            regions: [
                .lineComment("//"),
                .blockComment(),
                .string("\""),
                .string("'"),
                .string("`", inner: [.interpolation("${", "}", nested: "{")], spansLines: true),
                CodeRegion(
                    "/", "/", .literal,
                    // A `/` in a character class does not close.
                    .text(escape: .backslash, inner: [.string("[", "]")]), when: .regularExpression
                ),
            ]
        )
    }

    private static let json = CodeLanguage(
        ["json", "jsonc", "json5"],
        keywords: "false null true",
        colon: .key,
        calls: [],
        // Only JSON5 has `'`. The others have no other use for it, and a stray one must not let a `/*` or `//` in it
        // grey what follows.
        regions: [.string("\""), .string("'"), .lineComment("//"), .blockComment()]
    )

    private static let substitutions: [CodeRegion] = [
        .backticks, .arithmetic("$("), .interpolation("$(", ")", nested: "("),
    ]
    /// `${…}` in a string, which has the string's colour, and whose quotes do not end the string. A `'` is
    /// one of them only in a pattern, as after `#` or `/`.
    private static let expansionsInString = [
        patternExpansionInString,
        // A pattern within another expansion has its quotes too.
        expansionInString(quotes: [patternExpansionInString]),
    ]
    private static let patternExpansionInString = expansionInString(when: .patternExpansion, quotes: [
        .string("$'", "'", spansLines: true), .string("'", escape: nil, spansLines: true),
    ])

    private static func expansionInString(
        when condition: CodeRegion.Condition = .none, quotes: [CodeRegion] = []
    ) -> CodeRegion {
        let doubleQuoted = CodeRegion.string("\"", inner: substitutions, spansLines: true)
        return CodeRegion(
            "${", "}", nested: "${", .literal,
            .text(escape: .backslash, inner: substitutions + [doubleQuoted] + quotes),
            when: condition, spansLines: true
        )
    }

    private static let shell = shellDialect(["bash", "sh", "shell", "ksh"], expansions: expansionsInString)
    /// zsh takes a lone `'` in a pattern within a string for itself, which bash does not.
    private static let zsh = shellDialect(["zsh"], expansions: [expansionInString()])

    private static func shellDialect(_ names: [String], expansions: [CodeRegion]) -> CodeLanguage {
        CodeLanguage(
            names,
            keywords: """
                break case continue declare do done elif else esac eval exec exit export fi for function if in local readonly
                return select set shift source then trap unset until while
                """,
            functions: """
                alias awk brew cat cd chmod chown cp curl cut docker echo find git grep head kill ln ls make mkdir mv node npm
                npx pip printf pwd python python3 read rm sed sort ssh sudo tail tar tee test touch tr uniq wait wc wget which
                xargs
                """,
            sigils: ["$": .type],
            wordStarts: "-./",
            regions: [
                .lineComment("#", when: .shellComment),
                .string("\"", inner: substitutions + expansions, spansLines: true),
                .string("'", escape: nil, spansLines: true),
                .string("$'", "'", spansLines: true),
                .backticks,
                .arithmetic("$("),
                .arithmetic("("),
                // Its patterns end in a `)`, which closes nothing around it.
                CodeRegion("case", "esac", .keyword, .code(nil), when: .caseStatement, spansLines: true),
                .interpolation("$(", ")", nested: "("),
                .interpolation("<(", ")", nested: "("),
                .interpolation(">(", ")", nested: "("),
                // A `}` in quotes does not close, and all of the expansion has one colour.
                CodeRegion("${", "}", nested: "{", .type, .text(escape: .backslash, inner: [
                    CodeRegion("\"", "\"", .type, .text(escape: .backslash)),
                    CodeRegion("'", "'", .type),
                    CodeRegion("$'", "'", .type, .text(escape: .backslash)),
                ])),
                .token("<<<"),
                CodeRegion("<<", nil, .literal, when: .hereDocument, spansLines: true),
                // A quote after a backslash opens nothing, unless that one is itself after one.
                .token("\\\""),
                .token("\\'"),
                .token("\\\\"),
                .token("\\`"),
                // Nor does the second `$` of `$$` begin a `$'`.
                .token("$$"),
            ]
        )
    }

    private static let c = cFamily(["c", "h", "objective-c", "objc"])
    private static let cPlusPlus = cFamily(
        ["cpp", "c++", "cc", "cxx", "hpp", "hxx"],
        keywords: """
            alignas alignof catch class co_await co_return co_yield concept consteval constexpr constinit const_cast
            decltype delete dynamic_cast explicit export final friend mutable namespace new noexcept nullptr operator
            override private protected public reinterpret_cast requires static_assert static_cast template this
            thread_local throw try typeid typename using virtual
            """,
        types: "string string_view vector map set unordered_map unordered_set pair tuple optional unique_ptr shared_ptr"
    )

    private static func cFamily(_ names: [String], keywords: String = "", types: String = "") -> CodeLanguage {
        CodeLanguage(
            names,
            keywords: """
                auto break case const continue default do else enum extern false for goto if inline register restrict
                return sizeof static struct switch true typedef union volatile while NULL
                \(keywords)
                """,
            types: """
                bool char double float int long short signed unsigned void wchar_t size_t ssize_t ptrdiff_t intptr_t
                uintptr_t int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t
                \(types)
                """,
            capital: .typeUnlessCalled,
            sigils: ["#": .keyword],
            stringPrefixes: ["L", "U", "R", "LR", "UR"],
            // Raw strings are C++'s, and in C an extension of GCC.
            regions: ["R", "LR", "uR", "UR", "u8R"].map { prefix in
                .string(CodePattern(prefix + "\""), "\"", escape: nil, when: .delimiter, spansLines: true)
            } + [
                // A backslash at the end of the line takes the comment on to the next.
                CodeRegion("//", nil, .comment, .text(escape: .backslash)),
                .blockComment(), .string("\""), .string("'"),
            ]
        )
    }

    private static let rust = CodeLanguage(
        ["rust", "rs"],
        keywords: """
            as async await break const continue crate dyn else enum extern false fn for if impl in let loop match mod move
            mut pub ref return self Self static struct super trait true type unsafe use where while
            """,
        types: "bool char f32 f64 i8 i16 i32 i64 i128 isize str u8 u16 u32 u64 u128 usize",
        capital: .type,
        calls: ["(", "!(", "![", "!{"],
        regions: ["r", "br", "cr"].map { prefix in
            .string(CodePattern(prefix), "\"", escape: nil, when: .hashes, spansLines: true)
        } + [
            .lineComment("//"),
            .blockComment(nests: true),
            .string("\"", spansLines: true),
            CodeRegion("'", "'", .literal, .text(escape: .backslash), when: .character),
        ]
    )

    private static let go = CodeLanguage(
        ["go", "golang"],
        keywords: """
            break case chan const continue default defer else fallthrough false for func go goto if import interface iota
            map nil package range return select struct switch true type var
            """,
        types: """
            any bool byte comparable complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune string
            uint uint8 uint16 uint32 uint64 uintptr
            """,
        capital: .typeUnlessCalled,
        regions: [
            .lineComment("//"), .blockComment(), .string("\""), .string("'"), .string("`", escape: nil, spansLines: true),
        ]
    )

    private static let html = markup(
        ["html", "htm", "xhtml", "svg"],
        regions: [element("script", holding: javaScript), element("style", holding: css)]
    )
    /// XML gives `script` and `style` no meaning of their own, and in some of it a `style` holds elements.
    private static let xml = markup(["xml"])

    private static func markup(_ names: [String], regions: [CodeRegion] = []) -> CodeLanguage {
        CodeLanguage(
            names,
            calls: [],
            wordParts: "-:",
            hasNumbers: false,
            regions: regions + [
                CodeRegion("<!--", "-->", .comment, spansLines: true),
                element("<", ">"), element("</", ">"), element("<!", ">"), element("<?", "?>"),
            ]
        )
    }

    /// An element whose content is in another language, which only its end tag ends.
    private static func element(_ name: String, holding language: CodeLanguage) -> CodeRegion {
        CodeRegion(
            CodePattern("<" + name, ignoresCase: true), ">", .keyword, .code(tag), when: .wholeName, spansLines: true,
            then: CodeRegion(
                "", CodePattern("</" + name, ignoresCase: true), nil, .code(language), spansLines: true,
                binding: .endTag
            )
        )
    }

    private static func element(_ open: CodePattern, _ close: CodePattern) -> CodeRegion {
        CodeRegion(open, close, .keyword, .code(tag), when: .name, spansLines: true)
    }

    /// What is between the angle brackets of a tag in HTML.
    private static let tag = CodeLanguage(
        [],
        calls: [],
        wordStarts: "@:",
        wordParts: "-.",
        hasNumbers: false,
        otherWords: .type,
        regions: [.string("\"", escape: nil, spansLines: true), .string("'", escape: nil, spansLines: true)]
    )

    private static let css = CodeLanguage(
        ["css"],
        keywords: "from to",
        colon: .key,
        sigils: ["@": .keyword, "#": .literal, ".": .type, "!": .keyword],
        wordStarts: "-",
        sigilParts: "-",
        regions: [.blockComment(), .string("\""), .string("'")]
    )

    private static let yaml = CodeLanguage(
        ["yaml", "yml"],
        keywords: "false no null off on true yes False No Null Off On True Yes",
        colon: .key,
        calls: [],
        sigils: ["&": .type, "*": .type, "!": .keyword],
        wordParts: "-./",
        sigilParts: "-",
        regions: [
            .lineComment("#", when: .afterBlank),
            // Only a quote that begins a value is sure to open a string, which may then go on over lines.
            .string("\"", when: .startsValue, spansLines: true, needsIndent: true),
            .string("'", escape: nil, inner: [.doubledQuote], when: .startsValue, spansLines: true, needsIndent: true),
            .string("\"", when: .apartFromWords),
            .string("'", escape: nil, inner: [.doubledQuote], when: .apartFromWords),
        ]
    )

    /// `sql` says no dialect, so it reads what each of them does, as far as that leaves the others right.
    private static let sql = sqlDialect(
        ["sql"],
        regions: [.string("$", escape: nil, when: .dollarTagOrName, spansLines: true), bracketedName]
            + delimiterScripts + alternativeQuotes
    )
    /// Oracle's `q'[it's]'`.
    private static let alternativeQuotes = ["q'", "Q'", "nq'", "nQ'", "Nq'", "NQ'"].map { open in
        CodeRegion.string(
            CodePattern(open), "'", escape: nil, when: .quoteDelimiter, spansLines: true
        )
    }
    private static let postgreSQL = sqlDialect(
        ["postgres", "postgresql", "psql", "plpgsql"], nestsComments: true, regions: [dollarString]
    )
    /// The shell of SQLite has commands of its own, which start with a `.`.
    private static let sqlite = sqlDialect(
        ["sqlite"], regions: [bracketedName, CodeRegion(".", nil, nil, when: .startsLine)]
    )
    private static let mySQL = sqlDialect(["mysql"], escape: .backslash, regions: [.lineComment("#")])

    private static let dollarString = CodeRegion.string("$", escape: nil, when: .dollarTag, spansLines: true)
    private static let bracketedName = CodeRegion(
        "[", "]", nil, .text(inner: [.token("]]")]), when: .bracketedName
    )
    /// In a MySQL script, `$$` ends statements and quotes nothing.
    private static let delimiterScripts = [("DELIMITER $$", "DELIMITER ;"), ("delimiter $$", "delimiter ;")].map {
        CodeRegion(CodePattern($0), CodePattern($1), nil, .code(mySQL), spansLines: true)
    }

    /// `escape` is that of a plain string, and where there is one, either kind of quotes goes on over lines. A
    /// quote doubled within a plain string closes it and opens the next, which comes to the same, but not where
    /// the first has escapes of its own, as after `E`.
    private static func sqlDialect(
        _ names: [String], escape: UInt16? = nil, nestsComments: Bool = false, regions: [CodeRegion]
    ) -> CodeLanguage {
        CodeLanguage(
            names,
            keywords: """
                add all alter and any as asc begin between by cascade case check column commit constraint create cross database
                declare default delete desc distinct drop else end except exists explain false fetch for foreign from full
                function grant group having if in index inner insert intersect into is join key language left like limit natural
                not null offset on or order outer over partition primary procedure references replace returning returns revoke
                right rollback row rows schema select set some table temporary then to transaction trigger true truncate union
                unique update using values view when where window with
                """,
            types: """
                bigint binary bit blob bool boolean bytea char date datetime decimal double float int integer interval json
                jsonb money numeric precision real serial bigserial smallint text time timestamp timestamptz tinyint uuid
                varbinary varchar
                """,
            ignoresCase: true,
            regions: regions + [
                .lineComment("--"),
                // A command of the client, such as psql's `\echo`, whose quotes are its own.
                CodeRegion("\\", nil, nil),
                .blockComment(nests: nestsComments),
                .string("'", escape: escape, spansLines: true),
                .string("\"", escape: escape, spansLines: escape != nil),
                .string("`", escape: nil),
            ] + ["E'", "e'"].map { open in
                .string(open, "'", inner: [.doubledQuote], spansLines: true, isResumable: true)
            }
        )
    }
}

extension CodeRegion {
    fileprivate static func lineComment(_ open: CodePattern, when condition: Condition = .none) -> CodeRegion {
        CodeRegion(open, nil, .comment, when: condition)
    }

    fileprivate static func blockComment(nests: Bool = false) -> CodeRegion {
        CodeRegion("/*", "*/", nested: nests ? "/*" : nil, .comment, spansLines: true)
    }

    /// The quote of a string that writes it by doubling it.
    fileprivate static let doubledQuote = CodeRegion.token("''", .literal)

    /// Closes as it opens unless `close` is given.
    fileprivate static func string(
        _ open: CodePattern, _ close: CodePattern? = nil, escape: UInt16? = .backslash, inner: [CodeRegion] = [],
        when condition: Condition = .none, spansLines: Bool = false, isResumable: Bool = false, needsIndent: Bool = false
    ) -> CodeRegion {
        CodeRegion(
            open, close ?? open, .literal, .text(escape: escape, inner: inner), when: condition, spansLines: spansLines,
            isResumable: isResumable, needsIndent: needsIndent
        )
    }

    /// A command substitution, which the first backtick ends even within quotes or a comment.
    fileprivate static let backticks = CodeRegion("`", "`", nil, .code(nil), spansLines: true, binding: .unlessEscaped)

    /// `((` or `$((`, given without the second `(`, which counts as one within.
    fileprivate static func arithmetic(_ open: CodePattern) -> CodeRegion {
        CodeRegion(open, ")", nested: "(", nil, .arithmetic, when: .doubled, spansLines: true)
    }

    /// Code of the language around it within a string.
    fileprivate static func interpolation(
        _ open: CodePattern, _ close: CodePattern, nested: CodePattern
    ) -> CodeRegion {
        CodeRegion(open, close, nested: nested, nil, .code(nil), spansLines: true)
    }
}
