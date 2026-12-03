import Foundation

/// Lines gathered from across the journal, written out as a page so they read like any
/// other page: a title, then a heading per group with the lines under it. Used for the
/// Waiting list and for search results (a person's mentions included).
struct ListingPage: Equatable {
    /// The page's Markdown.
    let text: String
    /// Where each listed line came from, by its line index in `text`.
    let entries: [Int: SearchHit]

    init(title: String, sections: [(heading: String, hits: [SearchHit])], emptyMessage: String) {
        var lines = ["# " + title, ""]
        var entries: [Int: SearchHit] = [:]

        if sections.isEmpty { lines.append(emptyMessage) }

        for (index, section) in sections.enumerated() {
            // A blank line between one group's lines and the next heading
            if index > 0 { lines.append("") }
            lines.append("## " + section.heading)
            lines.append("")

            for hit in section.hits {
                entries[lines.count] = hit
                lines.append(ListingPage.listed(hit.line))
            }
        }

        self.text = lines.joined(separator: "\n") + "\n"
        self.entries = entries
    }

    /// Open waiting entries, a heading per person.
    static func waiting(_ groups: [WaitingGroup]) -> ListingPage {
        #if os(macOS)
        let shortcut = " (⌘4)"
        #else
        let shortcut = ""
        #endif
        return ListingPage(
            title: "Waiting",
            sections: groups.map { (heading: $0.person.map(Mentions.written) ?? "No one mentioned", hits: $0.entries) },
            emptyMessage: "Nothing to wait for. Mark an entry with ~\(shortcut) when it's in someone else's hands.")
    }

    /// Search results, a heading per page in the order the pages were searched.
    /// A search for "@Name" is titled with the person; any other with the words searched.
    static func search(_ query: String, hits: [SearchHit]) -> ListingPage {
        let needle = query.trimmingCharacters(in: .whitespaces)
        let title = Mentions.person(inQuery: needle).map(Mentions.written) ?? "Search: \(needle)"

        // Consecutive hits on the same page share its heading
        var sections: [(heading: String, hits: [SearchHit])] = []
        var lastPage: Page?
        for hit in hits {
            if hit.page == lastPage {
                sections[sections.count - 1].hits.append(hit)
            } else {
                sections.append((heading: hit.page.title, hits: [hit]))
                lastPage = hit.page
            }
        }

        return ListingPage(title: title, sections: sections, emptyMessage: "No matches.")
    }

    /// A line as listed: without the indent it had on its page, and a heading without its
    /// hashes, so it doesn't break this page's own outline.
    private static func listed(_ line: String) -> String {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let hashes = trimmed.prefix { $0 == "#" }.count
        guard hashes > 0, trimmed.dropFirst(hashes).first == " " else { return trimmed }
        return String(trimmed.dropFirst(hashes + 1))
    }
}
