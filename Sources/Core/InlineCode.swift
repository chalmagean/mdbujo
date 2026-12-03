import Foundation

/// Markdown inline code: text between single backticks on one line, like `brew upgrade`.
enum InlineCode {
    /// A backtick, at least one character that isn't a backtick or line break, and a closing backtick.
    private static let pattern = try! NSRegularExpression(pattern: "`[^`\\n]+`")

    /// Every code span in `text`, backticks included.
    static func spans(in text: String) -> [NSRange] {
        pattern.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).map(\.range)
    }

    /// Whether `range` of `text` overlaps a code span. Only the lines `range` touches are searched,
    /// so this stays cheap on a long page.
    static func isInCode(_ range: NSRange, in text: String) -> Bool {
        let string = text as NSString
        guard NSMaxRange(range) <= string.length else { return false }
        let lines = string.lineRange(for: range)
        return spans(in: string.substring(with: lines)).contains { span in
            let absolute = NSRange(location: lines.location + span.location, length: span.length)
            return NSIntersectionRange(absolute, range).length > 0
        }
    }
}
