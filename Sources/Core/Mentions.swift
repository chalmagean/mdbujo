import Foundation

/// A person mentioned somewhere in the journal, and on how many pages.
struct Person: Hashable {
    let name: String
    let pageCount: Int
}

/// A mention being typed, up to the caret: `typed` is all of it ("@[Mike L"), `name` the part
/// after the "@" or "@[" ("Mike L").
struct PartialMention: Equatable {
    let name: String
    let typed: String
}

/// Mentions of people: `@Mike` for a one-word name, `@[Mike Lee]` for any other.
///
/// A one-word name starts with a letter and may hold letters, digits, `_` and `-`, but ends on a
/// letter or digit, so "@Mike's" and "@Ana." mention Mike and Ana. The @ must start the line or
/// follow a space or "(", so e-mail addresses are not mentions. Names match case-insensitively:
/// @Mike, @mike and @[Mike] are the same person.
enum Mentions {
    /// Group 1 is a bracketed name, group 2 a one-word name.
    private static let regex = try! NSRegularExpression(
        pattern: "(?<=^|[\\s(])@(?:\\[\\s*([^\\]\\s][^\\]\\n]*?)\\s*\\]|(\\p{L}(?:[\\p{L}\\p{N}_-]*[\\p{L}\\p{N}])?))")

    /// A name that can be written without brackets.
    private static let oneWord = try! NSRegularExpression(pattern: "^\\p{L}(?:[\\p{L}\\p{N}_-]*[\\p{L}\\p{N}])?$")

    /// An @ and a name begun after it, running up to the caret: group 1 inside brackets, group 2 one word.
    private static let partialRegex = try! NSRegularExpression(
        pattern: "(?<=^|[\\s(])@(?:\\[([^\\]\\n]*)|((?:\\p{L}[\\p{L}\\p{N}_-]*)?))$")

    /// Each mention in `text`: where it is (the whole "@…") and the name.
    static func matches(in text: String) -> [(range: NSRange, name: String)] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { match in
            let group = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            return (match.range, collapsingSpaces(ns.substring(with: group)))
        }
    }

    /// The names mentioned in `text`, in order, without the @ or brackets.
    static func names(in text: String) -> [String] {
        matches(in: text).map(\.name)
    }

    /// The comparison key for a name, so differently cased or spaced mentions count as one person.
    static func key(_ name: String) -> String {
        collapsingSpaces(name).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// How a name is written as a mention: "@Mike", or "@[Mike Lee]" when it isn't one word.
    static func written(_ name: String) -> String {
        let ns = name as NSString
        let plain = oneWord.firstMatch(in: name, range: NSRange(location: 0, length: ns.length)) != nil
        return plain ? "@" + name : "@[" + name + "]"
    }

    /// The person a search like "@Mike" or "@[Mike Lee]" looks for, or nil when the query is anything else.
    static func person(inQuery query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let found = matches(in: trimmed)
        guard found.count == 1, found[0].range.length == (trimmed as NSString).length else { return nil }
        return found[0].name
    }

    /// The mention being typed when the caret sits right after "@", "@Mi" or "@[Mike L".
    /// Nil when the caret isn't in a mention.
    static func partial(beforeCaret text: String) -> PartialMention? {
        let ns = text as NSString
        guard let match = partialRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        let group = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
        return PartialMention(name: ns.substring(with: group), typed: ns.substring(with: match.range))
    }

    /// Names to offer for a partly typed mention: those with a word starting with it (so "Lee"
    /// finds Mike Lee), most mentioned first. A name already typed out in full isn't offered again.
    static func suggestions(for partial: String, among people: [Person]) -> [String] {
        // Keeps a trailing space, so "mike " offers Mike Lee but not Mikey
        let typed = String(partial.drop { $0.isWhitespace })
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)

        func matches(_ name: String) -> Bool {
            let words = key(name).split(separator: " ")
            return words.indices.contains { words[$0...].joined(separator: " ").hasPrefix(typed) }
        }

        return people
            .filter { matches($0.name) && key($0.name) != typed }
            .sorted { $0.pageCount != $1.pageCount
                ? $0.pageCount > $1.pageCount
                : $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map(\.name)
    }

    /// "  Mike   Lee " → "Mike Lee".
    private static func collapsingSpaces(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
