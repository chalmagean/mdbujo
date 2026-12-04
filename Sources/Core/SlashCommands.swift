import Foundation

/// A slash command being typed just before the caret, like "/ta": the query after the slash,
/// and all of it as typed.
struct PartialSlashCommand: Equatable {
    let query: String
    let typed: String
}

/// The commands offered after typing "/", like in Notion: what the Entry menu does to a line,
/// plus Markdown, as in Notion: numbered lists, headings, quotes, dividers, tables, code blocks,
/// and bold, italic, strikethrough, inline code, links and images.
/// Each line command sets the line to what it names; none of them toggles. The inline ones put
/// their markers where the "/" was, with the caret between them.
enum SlashCommand: CaseIterable, Equatable {
    // Markdown
    case heading1, heading2, heading3, heading4, heading5, heading6
    case numberedList, quote, divider, table, code
    case bold, italic, strikethrough, inlineCode, link, image
    // MDBujo's own
    case task, event, note, waiting, done, migrated, cancelled, schedule
    case priority, inspiration

    /// The list shows plain Markdown and MDBujo's own entries apart.
    enum Group: CaseIterable {
        case markdown, bujo

        var title: String { self == .markdown ? "Markdown" : "MDBujo" }
    }

    var group: Group {
        switch self {
        case .task, .event, .note, .waiting, .done, .migrated, .cancelled, .schedule, .priority, .inspiration: return .bujo
        default: return .markdown
        }
    }

    var title: String {
        switch self {
        case .task: return "Task"
        case .event: return "Event"
        case .note: return "Note"
        case .numberedList: return "Numbered List"
        case .waiting: return "Waiting"
        case .done: return "Done"
        case .migrated: return "Migrated"
        case .cancelled: return "Cancelled"
        case .schedule: return "Schedule…"
        case .priority: return "Priority"
        case .inspiration: return "Inspiration"
        case .heading1: return "Heading 1"
        case .heading2: return "Heading 2"
        case .heading3: return "Heading 3"
        case .heading4: return "Heading 4"
        case .heading5: return "Heading 5"
        case .heading6: return "Heading 6"
        case .quote: return "Quote"
        case .divider: return "Divider"
        case .table: return "Table"
        case .code: return "Code Block"
        case .bold: return "Bold"
        case .italic: return "Italic"
        case .strikethrough: return "Strikethrough"
        case .inlineCode: return "Inline Code"
        case .link: return "Link"
        case .image: return "Image"
        }
    }

    /// What the list shows in front of the title.
    var symbol: String {
        switch self {
        case .task: return "□"
        case .event: return "○"
        case .note: return "–"
        case .numberedList: return "1."
        case .waiting: return "~"
        case .done: return "×"
        case .migrated: return ">"
        case .cancelled: return "~~"
        case .schedule: return "<"
        case .priority: return "*"
        case .inspiration: return "!"
        case .heading1: return "H1"
        case .heading2: return "H2"
        case .heading3: return "H3"
        case .heading4: return "H4"
        case .heading5: return "H5"
        case .heading6: return "H6"
        case .quote: return "❝"
        case .divider: return "—"
        case .table: return "⊞"
        case .code: return "{ }"
        case .bold: return "B"
        case .italic: return "I"
        case .strikethrough: return "S"
        case .inlineCode: return "`"
        case .link: return "↗"
        case .image: return "▣"
        }
    }

    /// The menu shortcut for the same thing, if there is one.
    var shortcut: String {
        switch self {
        case .task: return "⌘1"
        case .event: return "⌘2"
        case .note: return "⌘3"
        case .waiting: return "⌘4"
        case .done: return "⌘D"
        case .migrated: return "⌘>"
        case .cancelled: return "⇧⌘X"
        case .schedule: return "⇧⌘S"
        case .priority: return "⌥⌘1"
        case .inspiration: return "⌥⌘2"
        case .bold: return "⌘B"
        case .italic: return "⌘I"
        default: return ""
        }
    }

    /// Other words that find the command.
    private var keywords: [String] {
        switch self {
        case .task: return ["todo", "to-do", "checkbox"]
        case .event: return ["meeting", "appointment"]
        case .note: return ["bulleted", "bullet", "list", "text"]
        case .numberedList: return ["ordered", "list", "1."]
        case .waiting: return ["delegated"]
        case .done: return ["complete", "check"]
        case .migrated: return ["moved", "migrate"]
        case .cancelled: return ["cancel"]
        case .schedule: return ["later", "date"]
        case .priority: return ["important"]
        case .inspiration: return ["idea"]
        case .heading1: return ["h1", "header", "title"]
        case .heading2: return ["h2", "header"]
        case .heading3: return ["h3", "header"]
        case .heading4: return ["h4", "header"]
        case .heading5: return ["h5", "header"]
        case .heading6: return ["h6", "header"]
        case .quote: return ["blockquote", "citation"]
        case .divider: return ["rule", "line", "separator", "hr"]
        case .table: return ["grid", "columns"]
        case .code: return ["snippet", "fence"]
        case .bold: return ["strong"]
        case .italic: return ["emphasis"]
        case .strikethrough: return ["strike"]
        case .inlineCode: return ["monospace"]
        case .link: return ["url"]
        case .image: return ["picture", "photo"]
        }
    }

    // MARK: - Finding commands

    /// "/" at the start of a line, its text, or after a space, followed by letters or digits only,
    /// so "and/or", "12/04", "https://" and "/usr/bin/" never open the list.
    private static let partialRegex = try! NSRegularExpression(pattern: #"(?<=^|\s)/([\p{L}\p{N}]{0,20})$"#)

    /// The slash command typed at the end of `text` (a line up to the caret), if any.
    static func partial(beforeCaret text: String) -> PartialSlashCommand? {
        let ns = text as NSString
        guard let match = partialRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))
        else { return nil }
        return PartialSlashCommand(query: ns.substring(with: match.range(at: 1)), typed: ns.substring(with: match.range))
    }

    /// The commands for `query` on `line` (the line without the typed command), group by group:
    /// in each, those whose title starts with it first, then those with another word of the title
    /// starting with it, then those found by another word. The group with the best match comes first;
    /// with nothing typed, Markdown comes first. Schedule is only offered
    /// on an open task, the only kind of line it works on.
    static func matching(_ query: String, on line: String) -> [SlashCommand] {
        let query = query.lowercased()
        let available = allCases.filter { $0 != .schedule || BulletLine.parse(line)?.isOpenTask == true }
        guard !query.isEmpty else { return available }   // already in group order

        func words(_ text: String) -> [String] {
            text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        func rank(_ command: SlashCommand) -> Int? {
            let titleWords = words(command.title)
            if titleWords.joined().hasPrefix(query) { return 0 }
            if titleWords.contains(where: { $0.hasPrefix(query) }) { return 1 }
            if command.keywords.flatMap(words).contains(where: { $0.hasPrefix(query) }) { return 2 }
            return nil
        }
        let ranked = available.compactMap { command in rank(command).map { (command, $0) } }
        let groups = Group.allCases.enumerated().map { index, group in
            (index: index, best: ranked.filter { $0.0.group == group }.map(\.1).min() ?? .max)
        }
        func key(_ entry: (offset: Int, element: (SlashCommand, Int))) -> [Int] {
            let group = groups.first { Group.allCases[$0.index] == entry.element.0.group }!
            return [group.best, group.index, entry.element.1, entry.offset]
        }
        return ranked.enumerated()
            .sorted { key($0).lexicographicallyPrecedes(key($1)) }
            .map(\.element.0)
    }

    // MARK: - Applying a command

    /// What picking a command makes of the line: its new text (a code block, divider or table adds
    /// lines), and where the caret goes, or what's selected, in it.
    struct Result: Equatable {
        let text: String
        let caret: Int
        var selectionLength = 0
    }

    /// The line after picking `command`, with the typed command (`typed`, a UTF-16 range in `line`)
    /// taken out. `previousLine` (nil at the top of the page) lets a numbered list count on, and keeps
    /// a divider or table off a line of text, which Markdown would otherwise read differently.
    func apply(to line: String, removing typed: NSRange, previousLine: String? = nil) -> Result {
        let ns = line as NSString
        let before = ns.substring(to: typed.location)
        let after = ns.substring(from: NSMaxRange(typed))

        if let (open, close) = inlineMarkers {
            return Result(text: before + open + close + after, caret: before.utf16.count + open.utf16.count)
        }
        // A command typed at the end of the text leaves no trailing space behind ("• Call /ta"),
        // but one typed right after the bullet keeps it ("• /ev").
        var stripped = before + after
        if after.isEmpty {
            let trimmed = String(before.reversed().drop { $0 == " " || $0 == "\t" }.reversed())
            let parts = LineParts(trimmed)
            if !parts.text.isEmpty { stripped = trimmed }
        }

        let indent = String(stripped.prefix { $0 == " " || $0 == "\t" })
        let isBlank = stripped.trimmingCharacters(in: .whitespaces).isEmpty
        // Directly under text, "---" would make that text a heading, and a table might not start
        let textAbove = !isBlank || (previousLine.map { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? false)
        let lead = isBlank ? (textAbove ? "\n" : "") : stripped + (textAbove ? "\n\n" : "\n")
        switch self {
        case .code:
            let text = (isBlank ? "" : stripped + "\n") + indent + "```"
            return Result(text: text, caret: text.utf16.count)
        case .divider:
            // The caret goes on a new line under it, to write on
            let text = lead + "---\n" + (isBlank ? indent : "")
            return Result(text: text, caret: text.utf16.count)
        case .table:
            let text = lead + MarkdownBlocks.tableTemplate(indent: isBlank ? indent : "")
            // The first header cell is selected, to type over
            let header = (lead as NSString).length + (isBlank ? indent.utf16.count : 0) + 2
            return Result(text: text, caret: header, selectionLength: "Column".utf16.count)
        default: break
        }

        var parts = LineParts(stripped)
        // Where the caret was in the line's own text: after the command is taken out, that's where it was typed
        let textStart = stripped.utf16.count - parts.text.utf16.count
        let caretInText = max(0, min(typed.location, stripped.utf16.count) - textStart)

        var textOffset = 0
        switch self {
        case .task: parts.marker = .bullet(.task)
        case .event: parts.marker = .bullet(.event)
        case .note: parts.marker = .bullet(.note)
        case .numberedList:
            let previous = previousLine.flatMap(MarkdownBlocks.numbered)
            let number = previous.map { $0.indent == parts.indent ? $0.number + 1 : 1 } ?? 1
            parts.marker = .numbered(number)
            parts.signifier = nil
        case .quote:
            parts.marker = .quote
            parts.signifier = nil
        case .waiting: parts.marker = .bullet(.waiting)
        case .done: parts.marker = .bullet(.done)
        case .migrated: parts.marker = .bullet(.migrated)
        case .cancelled:
            parts.marker = .bullet(.task)
            if !BulletLine(indent: "", signifier: nil, bullet: .task, text: parts.text).isCancelled {
                parts.text = "~~\(parts.text)~~"
                textOffset = 2
            }
        case .schedule: break   // the editor asks where to, once the command is out of the line
        case .priority, .inspiration:
            if case .bullet = parts.marker {} else { parts.marker = .bullet(self == .priority ? .task : .note) }
            parts.signifier = self == .priority ? .priority : .inspiration
        case .heading1: parts.setHeading(1)
        case .heading2: parts.setHeading(2)
        case .heading3: parts.setHeading(3)
        case .heading4: parts.setHeading(4)
        case .heading5: parts.setHeading(5)
        case .heading6: parts.setHeading(6)
        case .code, .divider, .table, .bold, .italic, .strikethrough, .inlineCode, .link, .image: break
        }

        let text = parts.rendered
        let newTextStart = text.utf16.count - parts.text.utf16.count
        let caret = min(newTextStart + textOffset + caretInText, text.utf16.count - textOffset)
        return Result(text: text, caret: caret)
    }

    /// What an inline command puts around the caret.
    private var inlineMarkers: (open: String, close: String)? {
        switch self {
        case .bold: return ("**", "**")
        case .italic: return ("*", "*")
        case .strikethrough: return ("~~", "~~")
        case .inlineCode: return ("`", "`")
        case .link: return ("[", "]()")
        case .image: return ("![", "]()")
        default: return nil
        }
    }
}

/// A line split into what comes before its text (indent, signifier, bullet or heading marker) and the text.
private struct LineParts {
    enum Marker: Equatable {
        case none
        case bullet(Bullet)
        case heading(Int)
        case numbered(Int)
        case quote
    }

    var indent: String
    var signifier: Signifier?
    var marker: Marker
    var text: String

    private static let headingRegex = try! NSRegularExpression(pattern: #"^([ \t]*)(#{1,6}) +(.*)$"#)

    init(_ line: String) {
        if let bullet = BulletLine.parse(line) {
            self.init(indent: bullet.indent, signifier: bullet.signifier, marker: .bullet(bullet.bullet), text: bullet.text)
            return
        }
        let ns = line as NSString
        if let match = Self.headingRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
            self.init(indent: ns.substring(with: match.range(at: 1)), signifier: nil,
                      marker: .heading(match.range(at: 2).length), text: ns.substring(with: match.range(at: 3)))
            return
        }
        if let item = MarkdownBlocks.numbered(line) {
            self.init(indent: item.indent, signifier: nil, marker: .numbered(item.number), text: item.text)
            return
        }
        if let quote = MarkdownBlocks.quote(line) {
            self.init(indent: quote.indent, signifier: nil, marker: .quote, text: quote.text)
            return
        }
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        self.init(indent: indent, signifier: nil, marker: .none, text: String(line.dropFirst(indent.count)))
    }

    private init(indent: String, signifier: Signifier?, marker: Marker, text: String) {
        self.indent = indent
        self.signifier = signifier
        self.marker = marker
        self.text = text
    }

    /// Headings start at the left edge and carry no signifier.
    mutating func setHeading(_ level: Int) {
        marker = .heading(level)
        indent = ""
        signifier = nil
    }

    var rendered: String {
        switch marker {
        case .none: return indent + text
        case .heading(let level): return indent + String(repeating: "#", count: level) + " " + text
        case .numbered(let number): return indent + "\(number). " + text
        case .quote: return indent + ">" + text
        case .bullet(let bullet): return BulletLine(indent: indent, signifier: signifier, bullet: bullet, text: text).rendered
        }
    }
}
