import Foundation

/// How a page is shown, as in Obsidian. The file is the same in every mode; only the view changes.
enum ViewMode: String, CaseIterable, Identifiable {
    /// The text exactly as in the file: every symbol and marker visible, only colours added.
    case raw
    /// Styled, with Markdown markers hidden except on the lines being edited (Obsidian's Live Preview).
    case hybrid
    /// Styled with every marker hidden, and read-only apart from ticking tasks (Obsidian's Reading view).
    case rendered

    var id: String { rawValue }

    var title: String {
        switch self {
        case .raw: return "Raw Markdown"
        case .hybrid: return "Hybrid"
        case .rendered: return "Rendered"
        }
    }

    var systemImage: String {
        switch self {
        case .raw: return "chevron.left.forwardslash.chevron.right"
        case .hybrid: return "square.split.2x1"
        case .rendered: return "book"
        }
    }

    /// The mode the shortcut moves on to: Hybrid → Rendered → Raw → Hybrid.
    var next: ViewMode {
        switch self {
        case .hybrid: return .rendered
        case .rendered: return .raw
        case .raw: return .hybrid
        }
    }
}

/// The Markdown markers on a line that Hybrid and Rendered hide: a heading's "#"s, the "**", "*",
/// "~~" and backticks around text, and a link's or image's "[", "](…)" and "!". What they mark up
/// stays visible. Positions are UTF-16, within the line.
enum Markup {
    private static let strike = try! NSRegularExpression(pattern: #"~~(?=\S)(.+?)(?<=\S)~~"#)
    private static let link = try! NSRegularExpression(pattern: #"(!?)\[([^\]\n]+)\]\(([^)\s]*)\)"#)
    private static let heading = try! NSRegularExpression(pattern: #"^[ \t]*(#{1,6} +)"#)

    static func hiddenRanges(in line: String) -> [NSRange] {
        let ns = line as NSString
        let whole = NSRange(location: 0, length: ns.length)
        let code = InlineCode.spans(in: line)
        func inCode(_ range: NSRange) -> Bool {
            code.contains { NSIntersectionRange($0, range).length > 0 || NSLocationInRange(range.location, $0) }
        }
        var hidden: [NSRange] = []

        if let match = heading.firstMatch(in: line, range: whole) { hidden.append(match.range(at: 1)) }

        // Backticks of inline code; nothing inside code is markup
        for span in code {
            hidden.append(NSRange(location: span.location, length: 1))
            hidden.append(NSRange(location: NSMaxRange(span) - 1, length: 1))
        }
        for emphasis in [Emphasis.bold, .italic] {
            let length = emphasis.marker.utf16.count
            for span in emphasis.spans(in: line) where !inCode(span) {
                hidden.append(NSRange(location: span.location, length: length))
                hidden.append(NSRange(location: NSMaxRange(span) - length, length: length))
            }
        }
        for match in strike.matches(in: line, range: whole) where !inCode(match.range) {
            hidden.append(NSRange(location: match.range.location, length: 2))
            hidden.append(NSRange(location: NSMaxRange(match.range) - 2, length: 2))
        }
        for match in link.matches(in: line, range: whole) where !inCode(match.range) {
            // "!" and "[" before the text, "](…)" after it
            let text = match.range(at: 2)
            hidden.append(NSRange(location: match.range.location, length: text.location - match.range.location))
            hidden.append(NSRange(location: NSMaxRange(text), length: NSMaxRange(match.range) - NSMaxRange(text)))
        }
        return hidden.filter { $0.length > 0 }.sorted { $0.location < $1.location }
    }
}
