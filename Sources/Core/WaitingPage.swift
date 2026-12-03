import Foundation

/// The Waiting list written out as a page: a heading per person with their open
/// waiting entries under it, so it reads like any other page in the journal.
struct WaitingPage: Equatable {
    /// The page's Markdown.
    let text: String
    /// Where each entry line came from, by its line index in `text`.
    let entries: [Int: SearchHit]

    init(groups: [WaitingGroup]) {
        var lines = ["# Waiting", ""]
        var entries: [Int: SearchHit] = [:]

        if groups.isEmpty {
            lines.append("Nothing to wait for. Mark an entry with ~ (⌘4) when it's in someone else's hands.")
        }

        for (index, group) in groups.enumerated() {
            // A blank line between one person's entries and the next heading
            if index > 0 { lines.append("") }
            lines.append(group.person.map { "## " + Mentions.written($0) } ?? "## No one mentioned")
            lines.append("")

            for hit in group.entries {
                entries[lines.count] = hit
                // The source page's nesting means nothing here
                lines.append(hit.line.trimmingCharacters(in: .whitespaces))
            }
        }

        self.text = lines.joined(separator: "\n") + "\n"
        self.entries = entries
    }
}
