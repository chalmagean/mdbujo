import Foundation

/// A person mentioned somewhere in the journal, and on how many pages.
struct Person: Hashable {
    let name: String
    let pageCount: Int
}

/// A mention being typed, up to the caret: `typed` is all of it ("@John D"), `name` the part
/// after the "@" ("John D").
struct PartialMention: Equatable {
    let name: String
    let typed: String
}

/// Mentions of people: `@Mike`, or `@John D.` with an initial.
///
/// A name is one word, starting with a letter, and may end in a capital initial with a dot after
/// a single space ("@John D."). Any other word after it isn't part of the name, in any language:
/// "@Mike Lee" and "@Ana You need" mention Mike and Ana. Words may hold letters, digits, `_` and
/// `-`, but end on a letter or digit, so "@Mike's" and "@Ana." mention Mike and Ana. The @ must
/// start the line or follow a space or "(", so e-mail addresses are not mentions. Names match
/// case-insensitively: @Mike and @mike are the same person.
enum Mentions {
    /// Group 1 is the name: a word, then maybe a space and an initial with a dot.
    private static let regex = try! NSRegularExpression(
        pattern: "(?<=^|[\\s(])@(\\p{L}(?:[\\p{L}\\p{N}_-]*[\\p{L}\\p{N}])?(?: \\p{Lu}\\.)?)")

    /// An @ and a name begun after it, running up to the caret: the word, maybe a space,
    /// a capital and its dot. Group 1 is the name typed so far.
    private static let partialRegex = try! NSRegularExpression(
        pattern: "(?<=^|[\\s(])@((?:\\p{L}[\\p{L}\\p{N}_-]*(?: (?:\\p{Lu}\\.?)?)?)?)$")

    /// Each mention in `text`: where it is (the whole "@…") and the name.
    static func matches(in text: String) -> [(range: NSRange, name: String)] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            (match.range, ns.substring(with: match.range(at: 1)))
        }
    }

    /// The names mentioned in `text`, in order, without the @.
    static func names(in text: String) -> [String] {
        matches(in: text).map(\.name)
    }

    /// The comparison key for a name, so differently cased or spaced mentions count as one person.
    static func key(_ name: String) -> String {
        collapsingSpaces(name).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// How a name is written as a mention.
    static func written(_ name: String) -> String {
        "@" + name
    }

    /// The person a search like "@Mike" or "@John D." looks for, or nil when the query is anything else.
    static func person(inQuery query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let found = matches(in: trimmed)
        guard found.count == 1, found[0].range.length == (trimmed as NSString).length else { return nil }
        return found[0].name
    }

    /// The mention being typed when the caret sits right after "@", "@Jo", "@John " or "@John D".
    /// Nil when the caret isn't in a mention.
    static func partial(beforeCaret text: String) -> PartialMention? {
        let ns = text as NSString
        guard let match = partialRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        return PartialMention(name: ns.substring(with: match.range(at: 1)), typed: ns.substring(with: match.range))
    }

    /// Names to offer for a partly typed mention: those starting with it, most mentioned first.
    /// A name already typed out in full isn't offered again.
    static func suggestions(for partial: String, among people: [Person]) -> [String] {
        // Keeps a trailing space, so "john " offers John D. but not Johnny
        let typed = String(partial.drop { $0.isWhitespace })
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)

        return people
            .filter { key($0.name).hasPrefix(typed) && key($0.name) != typed }
            .sorted { $0.pageCount != $1.pageCount
                ? $0.pageCount > $1.pageCount
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(\.name)
    }

    /// "  John   D. " → "John D.".
    private static func collapsingSpaces(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
