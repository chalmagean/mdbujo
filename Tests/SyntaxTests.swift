import Foundation

/// The words of `code` highlighted as `kind`.
private func words(_ kind: Syntax.Kind, _ code: String, _ language: String) -> [String] {
    Syntax.tokens(in: code, language: language)
        .filter { $0.kind == kind }
        .map { (code as NSString).substring(with: $0.range) }
}

let syntaxTests: [TestCase] = [
    TestCase(name: "Rust: keywords, functions, strings, numbers and comments") {
        let code = "fn main() { let x = 42; print(\"let 1\"); } // let"
        expectEqual(words(.keyword, code, "rust"), ["fn", "let"])
        expectEqual(words(.entity, code, "rust"), ["main", "print"])
        expectEqual(words(.constant, code, "rust"), ["42"])
        expectEqual(words(.string, code, "rust"), ["\"let 1\""])
        expectEqual(words(.comment, code, "rust"), ["// let"])
    },
    TestCase(name: "Rust: a lifetime doesn't start a string") {
        expectEqual(words(.string, "fn f<'a>(x: &'a str) -> char { 'b' }", "rust"), ["'b'"])
    },
    TestCase(name: "aliases name the same language") {
        for (alias, name) in [("rs", "rust"), ("rb", "ruby"), ("py", "python"), ("ts", "typescript"), ("sh", "bash"), ("yml", "yaml")] {
            let code = "if true # x"
            expectEqual(Syntax.tokens(in: code, language: alias), Syntax.tokens(in: code, language: name), alias)
            expect(Syntax.isKnown(alias), alias)
        }
    },
    TestCase(name: "block comments and multi-line strings span lines") {
        expectEqual(words(.comment, "a /* b\nc */ d", "js"), ["/* b\nc */"])
        expectEqual(words(.string, "x = \"\"\"a\nb\"\"\"", "python"), ["\"\"\"a\nb\"\"\""])
    },
    TestCase(name: "an escaped quote doesn't end a string") {
        expectEqual(words(.string, #"x = "a\"b" + c"#, "ruby"), [#""a\"b""#])
    },
    TestCase(name: "SQL keywords match in any case") {
        expectEqual(words(.keyword, "select * FROM users", "sql"), ["select", "FROM"])
    },
    TestCase(name: "JSON tells keys from values") {
        expectEqual(words(.tag, #"{"a": "b"}"#, "json"), [#""a""#])
        expectEqual(words(.string, #"{"a": "b"}"#, "json"), [#""b""#])
    },
    TestCase(name: "diffs mark added and removed lines") {
        expectEqual(words(.inserted, "+new\n-old\n same", "diff"), ["+new"])
        expectEqual(words(.deleted, "+new\n-old\n same", "diff"), ["-old"])
    },
    TestCase(name: "Ruby: code interpolated in a string is highlighted as code") {
        let code = #"puts "Hi #{@name}, #{h["a"]}!" # done"#
        expectEqual(words(.variable, code, "ruby"), ["@name"])
        expectEqual(words(.string, code, "ruby"), [#""Hi #{"#, "}, #{", #""a""#, #"}!""#])
        expectEqual(words(.comment, code, "ruby"), ["# done"])
    },
    TestCase(name: "Ruby: #{…} outside quotes, as in a heredoc, isn't a comment") {
        expectEqual(words(.comment, "Hello #{@name} there", "ruby"), [])
        expectEqual(words(.variable, "Hello #{@name} there", "ruby"), ["@name"])
    },
    TestCase(name: "Ruby: single quotes don't interpolate") {
        expectEqual(words(.string, "'a #{@b}'", "ruby"), ["'a #{@b}'"])
    },
    TestCase(name: "JavaScript: template literals interpolate") {
        expectEqual(words(.constant, "`a ${1} b`", "js"), ["1"])
    },
    TestCase(name: "an unknown language is left plain") {
        expectEqual(Syntax.tokens(in: "let x = 1", language: "nonsense"), [])
        expectEqual(Syntax.tokens(in: "let x = 1", language: ""), [])
    },
    TestCase(name: "every language's rules compile") {
        for name in Syntax.languageNames {
            expect(Syntax.regex(for: name) != nil, name)
        }
    },
]
