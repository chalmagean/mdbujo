import Foundation

/// A person mentioned somewhere in the journal, and on how many pages.
struct Person: Hashable {
    let name: String
    let pageCount: Int
}

/// `@Name` mentions of people. A name starts with a letter and may hold letters, digits,
/// `_` and `-`, but ends on a letter or digit, so "@Mike's" and "@Ana." mention Mike and Ana.
/// Names match case-insensitively: @Mike and @mike are the same person.
enum Mentions {
    /// Group 1 is the name, without the @. The @ must start the line or follow a space or "(",
    /// so e-mail addresses are not mentions.
    static let regex = try! NSRegularExpression(
        pattern: "(?<=^|[\\s(])@(\\p{L}(?:[\\p{L}\\p{N}_-]*[\\p{L}\\p{N}])?)")

    /// The names mentioned in `text`, in order, without the @.
    static func names(in text: String) -> [String] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range(at: 1)) }
    }

    /// The comparison key for a name, so differently cased mentions count as one person.
    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The person a search like "@Mike" looks for, or nil when the query is anything else.
    static func person(inQuery query: String) -> String? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let found = names(in: trimmed)
        guard found.count == 1, trimmed == "@" + found[0] else { return nil }
        return found[0]
    }
}
