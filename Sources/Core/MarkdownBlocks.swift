import Foundation

/// A numbered list item: `  3. Call the bank` or `1) First`.
struct NumberedLine: Equatable {
    var indent: String
    var number: Int
    /// "." or ")".
    var delimiter: Character
    var text: String

    var rendered: String { "\(indent)\(number)\(delimiter) \(text)" }
}

/// Markdown blocks besides BuJo bullets and headings: numbered lists, quotes, dividers and tables.
///
/// A quote is written `>text`, with no space after the `>`: Markdown reads it as a quote all the
/// same, while `> text` stays a migrated task, as in BuJo.
enum MarkdownBlocks {
    private static let numberedRegex = try! NSRegularExpression(pattern: #"^([ \t]*)(\d{1,9})([.)])(?: (.*))?$"#)
    private static let dividerRegex = try! NSRegularExpression(pattern: #"^[ \t]*(?:-{3,}|\*{3,}|_{3,})[ \t]*$"#)

    static func numbered(_ line: String) -> NumberedLine? {
        let ns = line as NSString
        guard let match = numberedRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
              let number = Int(ns.substring(with: match.range(at: 2))) else { return nil }
        let text = match.range(at: 4).location == NSNotFound ? "" : ns.substring(with: match.range(at: 4))
        // "1." alone is an item still to be written; "1.5" isn't an item at all
        if match.range(at: 4).location == NSNotFound, ns.length != NSMaxRange(match.range(at: 3)) { return nil }
        return NumberedLine(indent: ns.substring(with: match.range(at: 1)), number: number,
                            delimiter: Character(ns.substring(with: match.range(at: 3))), text: text)
    }

    /// The text of a quote line (`>text`, or `>` alone), after its indent and `>`.
    /// `> text` is a migrated task, not a quote.
    static func quote(_ line: String) -> (indent: String, text: String)? {
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        let rest = line.dropFirst(indent.count)
        guard rest.first == ">", rest.dropFirst().first != " " else { return nil }
        return (indent, String(rest.dropFirst()))
    }

    /// `---`, `***` or `___` alone on a line.
    static func isDivider(_ line: String) -> Bool {
        dividerRegex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }

    /// A table row: a line starting with `|`.
    static func isTableRow(_ line: String) -> Bool {
        line.drop { $0 == " " || $0 == "\t" }.first == "|"
    }

    /// The row under a table's header: `| --- | :---: |`.
    static func isTableSeparator(_ line: String) -> Bool {
        isTableRow(line) && line.contains("-") && line.allSatisfy { "|-: \t".contains($0) }
    }

    /// A new table: a header row, its separator and one empty row.
    static func tableTemplate(columns: Int = 2, indent: String = "") -> String {
        let header = "|" + Array(repeating: " Column |", count: columns).joined()
        let separator = "|" + Array(repeating: " --- |", count: columns).joined()
        let row = "|" + Array(repeating: "  |", count: columns).joined()
        return [header, separator, row].map { indent + $0 }.joined(separator: "\n")
    }

    /// Tab in a table: selects the next cell's text (or puts the caret in it when it's empty), on the
    /// next row after the last cell, adding an empty row after the last one. nil outside a table.
    static func nextCell(in text: String, at caret: Int) -> PageEditing.Edit? {
        let string = text as NSString
        var line = lineRange(at: caret, in: string)
        guard isTableRow(string.substring(with: line)) else { return nil }

        // Pipes after the caret on this line; a cell starts after each one that isn't the last
        if let cell = cell(after: caret, in: line, of: string) {
            return PageEditing.Edit(NSRange(location: caret, length: 0), "", selection: cell)
        }

        // The first cell of the next row, past the separator
        var next = NSMaxRange(line) + 1
        while next <= string.length {
            let nextLine = lineRange(at: next, in: string)
            let nextText = string.substring(with: nextLine)
            guard next < string.length || nextLine.length > 0, isTableRow(nextText) else { break }
            if !isTableSeparator(nextText), let cell = cell(after: nextLine.location, in: nextLine, of: string) {
                return PageEditing.Edit(NSRange(location: caret, length: 0), "", selection: cell)
            }
            line = nextLine
            next = NSMaxRange(nextLine) + 1
        }

        // After the last row: a new empty one, with the caret in its first cell
        let lastRow = string.substring(with: line)
        let indent = String(lastRow.prefix { $0 == " " || $0 == "\t" })
        let columns = max(1, lastRow.filter { $0 == "|" }.count - 1)
        let row = "\n" + indent + "|" + Array(repeating: "  |", count: columns).joined()
        let end = NSRange(location: NSMaxRange(line), length: 0)
        let caretInRow = NSMaxRange(line) + 1 + indent.utf16.count + 2
        return PageEditing.Edit(end, row, selection: NSRange(location: caretInRow, length: 0))
    }

    /// The cell after the next pipe at or after `location` on `line`, if that pipe isn't the row's last:
    /// its text, without the spaces around it, or a caret after the first space when it's empty.
    private static func cell(after location: Int, in line: NSRange, of string: NSString) -> NSRange? {
        let searchRange = NSRange(location: location, length: NSMaxRange(line) - location)
        let pipe = string.range(of: "|", range: searchRange)
        guard pipe.location != NSNotFound else { return nil }
        let start = NSMaxRange(pipe)
        let rest = NSRange(location: start, length: NSMaxRange(line) - start)
        let closing = string.range(of: "|", range: rest)
        guard closing.location != NSNotFound else { return nil }

        let content = string.substring(with: NSRange(location: start, length: closing.location - start))
        let leading = content.prefix { $0 == " " }.utf16.count
        let trimmed = content.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return NSRange(location: start + min(1, content.utf16.count), length: 0)
        }
        return NSRange(location: start + leading, length: trimmed.utf16.count)
    }

    private static func lineRange(at location: Int, in string: NSString) -> NSRange {
        let range = string.lineRange(for: NSRange(location: min(location, string.length), length: 0))
        let hasNewline = range.length > 0 && string.substring(with: range).hasSuffix("\n")
        return NSRange(location: range.location, length: range.length - (hasNewline ? 1 : 0))
    }
}
