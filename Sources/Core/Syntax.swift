import Foundation

/// Syntax highlighting for code blocks. Each language is a list of rules tried in order at every
/// position, so strings and comments come first and nothing inside them is highlighted.
enum Syntax {
    /// What a piece of code is, in the groups GitHub colours.
    enum Kind: Equatable {
        case keyword, entity, constant, string, variable, comment, tag, inserted, deleted
    }

    struct Token: Equatable {
        let range: NSRange
        let kind: Kind
    }

    /// The highlighted parts of `code`, in order. An unknown language has none.
    static func tokens(in code: String, language: String) -> [Token] {
        let name = aliases[language] ?? language
        guard let rules = languages[name], let regex = regex(for: name) else { return [] }
        return regex.matches(in: code, range: NSRange(location: 0, length: code.utf16.count)).flatMap { match -> [Token] in
            // Group n + 1 is rule n: the one that matched says what this is
            guard match.range.length > 0,
                  let rule = rules.indices.first(where: { match.range(at: $0 + 1).location != NSNotFound })
            else { return [] }
            let token = Token(range: match.range, kind: rules[rule].kind)
            return token.kind == .string ? interpolated(token, in: code, language: name) : [token]
        }
    }

    /// Splits a string around the code interpolated in it ("Hi #{name}"), which is highlighted as code.
    private static func interpolated(_ string: Token, in code: String, language: String) -> [Token] {
        let text = (code as NSString).substring(with: string.range)
        guard let rule = interpolations[language], let quote = text.first, rule.quotes.contains(quote) else { return [string] }

        var result: [Token] = []
        var start = 0
        func addString(to end: Int) {
            guard end > start else { return }
            result.append(Token(range: NSRange(location: string.range.location + start, length: end - start), kind: .string))
        }
        for match in rule.regex.matches(in: text, range: NSRange(location: 0, length: text.utf16.count)) {
            addString(to: match.range.location)
            let offset = string.range.location + match.range.location
            result += tokens(in: (text as NSString).substring(with: match.range), language: language).map {
                Token(range: NSRange(location: offset + $0.range.location, length: $0.range.length), kind: $0.kind)
            }
            start = NSMaxRange(match.range)
        }
        addString(to: text.utf16.count)
        return result
    }

    /// Which quotes allow interpolation, and the code inside its braces.
    private static let interpolations: [String: (quotes: String, regex: NSRegularExpression)] = {
        let hash = try! NSRegularExpression(pattern: #"(?<=#\{)[^}\n]+(?=\})"#)
        let dollar = try! NSRegularExpression(pattern: #"(?<=\$\{)[^}\n]+(?=\})"#)
        return ["ruby": ("\"`/", hash), "elixir": ("\"", hash), "javascript": ("`", dollar), "typescript": ("`", dollar)]
    }()

    static func isKnown(_ language: String) -> Bool { languages[aliases[language] ?? language] != nil }

    static var languageNames: [String] { languages.keys.sorted() }

    private static var compiled: [String: NSRegularExpression] = [:]

    /// All of a language's rules as one expression, a group per rule.
    static func regex(for name: String) -> NSRegularExpression? {
        if let regex = compiled[name] { return regex }
        guard let rules = languages[name] else { return nil }
        let pattern = rules.map { "(\($0.pattern))" }.joined(separator: "|")
        let regex = try? NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        compiled[name] = regex
        return regex
    }

    // MARK: - Rules

    /// A rule's pattern must not capture: use (?:…) for groups.
    private typealias Rule = (kind: Kind, pattern: String)

    private static let slashComment: Rule = (.comment, #"//.*"#)
    private static let blockComment: Rule = (.comment, #"/\*[\s\S]*?(?:\*/|\z)"#)
    private static let hashComment: Rule = (.comment, #"(?<!\S)#.*"#)
    /// In Ruby and Elixir "#{…}" is interpolation, as in a heredoc, rather than a comment.
    private static let rubyComment: Rule = (.comment, #"(?<!\S)#(?!\{).*"#)
    /// A string whose interpolated code can hold quotes: "Hi #{user["name"]}".
    private static let rubyString: Rule = (.string, #""(?:[^"\\\n#]++|\\.|#\{[^}\n]*\}|#)*+"?"#)
    private static let dashComment: Rule = (.comment, #"--.*"#)
    private static let doubleQuoted: Rule = (.string, #""[^"\\\n]*+(?:\\.[^"\\\n]*+)*+"?"#)
    private static let singleQuoted: Rule = (.string, #"'[^'\\\n]*+(?:\\.[^'\\\n]*+)*+'?"#)
    private static let backQuoted: Rule = (.string, #"`[^`\\]*+(?:\\[\s\S][^`\\]*+)*+`?"#)
    private static let tripleQuoted: Rule = (.string, #""""[\s\S]*?(?:"""|\z)|'''[\s\S]*?(?:'''|\z)"#)
    /// A regular expression literal, told from division by what comes before it.
    private static let regexLiteral: Rule = (.string, #"(?<=[(,=:\[!&|?{;]|[(,=:\[!&|?{;] )/(?![/* ])[^/\\\n]*+(?:\\.[^/\\\n]*+)*+/[a-z]*"#)
    private static let annotation: Rule = (.entity, #"@[A-Za-z_][\w.]*"#)
    private static let number: Rule = (.constant, #"\b(?:0[xXbBoO][\da-fA-F_]+|\d[\d_]*(?:\.\d[\d_]*)?(?:[eE][+-]?\d+)?)\w*"#)
    private static let function: Rule = (.entity, #"\b[A-Za-z_]\w*[!?]?(?=\()"#)
    private static let typeName: Rule = (.entity, #"\b[A-Z]\w*\b"#)

    /// Whole words, but not properties that happen to share their name (`user.class`).
    private static func words(_ kind: Kind, _ list: String, anyCase: Bool = false) -> Rule {
        let alternatives = list.split(separator: " ").joined(separator: "|")
        return (kind, "(?<![\\w$]|[^.]\\.)(?\(anyCase ? "i" : ""):\(alternatives))(?![\\w$])")
    }

    /// The usual shape of a language: its comments and strings, then numbers, words and names.
    private static func code(_ literals: [Rule], keywords: String, constants: String = "true false null") -> [Rule] {
        literals + [number, words(.keyword, keywords), words(.constant, constants), function, typeName]
    }

    private static let cComments = [slashComment, blockComment]
    private static let cLiterals = cComments + [doubleQuoted, singleQuoted]
    private static let preprocessor: Rule = (.keyword, #"^[ \t]*#[ \t]*\w+"#)

    private static let cKeywords = "auto break case char const continue default do double else enum extern float for goto if inline int long register restrict return short signed sizeof static struct switch typedef union unsigned void volatile while bool"
    private static let jsKeywords = "as async await break case catch class const continue debugger default delete do else export extends finally for from function get if import in instanceof let new of return set static super switch throw try typeof var void while with yield"
    private static let jsConstants = "true false null undefined NaN Infinity this"
    private static let jsLiterals = cLiterals + [backQuoted, regexLiteral]

    // MARK: - Languages

    private static let aliases = [
        "rs": "rust", "rb": "ruby", "py": "python", "python3": "python",
        "js": "javascript", "jsx": "javascript", "mjs": "javascript", "node": "javascript",
        "ts": "typescript", "tsx": "typescript",
        "sh": "bash", "shell": "bash", "zsh": "bash", "console": "bash",
        "yml": "yaml", "jsonc": "json", "json5": "json", "ini": "toml", "conf": "toml",
        "golang": "go", "kt": "kotlin", "h": "c", "c++": "cpp", "cc": "cpp", "hpp": "cpp",
        "cs": "csharp", "c#": "csharp", "objc": "objectivec", "objective-c": "objectivec",
        "xml": "html", "svg": "html", "vue": "html", "erb": "html", "scss": "css", "less": "css",
        "ex": "elixir", "exs": "elixir", "hs": "haskell", "docker": "dockerfile", "make": "makefile",
        "patch": "diff", "postgresql": "sql", "mysql": "sql", "sqlite": "sql",
    ]

    private static let languages: [String: [Rule]] = [
        "rust": code(
            cComments + [
                (.string, ##"\bb?r#+"[\s\S]*?"#+"##),
                (.string, #"b?"[^"\\]*+(?:\\[\s\S][^"\\]*+)*+"?"#),
                (.string, #"'(?:\\[^'\n]+|[^'\\\n])'"#),
                (.keyword, #"'[a-z_]\w*"#),                  // lifetimes
                (.constant, #"#!?\[[^\]\n]*\]"#),            // attributes
                (.entity, #"\b[a-z_]\w*!(?=[ (\[{])"#),      // macros
                (.keyword, #"(?<=\.)await\b"#),
            ],
            keywords: "as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return static struct super trait type union unsafe use where while bool char str i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64",
            constants: "true false self Self None Some Ok Err"),
        "swift": code(
            cComments + [tripleQuoted, doubleQuoted, (.keyword, #"[@#][A-Za-z]\w*"#)],
            keywords: "actor any as associatedtype async await break case catch class continue convenience default defer deinit do else enum extension fallthrough fileprivate final for func get guard if import in indirect infix init inout internal is lazy let mutating nonisolated open operator optional override postfix precedencegroup prefix private protocol public repeat required rethrows return set some static struct subscript switch throw throws try typealias unowned var weak where while",
            constants: "true false nil self Self super"),
        "ruby": code(
            [(.comment, #"^=begin[\s\S]*?(?:^=end|\z)"#), rubyComment, rubyString, singleQuoted, backQuoted, regexLiteral,
             (.constant, #"(?<!:):[A-Za-z_]\w*[?!]?|\b[A-Za-z_]\w*[?!]?:(?![:\w])"#),   // :symbol and key:
             (.variable, #"@{1,2}[A-Za-z_]\w*|\$\w+"#)],
            keywords: "BEGIN END alias and begin break case class def defined? do else elsif end ensure extend for if in include module next not or prepend private protected public raise redo require require_relative rescue retry return super then undef unless until when while yield attr_accessor attr_reader attr_writer",
            constants: "true false nil self __FILE__ __LINE__ __method__"),
        "python": code(
            [hashComment, tripleQuoted, doubleQuoted, singleQuoted, annotation],
            keywords: "and as assert async await break case class continue def del elif else except finally for from global if import in is lambda match nonlocal not or pass raise return try while with yield",
            constants: "True False None self cls"),
        "javascript": code(jsLiterals, keywords: jsKeywords, constants: jsConstants),
        "typescript": code(
            jsLiterals + [annotation],
            keywords: jsKeywords + " abstract any boolean declare enum implements infer interface is keyof module namespace never number object private protected public readonly satisfies string symbol type unknown",
            constants: jsConstants),
        "go": code(
            cLiterals + [(.string, #"`[^`]*`?"#)],
            keywords: "break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var any bool byte error float32 float64 int int8 int16 int32 int64 rune string uint uint8 uint16 uint32 uint64 uintptr",
            constants: "true false nil iota"),
        "c": code(cLiterals + [preprocessor], keywords: cKeywords, constants: "true false NULL"),
        "cpp": code(
            cLiterals + [preprocessor],
            keywords: cKeywords + " catch class concept consteval constexpr co_await co_return co_yield decltype delete explicit export final friend mutable namespace new noexcept operator override private protected public requires static_cast dynamic_cast reinterpret_cast const_cast template throw try typename using virtual",
            constants: "true false nullptr NULL this"),
        "objectivec": code(
            cLiterals + [preprocessor, (.keyword, #"@[a-z]\w*"#)],
            keywords: cKeywords + " id instancetype nonatomic strong weak copy assign readonly",
            constants: "YES NO nil NULL self super true false"),
        "csharp": code(
            cLiterals + [preprocessor],
            keywords: "abstract as async await base bool break byte case catch char checked class const continue decimal default delegate do double else enum event explicit extern finally fixed float for foreach get if implicit in init int interface internal is lock long namespace new object operator out override params private protected public readonly record ref return sbyte sealed set short sizeof static string struct switch throw try typeof uint ulong unsafe ushort using var virtual void volatile when where while yield",
            constants: "true false null this"),
        "java": code(
            cComments + [tripleQuoted, doubleQuoted, singleQuoted, annotation],
            keywords: "abstract assert boolean break byte case catch char class continue default do double else enum extends final finally float for if implements import instanceof int interface long native new package permits private protected public record return sealed short static strictfp switch synchronized throw throws transient try var void volatile while yield",
            constants: "true false null this super"),
        "kotlin": code(
            cComments + [tripleQuoted, doubleQuoted, singleQuoted, annotation],
            keywords: "abstract as break by catch class companion const constructor continue crossinline data do else enum expect external final finally for fun get if import in infix init inline inner interface internal is lateinit noinline object open operator out override package private protected public reified return sealed set suspend tailrec throw try typealias val var vararg when where while",
            constants: "true false null this super"),
        "scala": code(
            cComments + [tripleQuoted, doubleQuoted, annotation],
            keywords: "abstract case catch class def do else enum extends final finally for given if implicit import lazy match new object override package private protected return sealed then throw trait try type using val var while with yield",
            constants: "true false null this super"),
        "dart": code(
            cComments + [tripleQuoted, doubleQuoted, singleQuoted, annotation],
            keywords: "abstract as assert async await break case catch class const continue default do dynamic else enum export extends extension factory final finally for get if implements import in is late library mixin new on operator part required rethrow return sealed set static switch throw try typedef var void while with yield bool double int num",
            constants: "true false null this super"),
        "php": code(
            cLiterals + [hashComment, (.variable, #"\$\w+"#), (.keyword, #"<\?(?:php|=)?|\?>"#)],
            keywords: "abstract and array as break case catch class clone const continue declare default do echo else elseif enum extends final finally fn for foreach function global if implements include include_once instanceof interface match namespace new or print private protected public readonly require require_once return static switch throw trait try use var while yield int string bool float void mixed",
            constants: "true false null self parent TRUE FALSE NULL"),
        "zig": code(
            [slashComment, doubleQuoted, singleQuoted, (.entity, #"@[A-Za-z]\w*"#)],
            keywords: "align and anytype asm break catch comptime const continue defer else enum errdefer error export extern fn for if inline noalias or orelse packed pub return struct switch test threadlocal try union unreachable var volatile while bool void usize isize u8 u16 u32 u64 i8 i16 i32 i64 f32 f64",
            constants: "true false null undefined"),
        "lua": code(
            [(.comment, #"--\[\[[\s\S]*?(?:\]\]|\z)"#), dashComment, (.string, #"\[\[[\s\S]*?(?:\]\]|\z)"#), doubleQuoted, singleQuoted],
            keywords: "and break do else elseif end for function goto if in local not or repeat return then until while",
            constants: "true false nil self"),
        "elixir": code(
            [rubyComment, tripleQuoted, rubyString, singleQuoted,
             (.constant, #"(?<!:):[A-Za-z_]\w*[?!]?|\b[A-Za-z_]\w*[?!]?:(?![:\w])"#), (.variable, #"@[a-z_]\w*"#)],
            keywords: "after alias and case catch cond def defimpl defmacro defmodule defp defprotocol defstruct do else end fn for if import in not or quote raise receive require rescue try unless unquote use when with",
            constants: "true false nil"),
        "haskell": code(
            [(.comment, #"\{-[\s\S]*?(?:-\}|\z)"#), dashComment, doubleQuoted, (.string, #"'(?:\\[^'\n]+|[^'\\\n])'"#)],
            keywords: "case class data default deriving do else family forall foreign if import in infix infixl infixr instance let module newtype of qualified then type where",
            constants: "True False Nothing Just"),
        "r": code(
            [hashComment, doubleQuoted, singleQuoted],
            keywords: "break else for function if in next repeat return while library",
            constants: "TRUE FALSE NULL NA NaN Inf"),
        "bash": [
            hashComment,
            (.string, #""[^"\\]*+(?:\\[\s\S][^"\\]*+)*+"?|'[^']*'?"#),
            (.variable, #"\$(?:\{[^}\n]*\}|\w+|[@#?!*$-])"#),
            (.variable, #"\b[A-Za-z_]\w*(?==)"#),
            words(.keyword, "if then else elif fi for while until do done case esac in function select return exit break continue local export readonly declare"),
            words(.constant, "alias cd echo eval exec printf read set shift source test trap unset true false"),
            function,
        ],
        "sql": [
            dashComment, blockComment, singleQuoted, doubleQuoted, number,
            words(.keyword, "add all alter and any as asc begin between by cascade case check column commit constraint create cross database default delete desc distinct drop else end exists foreign from full function group having if in index inner insert intersect into is join key left like ilike limit not offset on or order outer over partition primary references replace returning right rollback row select set table then transaction trigger union unique update using values view when where with bigint boolean char date decimal float int integer json jsonb numeric serial smallint text time timestamp uuid varchar", anyCase: true),
            words(.constant, "null true false", anyCase: true),
            function,
        ],
        "json": [
            slashComment, blockComment,
            (.tag, #""[^"\\\n]*+(?:\\.[^"\\\n]*+)*+"(?=\s*:)"#),
            doubleQuoted, number, words(.constant, "true false null"),
        ],
        "yaml": [
            hashComment,
            (.tag, #"(?<![^\s{,])[\w./-]+(?=:(?:\s|$))"#),
            doubleQuoted, (.string, #"(?<!\w)'[^'\n]*'"#),
            (.variable, #"(?<!\S)[&*][\w-]+"#), number, words(.constant, "true false null yes no on off"),
        ],
        "toml": [
            (.comment, #"(?<!\S)[#;].*"#),
            (.entity, #"^[ \t]*\[[^\]\n]*\]+"#),
            (.variable, #"^[ \t]*[\w.-]+(?=[ \t]*=)"#),
            tripleQuoted, doubleQuoted, singleQuoted, number, words(.constant, "true false"),
        ],
        "html": [
            (.comment, #"<!--[\s\S]*?(?:-->|\z)"#),
            (.keyword, #"<![A-Za-z]+[^>\n]*>|<\?[\s\S]*?\?>"#),
            (.tag, #"(?<=<|</)[A-Za-z][\w:.-]*"#),
            (.constant, #"(?<=\s)[\w:@.-]+(?=\s*=\s*["'{])|&#?\w+;"#),
            (.string, #"(?<==)(?:"[^"]*"?|'[^']*'?)"#),
        ],
        "css": [
            blockComment, (.comment, #"(?<!\S)//.*"#), doubleQuoted, singleQuoted,
            (.keyword, #"@[\w-]+|![a-z]+"#), (.variable, #"\$[\w-]+|--[\w-]+"#),
            (.constant, #"#[\da-fA-F]{3,8}\b|[.#][A-Za-z_][\w-]*"#),
            (.constant, #"(?<![\w-])-?(?:\d+(?:\.\d+)?|\.\d+)(?:[a-z]+|%)?"#),
            (.constant, #"(?<![\w-])[a-z][a-z-]*(?=\s*:\s[^{}\n]*(?:;|$))"#),       // property:
            (.entity, #"(?<![\w-])[a-z][\w-]*(?=\()"#),
            (.tag, #"(?<![\w-])[a-z][a-z0-9]*(?=[^;{}()]*\{)"#),                   // selectors
        ],
        "dockerfile": [
            hashComment, doubleQuoted, singleQuoted, (.variable, #"\$(?:\{[^}\n]*\}|\w+)"#),
            (.keyword, #"^[ \t]*(?i:from|run|cmd|label|expose|env|add|copy|entrypoint|volume|user|workdir|arg|onbuild|stopsignal|healthcheck|shell)\b|\bAS\b"#),
        ],
        "makefile": [
            hashComment, doubleQuoted, singleQuoted, (.variable, #"\$(?:\([^)\n]*\)|\{[^}\n]*\}|[@<^*?])"#),
            (.entity, #"^[\w./%-]+(?=[^=\n]*:(?!=))"#), (.variable, #"^\w+(?=\s*[:?+]?=)"#),
            (.keyword, #"^(?:include|ifeq|ifneq|ifdef|ifndef|else|endif|define|endef|export)\b"#),
        ],
        "diff": [
            (.constant, #"^(?:\+\+\+ |--- |diff |index ).*"#), (.entity, #"^@@.*"#),
            (.inserted, #"^\+.*"#), (.deleted, #"^-.*"#),
        ],
    ]
}
