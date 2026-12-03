import Foundation

/// The future log: one `## Month Year` section per month, holding things planned ahead.
enum FutureLog {
    /// Takes a month's entries out for its monthly log: open tasks and waiting entries are
    /// carried and marked migrated; events and notes are copied as they are.
    static func extract(month: YearMonth, from text: String) -> (updated: String, carried: [String]) {
        var lines = text.components(separatedBy: "\n")
        guard let range = sectionRange(of: month, in: lines) else { return (text, []) }
        let entries = CodeBlocks.masked(lines)

        var carried: [String] = []
        for index in range {
            guard var entry = BulletLine.parse(entries[index]) else { continue }
            if entry.isPending {
                carried.append(lines[index].trimmingCharacters(in: .whitespaces))
                entry.bullet = .migrated
                lines[index] = entry.rendered
            } else if entry.bullet == .event || entry.bullet == .note {
                carried.append(lines[index].trimmingCharacters(in: .whitespaces))
            }
        }
        return (lines.joined(separator: "\n"), carried)
    }

    /// Adds entries to the end of a month's section, creating the section in date order if needed.
    static func add(_ newLines: [String], month: YearMonth, to text: String) -> String {
        var lines = text.isEmpty ? [Templates.futureLogTitle, ""] : text.components(separatedBy: "\n")
        let heading = "## \(month.title)"

        if let range = sectionRange(of: month, in: lines) {
            let headingIndex = range.lowerBound - 1
            let content = trimmingTrailingBlanks(Array(lines[range].drop(while: isBlank)))
            let section = [heading, ""] + content + newLines + [""]
            lines.replaceSubrange(headingIndex..<range.upperBound, with: section)
            return lines.joined(separator: "\n")
        }

        // Place a new section before the first later month, or at the end
        let laterIndex = lines.firstIndex { line in
            guard line.hasPrefix("## "), let other = YearMonth(title: String(line.dropFirst(3))) else { return false }
            return other > month
        }
        if let laterIndex {
            lines.insert(contentsOf: [heading, ""] + newLines + [""], at: laterIndex)
            return lines.joined(separator: "\n")
        }
        let base = trimmingTrailingBlanks(lines)
        return (base + ["", heading, ""] + newLines).joined(separator: "\n") + "\n"
    }

    /// The line indices of a month's section, after its heading and before the next heading.
    private static func sectionRange(of month: YearMonth, in lines: [String]) -> Range<Int>? {
        let lines = CodeBlocks.masked(lines)   // a "# comment" in code isn't a heading
        let heading = "## \(month.title)"
        guard let headingIndex = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == heading })
        else { return nil }
        let start = headingIndex + 1
        let end = lines[start...].firstIndex { $0.hasPrefix("#") } ?? lines.count
        return start..<end
    }
}
