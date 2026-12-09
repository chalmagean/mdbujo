import Foundation

/// The kinds of rapid-logging bullets, each written as a BuJo symbol.
enum Bullet: CaseIterable, Equatable {
    /// `waiting` is a task someone else has to do first: "~ Contract back from @Mike".
    case task, done, migrated, scheduled, event, note, waiting

    var symbol: Character {
        switch self {
        case .task: return "•"
        case .done: return "×"
        case .migrated: return ">"
        case .scheduled: return "<"
        case .event: return "○"
        case .note: return "–"
        case .waiting: return "~"
        }
    }

    init?(symbol: Character) {
        switch symbol {
        case "•": self = .task
        case "×": self = .done
        case ">": self = .migrated
        case "<": self = .scheduled
        case "○": self = .event
        case "–", "-": self = .note
        case "~": self = .waiting
        default: return nil
        }
    }

    /// Tasks that need no further action.
    var isClosedTask: Bool { self == .done || self == .migrated || self == .scheduled }
}

/// Signifiers that sit in front of a bullet to add context.
enum Signifier: Equatable {
    case priority, inspiration

    var symbol: Character { self == .priority ? "*" : "!" }

    init?(symbol: Character) {
        switch symbol {
        case "*": self = .priority
        case "!": self = .inspiration
        default: return nil
        }
    }
}

/// One line of a journal page that starts with a bullet, e.g. `  * • Call the accountant`.
struct BulletLine: Equatable {
    var indent: String
    var signifier: Signifier?
    var bullet: Bullet
    var text: String

    /// Nesting depth: two spaces or one tab per level.
    var level: Int {
        indent.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) } / 2
    }

    /// A task struck through entirely (`• ~~text~~`) was cancelled.
    var isCancelled: Bool {
        bullet == .task && text.count >= 4 && text.hasPrefix("~~") && text.hasSuffix("~~")
    }

    /// A task of yours still to do: what the migration pills count.
    var isOpenTask: Bool { bullet == .task && !isCancelled }

    /// Still unresolved: an open task, or something you're waiting on. Both move to a new month.
    var isPending: Bool { isOpenTask || bullet == .waiting }

    var rendered: String {
        var result = indent
        if let signifier { result += "\(signifier.symbol) " }
        result += "\(bullet.symbol) \(text)"
        return result
    }

    static func parse(_ line: String) -> BulletLine? {
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        var rest = line.dropFirst(indent.count)

        // Optional signifier, followed by a space and a bullet
        var signifier: Signifier?
        if let first = rest.first, let sig = Signifier(symbol: first),
           rest.dropFirst().first == " ",
           let next = rest.dropFirst(2).first, Bullet(symbol: next) != nil {
            signifier = sig
            rest = rest.dropFirst(2)
        }

        // The bullet must be followed by a space or the end of the line
        guard let symbol = rest.first, let bullet = Bullet(symbol: symbol) else { return nil }
        let afterSymbol = rest.dropFirst()
        if afterSymbol.isEmpty {
            return BulletLine(indent: indent, signifier: signifier, bullet: bullet, text: "")
        }
        guard afterSymbol.first == " " else { return nil }
        return BulletLine(indent: indent, signifier: signifier, bullet: bullet,
                          text: String(afterSymbol.dropFirst()))
    }
}

/// Leading-whitespace width of any line (two per tab), used for nesting.
func indentWidth(of line: String) -> Int {
    line.prefix { $0 == " " || $0 == "\t" }.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
}

/// A Markdown heading's level (`### Step 4` is 3), indented or not; nil for any other line.
func headingLevel(of line: String) -> Int? {
    let content = line.drop { $0 == " " || $0 == "\t" }
    let hashes = content.prefix { $0 == "#" }.count
    guard (1...6).contains(hashes), content.dropFirst(hashes).first == " " else { return nil }
    return hashes
}
