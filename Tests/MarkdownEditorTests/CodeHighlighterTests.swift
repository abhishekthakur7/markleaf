import AppKit
import MarkdownCore
@testable import MarkdownEditor
import Testing

@MainActor
@Suite struct CodeHighlighterTests {
    /// What is coloured is marked as in `k⟨let⟩ x = n⟨1⟩`: comment, keyword, type, function and literal.
    private func marked(_ line: NSRange, in text: NSString, of document: ParsedDocument, by highlighter: CodeHighlighter) -> String {
        let source = text.substring(with: line) as NSString
        var result = ""
        var end = 0
        for token in highlighter.tokens(in: line, of: document.blocks(overlapping: line).first, text: text) {
            let mark = switch token.kind {
            case .comment: "c"
            case .keyword: "k"
            case .type: "t"
            case .function: "f"
            case .literal: "n"
            }
            result += source.substring(with: NSRange(end..<token.range.location))
            result += "\(mark)⟨\(source.substring(with: token.range))⟩"
            end = token.range.upperBound
        }
        return (result + source.substring(from: end)).trimmingCharacters(in: .newlines)
    }

    private func marked(_ text: String) -> [String] {
        let highlighter = CodeHighlighter()
        let document = MarkdownParser.parse(text)
        let source = text as NSString
        let lines = source.lines(in: NSRange(location: 0, length: source.length))
        return lines.map { marked($0, in: source, of: document, by: highlighter) }
    }

    /// `code` that starts with a quote mark is fenced in a block quote.
    private func marked(code: String, in language: String) -> String {
        let quote = code.hasPrefix("> ") ? "> " : ""
        return marked("\(quote)```\(language)\n\(code)\n\(quote)```").dropFirst().dropLast().joined(separator: "\n")
    }

    @Test(arguments: [
        ("swift", #"func f(for x: Int = 8) -> T { x.append(1.5e-3) } // "no""#,
         #"k⟨func⟩ f⟨f⟩(k⟨for⟩ x: t⟨Int⟩ = n⟨8⟩) -> t⟨T⟩ { x.f⟨append⟩(n⟨1.5e-3⟩) } c⟨// "no"⟩"#),
        ("swift", ##"@State var a = "\(b["k"] ?? 0) \" c" + #"\"#; .default"##,
         ##"k⟨@State⟩ k⟨var⟩ a = n⟨"⟩\(b[n⟨"k"⟩] ?? n⟨0⟩)n⟨ \" c"⟩ + n⟨#"\"#⟩; .default"##),
        ("swift", "##\"\"\"\n\"\"\"# a\n\"\"\"## + ##\"b\"# c\"##; d",
         "n⟨##\"\"\"⟩\nn⟨\"\"\"# a⟩\nn⟨\"\"\"##⟩ + n⟨##\"b\"# c\"##⟩; d"),
        ("python", #"@cached def f(x): return f"{x:>4} {{y}}" + 'it\'s' # no"#,
         #"k⟨@cached⟩ k⟨def⟩ f⟨f⟩(x): k⟨return⟩ n⟨f"⟩{x:n⟨>4⟩}n⟨ {{y}}"⟩ + n⟨'it\'s'⟩ c⟨# no⟩"#),
        ("python", #"R'a' U"b" Br'c' RB"""d""" Rb(e)"#, #"Rn⟨'a'⟩ Un⟨"b"⟩ Brn⟨'c'⟩ RBn⟨"""d"""⟩ t⟨Rb⟩(e)"#),
        ("python", #"rF"{x}" Fr'{x}' FR"{x}" RF'{x}' t"{x:>4} {{y}}" Rt'{x}' tR"""{x}""" T'{x}'"#,
         #"n⟨rF"⟩{x}n⟨"⟩ n⟨Fr'⟩{x}n⟨'⟩ n⟨FR"⟩{x}n⟨"⟩ n⟨RF'⟩{x}n⟨'⟩ n⟨t"⟩{x:n⟨>4⟩}n⟨ {{y}}"⟩ n⟨Rt'⟩{x}n⟨'⟩ n⟨tR"""⟩{x}n⟨"""⟩ n⟨T'⟩{x}n⟨'⟩"#),
        ("python", ##"f"{v:#04x}" t'{a[1:]:">{w}}' f'{d[:"#"]}' x # c"##,
         ##"n⟨f"⟩{v:n⟨#04x⟩}n⟨"⟩ n⟨t'⟩{a[n⟨1⟩:]:n⟨">⟩{w}}n⟨'⟩ n⟨f'⟩{d[:n⟨"#"⟩]}n⟨'⟩ x c⟨# c⟩"##),
        ("python", #"f"{n:X}{v:d>{w}}{x:\N{EM DASH}<4}""#, #"n⟨f"⟩{n:n⟨X⟩}{v:n⟨d>⟩{w}}{x:n⟨\N{EM DASH}<4⟩}n⟨"⟩"#),
        ("python", "f\"{\nx # c\n}a\" if f\"{y:{\nz}}\" f\"{y:\nif",
         "n⟨f\"⟩{\nx c⟨# c⟩\n}n⟨a\"⟩ k⟨if⟩ n⟨f\"⟩{y:{\nz}}n⟨\"⟩ n⟨f\"⟩{y:\nk⟨if⟩"),
        ("python", "f\"\"\"{\nx # c\n:\n#}\"\"\"", "n⟨f\"\"\"⟩{\nx c⟨# c⟩\n:\nn⟨#⟩}n⟨\"\"\"⟩"),
        ("python", #"rf"\{x}" f"\{x}" f"\N{DASH}" rf"\N{x}""#,
         #"n⟨rf"\⟩{x}n⟨"⟩ n⟨f"\⟩{x}n⟨"⟩ n⟨f"\N{DASH}"⟩ n⟨rf"\N⟩{x}n⟨"⟩"#),
        ("c", #"L"a" U'c' R"x(a"b)x" y"#, #"Ln⟨"a"⟩ Un⟨'c'⟩ n⟨R"x(a"b)x"⟩ y"#),
        ("cpp", "R\"d(a\")\n)d\"; LR\"(a\"b)\" u8R\"--(a)\" b)--\" x",
         "n⟨R\"d(a\")⟩\nn⟨)d\"⟩; n⟨LR\"(a\"b)\"⟩ n⟨u8R\"--(a)\" b)--\"⟩ x"),
        ("rust", ##"br"a\" br#"a"b"# cr"a\" cr#"a"b"# x"##, ##"n⟨br"a\"⟩ n⟨br#"a"b"#⟩ n⟨cr"a\"⟩ n⟨cr#"a"b"#⟩ x"##),
        ("rust", "r##\"a\n\"# b\"## br###\"c\"##\"### r#type", "n⟨r##\"a⟩\nn⟨\"# b\"##⟩ n⟨br###\"c\"##\"###⟩ r#k⟨type⟩"),
        ("js", #"const r = /['"/`]/g; a / b / `${f({c: `d`})}e`; new Map({for: 1})"#,
         #"k⟨const⟩ r = n⟨/['"/`]/⟩g; a / b / n⟨`⟩${f⟨f⟩({c: n⟨`d`⟩})}n⟨e`⟩; k⟨new⟩ t⟨Map⟩({for: n⟨1⟩})"#),
        // A `/` after a keyword starts a regex, and after a name, even one spelled like it, divides.
        ("js", "return /^`{3}/.test(s)\na.new/2+n/m/1",
         "k⟨return⟩ n⟨/^`{3}/⟩.f⟨test⟩(s)\na.new/n⟨2⟩+n/m/n⟨1⟩"),
        ("ts", "interface A { readonly b: string }", "k⟨interface⟩ t⟨A⟩ { k⟨readonly⟩ b: t⟨string⟩ }"),
        ("json", #"{"a": "b: c", "d":[-1, true]}"#, #"{t⟨"a"⟩: n⟨"b: c"⟩, t⟨"d"⟩:[-n⟨1⟩, k⟨true⟩]}"#),
        ("json", #"{"c" : 1}"#, #"{t⟨"c"⟩ : n⟨1⟩}"#),
        ("json5", #"{include: ['**/*.ts', 'a\'//b'], 'k': 1} // c"#,
         #"{t⟨include⟩: [n⟨'**/*.ts'⟩, n⟨'a\'//b'⟩], t⟨'k'⟩: n⟨1⟩} c⟨// c⟩"#),
        ("json5", #"{a : 1}"#, #"{t⟨a⟩ : n⟨1⟩}"#),
        ("bash", ##"for f in "$(ls "a")" a#b; do echo --set $f/x ${f#a} it\'s; done # don't"##,
         ##"k⟨for⟩ f k⟨in⟩ n⟨"⟩$(f⟨ls⟩ n⟨"a"⟩)n⟨"⟩ a#b; k⟨do⟩ f⟨echo⟩ --set t⟨$f⟩/x t⟨${f#a}⟩ it\'s; k⟨done⟩ c⟨# don't⟩"##),
        ("c", "#include <a.h>\nuint8_t c = '\\''; Foo *p = make(MAX_N, 0xE+1);",
         "k⟨#include⟩ <a.h>\nt⟨uint8_t⟩ c = n⟨'\\''⟩; t⟨Foo⟩ *p = f⟨make⟩(MAX_N, n⟨0xE⟩+n⟨1⟩);"),
        ("cpp", #"constexpr auto n = 1'000 + 0xF'F; /* c */ x"#, #"k⟨constexpr⟩ k⟨auto⟩ n = n⟨1'000⟩ + n⟨0xF'F⟩; c⟨/* c */⟩ x"#),
        ("rust", ##"fn f<'a>(s: &'a str) { println!("{}", 'x'); }"##,
         ##"k⟨fn⟩ f<'a>(s: &'a t⟨str⟩) { f⟨println⟩!(n⟨"{}"⟩, n⟨'x'⟩); }"##),
        ("bash", #"echo $'a\'b' 'c\' $$'d\' \\'e' exit"#,
         #"f⟨echo⟩ n⟨$'a\'b'⟩ n⟨'c\'⟩ $$n⟨'d\'⟩ \\n⟨'e'⟩ k⟨exit⟩"#),
        ("bash", "echo \"((\"; cat << \\E-2\nit's\nE-2\n(( (1) << n )); x=$((1<<n))\nexit",
         "f⟨echo⟩ n⟨\"((\"⟩; f⟨cat⟩ n⟨<< \\E-2⟩\nn⟨it's⟩\nn⟨E-2⟩\n(( (n⟨1⟩) << n )); x=$((n⟨1⟩<<n))\nk⟨exit⟩"),
        ("bash", #"a=${b#"}"}${c:-'}'}${d//\'/$'\'}'} exit"#, #"a=t⟨${b#"}"}${c:-'}'}${d//\'/$'\'}'}⟩ k⟨exit⟩"#),
        ("bash", #"echo "${x:-"a b"}" "${y:-${z:-"}"}}" exit"#,
         #"f⟨echo⟩ n⟨"${x:-"a b"}"⟩ n⟨"${y:-${z:-"}"}}"⟩ k⟨exit⟩"#),
        ("bash", #"echo "${x//'"'/}" "${y:-it's ${x#'"'}}" exit"#,
         #"f⟨echo⟩ n⟨"${x//'"'/}"⟩ n⟨"${y:-it's ${x#'"'}}"⟩ k⟨exit⟩"#),
        ("zsh", #"echo "${x//'/}" 'y' exit"#, #"f⟨echo⟩ n⟨"${x//'/}"⟩ n⟨'y'⟩ k⟨exit⟩"#),
        ("bash", "cat <<A <<'B C' >\"f\ng\"\nit's\nA x\nA\nB\nit's\nB C\nexit",
         "f⟨cat⟩ n⟨<<A⟩ n⟨<<'B C'⟩ >n⟨\"f⟩\nn⟨g\"⟩\nn⟨it's⟩\nn⟨A x⟩\nn⟨A⟩\nn⟨B⟩\nn⟨it's⟩\nn⟨B C⟩\nk⟨exit⟩"),
        ("bash", "x=\"$(cat <<E\nit's\nE )\nE)\" <(cat <<F\nF)\n(cat <<G\nG)\nG\nexit",
         "x=n⟨\"⟩$(f⟨cat⟩ n⟨<<E⟩\nn⟨it's⟩\nn⟨E )⟩\nn⟨E⟩)n⟨\"⟩ <(f⟨cat⟩ n⟨<<F⟩\nn⟨F⟩)\n(f⟨cat⟩ n⟨<<G⟩\nn⟨G)⟩\nn⟨G⟩\nk⟨exit⟩"),
        ("go", "func (r *Reader) Read() { fmt.Println(`a\\`, 'b') }",
         "k⟨func⟩ (r *t⟨Reader⟩) f⟨Read⟩() { fmt.f⟨Println⟩(n⟨`a\\`⟩, n⟨'b'⟩) }"),
        ("html", #"<a href="x>y">it's 5</a><!-- <b> --><script>let a = 1</script>"#,
         #"k⟨<a⟩ t⟨href⟩=n⟨"x>y"⟩k⟨>⟩it's 5k⟨</a>⟩c⟨<!-- <b> -->⟩k⟨<script>let⟩ a = n⟨1⟩k⟨</script>⟩"#),
        ("html", #"<styleUrl>#a</styleUrl><scriptSourceDirectory>/*</scriptSourceDirectory>"#,
         #"k⟨<styleUrl>⟩#ak⟨</styleUrl><scriptSourceDirectory>⟩/*k⟨</scriptSourceDirectory>⟩"#),
        ("html", "<style media=\"print\">\na {}</style><script\n  defer>let</script>",
         "k⟨<style⟩ t⟨media⟩=n⟨\"print\"⟩k⟨>⟩\na {}k⟨</style><script⟩\n  t⟨defer⟩k⟨>let</script>⟩"),
        ("html", #"<script src=//a/b.js></script><script>f() // C:\</script><b>"#,
         #"k⟨<script⟩ t⟨src⟩=//t⟨a⟩/t⟨b.js⟩k⟨></script><script>⟩f⟨f⟩() c⟨// C:\⟩k⟨</script><b>⟩"#),
        ("svg", #"<script href="a"/><style/><style>.a{}</style>"#,
         #"k⟨<script⟩ t⟨href⟩=n⟨"a"⟩/k⟨><style⟩/k⟨><style>⟩t⟨.a⟩{}k⟨</style>⟩"#),
        ("html", "<SCRIPT>let</Script><Style>.a{}</STYLE>", "k⟨<SCRIPT>let</Script><Style>⟩t⟨.a⟩{}k⟨</STYLE>⟩"),
        ("html", "<script></scripts> let</script ><style>/*</style\t>x",
         "k⟨<script>⟩</scripts> k⟨let</script⟩ k⟨><style>⟩c⟨/*⟩k⟨</style⟩\tk⟨>⟩x"),
        ("xml", #"<style name="A"><item>/*</item></style>"#,
         #"k⟨<style⟩ t⟨name⟩=n⟨"A"⟩k⟨><item>⟩/*k⟨</item></style>⟩"#),
        ("css", "@media x { .a-b, #c { color: rgb(1, .5) !important } }",
         "k⟨@media⟩ x { t⟨.a-b⟩, n⟨#c⟩ { t⟨color⟩: f⟨rgb⟩(n⟨1⟩, .n⟨5⟩) k⟨!important⟩ } }"),
        ("yaml", "- on: yes # why\n  url: http://a#b\n  c: it's \"d\"",
         "- t⟨on⟩: k⟨yes⟩ c⟨# why⟩\n  t⟨url⟩: http://a#b\n  t⟨c⟩: it's n⟨\"d\"⟩"),
        ("yaml", "'it''s': 'x''' # c", "t⟨'it''s'⟩: n⟨'x'''⟩ c⟨# c⟩"),
        ("sql", "SELECT count(*) from a WHERE b = 'it''s' -- all", "k⟨SELECT⟩ f⟨count⟩(*) k⟨from⟩ a k⟨WHERE⟩ b = n⟨'it''s'⟩ c⟨-- all⟩"),
        ("sql", #"SELECT E'a''b\'c' x, e'\'' y, 'd\' FROM t"#,
         #"k⟨SELECT⟩ n⟨E'a''b\'c'⟩ x, n⟨e'\''⟩ y, n⟨'d\'⟩ k⟨FROM⟩ t"#),
        ("mysql", #"SELECT 'a\'b', "c\"d" FROM t"#, #"k⟨SELECT⟩ n⟨'a\'b'⟩, n⟨"c\"d"⟩ k⟨FROM⟩ t"#),
        ("mysql", "/* /* */ SELECT \"a\nb'c\" # it's\nx", "c⟨/* /* */⟩ k⟨SELECT⟩ n⟨\"a⟩\nn⟨b'c\"⟩ c⟨# it's⟩\nx"),
        ("sql", #"SELECT $$it's$$, $f$ $$' $f$, a$b$c, $1$ FROM t"#,
         #"k⟨SELECT⟩ n⟨$$it's$$⟩, n⟨$f$ $$' $f$⟩, a$b$c, $n⟨1⟩$ k⟨FROM⟩ t"#),
        ("sql", "DELIMITER $$\nEND $$ # it's\nDELIMITER ;\nSELECT", "DELIMITER $$\nk⟨END⟩ $$ c⟨# it's⟩\nDELIMITER ;\nk⟨SELECT⟩"),
        ("sql", #"SELECT [it's], [a]]'b], x[1], ARRAY['y'], ARRAY [2] FROM t"#,
         #"k⟨SELECT⟩ [it's], [a]]'b], x[n⟨1⟩], ARRAY[n⟨'y'⟩], ARRAY [n⟨2⟩] k⟨FROM⟩ t"#),
        ("sql", "E'a'\n-- it's\n\n'b\\'c' x,\n'd\\' y", "n⟨E'a'⟩\nc⟨-- it's⟩\n\nn⟨'b\\'c'⟩ x,\nn⟨'d\\'⟩ y"),
        ("postgres", "/* /* */ it's */ x", "c⟨/* /* */ it's */⟩ x"),
        ("bash", #"x=`cat <<E\#nit's\#nE`\#necho "a `echo "b"` c" "`echo '`" `echo # it's` \`; x=`echo \`a\``; exit"#,
         #"x=`f⟨cat⟩ n⟨<<E⟩\#nn⟨it's⟩\#nn⟨E⟩`\#nf⟨echo⟩ n⟨"a ⟩`f⟨echo⟩ n⟨"b"⟩`n⟨ c"⟩ n⟨"⟩`f⟨echo⟩ n⟨'⟩`n⟨"⟩ `f⟨echo⟩ c⟨# it's⟩` \`; x=`f⟨echo⟩ \`a\``; k⟨exit⟩"#),
        ("bash", #"(a)#it's\#ncase x in b)#'\#necho $(a)#x <(b)#x $((1+(2)))#x a=(1)#x \)#x\#nexit"#,
         #"(a)c⟨#it's⟩\#nk⟨case⟩ x k⟨in⟩ b)c⟨#'⟩\#nf⟨echo⟩ $(a)#x <(b)#x $((n⟨1⟩+(n⟨2⟩)))#x a=(n⟨1⟩)#x \)#x\#nk⟨exit⟩"#),
        ("bash", #"cat <<! <<-.\#nit's\#n!\#nit's\#n\#t.\#nexit"#,
         #"f⟨cat⟩ n⟨<<!⟩ n⟨<<-.⟩\#nn⟨it's⟩\#nn⟨!⟩\#nn⟨it's⟩\#nn⟨\#t.⟩\#nk⟨exit⟩"#),
        ("bash", #"((\#nx<<=n, y = (1) << z\#n))\#necho "$((\#n1<<n ))" $(($(cat <<E\#nit's\#nE\#n)<<n\#n))\#nexit"#,
         #"((\#nx<<=n, y = (n⟨1⟩) << z\#n))\#nf⟨echo⟩ n⟨"⟩$((\#nn⟨1⟩<<n ))n⟨"⟩ $(($(f⟨cat⟩ n⟨<<E⟩\#nn⟨it's⟩\#nn⟨E⟩\#n)<<n\#n))\#nk⟨exit⟩"#),
        ("bash", #"x="$(case $a in\#n  b) case c in d) esacs;; esac;;\#nesac)" "$(echo case in point)" y"#,
         #"x=n⟨"⟩$(k⟨case⟩ t⟨$a⟩ k⟨in⟩\#n  b) k⟨case⟩ c k⟨in⟩ d) esacs;; k⟨esac⟩;;\#nk⟨esac⟩)n⟨"⟩ n⟨"⟩$(f⟨echo⟩ k⟨case⟩ k⟨in⟩ point)n⟨"⟩ y"#),
        ("c", #"// a \\#nb \  \#nc \ d\#ne"#,
         #"c⟨// a \⟩\#nc⟨b \  ⟩\#nc⟨c \ d⟩\#ne"#),
        ("sql", #"q'[it's]' Q'{a'}' nq'(a')' Nq'<a'>' q'!a'\#n!' x"#,
         #"n⟨q'[it's]'⟩ n⟨Q'{a'}'⟩ n⟨nq'(a')'⟩ n⟨Nq'<a'>'⟩ n⟨q'!a'⟩\#nn⟨!'⟩ x"#),
        ("sql", #"SELECT $$plsql_unit, $$plsql_line FROM t\#nAS $$select\#nit's $$; SELECT $$it's$$"#,
         #"k⟨SELECT⟩ $$plsql_unit, $$plsql_line k⟨FROM⟩ t\#nk⟨AS⟩ n⟨$$select⟩\#nn⟨it's $$⟩; k⟨SELECT⟩ n⟨$$it's$$⟩"#),
        ("sql", #"\echo it's\#nSELECT 1 \g\#nSELECT"#,
         #"\echo it's\#nk⟨SELECT⟩ n⟨1⟩ \g\#nk⟨SELECT⟩"#),
        ("sqlite", #" .print it's\#nSELECT .5"#,
         #" .print it's\#nk⟨SELECT⟩ .n⟨5⟩"#),
        ("bash", "> cat <<E\n> E\n> exit", "> f⟨cat⟩ n⟨<<E⟩\n> n⟨E⟩\n> k⟨exit⟩"),
        // The text system ends a line at a paragraph separator too.
        ("swift", "// a\u{2029}/*\nb", "c⟨// a⟩\nc⟨/*⟩\nc⟨b⟩"),
        ("yaml", #"a: "one\#n\#n  # two"\#n- 'it''s\#n # x' # c\#n[ "p\#n # q" ]\#nd: say "hi\#n  e: 'til\#n  f: 1 # z"#,
         #"t⟨a⟩: n⟨"one⟩\#n\#nn⟨  # two"⟩\#n- n⟨'it''s⟩\#nn⟨ # x'⟩ c⟨# c⟩\#n[ n⟨"p⟩\#nn⟨ # q"⟩ ]\#nt⟨d⟩: say n⟨"hi⟩\#n  t⟨e⟩: n⟨'til⟩\#n  t⟨f⟩: n⟨1⟩ c⟨# z⟩"#),
        ("bash", "tmux set -g status-style bg=#333,fg=#fff a:#b;#c",
         "tmux k⟨set⟩ -g status-style bg=#n⟨333⟩,fg=#fff a:#b;c⟨#c⟩"),
        ("yaml", "a: b=#c # d", "t⟨a⟩: b=#c c⟨# d⟩"),
        ("swift", "#\"\"\"#\nx", "n⟨#\"\"\"#⟩\nx"),
        ("{python}", "pass", "k⟨pass⟩"),
        ("{.python .numberLines}", "pass", "k⟨pass⟩"),
    ])
    func coloursTheWordsOfALanguage(language: String, code: String, expected: String) {
        #expect(marked(code: code, in: language) == expected)
    }

    /// The lines of a long block and how each is to be coloured: comments far longer than the stretch
    /// between the places where the state of the lexer is kept, with code between them.
    private static let longBlock: [(code: String, coloured: String)] = (1...600).flatMap { index in
        guard index % 100 == 50 else {
            return [("let a = \"\(index)\" // b", "k⟨let⟩ a = n⟨\"\(index)\"⟩ c⟨// b⟩")]
        }
        return [("/*", "c⟨/*⟩")] + Array(repeating: ("let a = 1", "c⟨let a = 1⟩"), count: 300) + [("*/", "c⟨*/⟩")]
    }

    @Test func linesOfALongBlockAreColouredRightInAnyOrderAndAfterEdits() throws {
        let highlighter = CodeHighlighter()
        var lines = Self.longBlock
        let text = NSMutableString(string: "```swift\n" + lines.map(\.code).joined(separator: "\n") + "\n```\n")
        var generator = SeededGenerator(state: 1)

        func check() {
            let document = MarkdownParser.parse(text as String)
            // The first line is the fence.
            let ranges = text.lines(in: NSRange(location: 0, length: text.length)).dropFirst().prefix(lines.count)
            #expect(ranges.count == lines.count)
            let inAnyOrder = zip(ranges, lines).shuffled(using: &generator)
            let wrong = inAnyOrder.filter { marked($0.0, in: text, of: document, by: highlighter) != $0.1.coloured }
            #expect(wrong.map(\.1.code) == [])
        }
        check()

        // Without its opening, a long comment is code, which only lines below the edit can tell. Nothing
        // is saved above the first comment, so its edit drops every saved state. The second keeps some.
        for _ in 1...2 {
            let opening = text.range(of: "/*")
            text.replaceCharacters(in: opening, with: "//")
            highlighter.textDidChange(TextChange(range: opening, newLength: 2))
            let start = try #require(lines.firstIndex { $0.code == "/*" })
            lines[start] = ("//", "c⟨//⟩")
            for index in start + 1...start + 300 {
                lines[index].coloured = "k⟨let⟩ a = n⟨1⟩"
            }
            lines[start + 301].coloured = "*/"
            check()
        }
    }
}
