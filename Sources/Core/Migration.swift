import Foundation

/// Moving open tasks between pages, as text-in / text-out transformations.
enum Migration {
    /// Finds every open task and waiting entry, marks it (and its pending children) as migrated
    /// `>`, and returns copies to carry forward. A task's children travel with it, minus closed subtasks.
    static func extractOpenTasks(from text: String) -> (updated: String, carried: [String]) {
        var lines = text.components(separatedBy: "\n")
        // Code is carried along with its task, but never read as entries
        let entries = CodeBlocks.masked(lines)
        var carried: [String] = []
        var index = 0

        while index < lines.count {
            guard let task = BulletLine.parse(entries[index]), task.isPending else {
                index += 1
                continue
            }
            let baseWidth = indentWidth(of: lines[index])
            let end = index + 1 + Outline.childCount(of: index, in: entries)

            // The task itself, carried with no indentation
            var copy = task
            copy.indent = ""
            carried.append(copy.rendered)

            // Its children: skip closed tasks (and whatever is nested under them), and the blank
            // lines between children
            var skipDeeperThan: Int?
            for childIndex in (index + 1)..<end where !isBlank(entries[childIndex]) {
                let width = indentWidth(of: entries[childIndex])
                if let limit = skipDeeperThan {
                    if width > limit { continue }
                    skipDeeperThan = nil
                }
                let child = BulletLine.parse(entries[childIndex])
                if let child, child.bullet.isClosedTask || child.isCancelled {
                    skipDeeperThan = width
                    continue
                }
                carried.append(dropIndent(lines[childIndex], width: baseWidth))
                if let child, child.isPending {
                    lines[childIndex] = markedMigrated(child)
                }
            }

            lines[index] = markedMigrated(task)
            index = end
        }
        return (lines.joined(separator: "\n"), carried)
    }

    /// How many open tasks (`•`, not cancelled) a page has, at any depth. Waiting entries (`~`)
    /// aren't counted: they're in someone else's hands.
    static func openTaskCount(in text: String) -> Int {
        CodeBlocks.masked(text.components(separatedBy: "\n")).count { BulletLine.parse($0)?.isOpenTask == true }
    }

    /// How many open tasks sit in one section of a page: from `heading` to the next heading.
    /// None when the page has no such heading.
    static func openTaskCount(in text: String, underHeading heading: String) -> Int {
        let lines = CodeBlocks.masked(text.components(separatedBy: "\n"))
        guard let start = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == heading }) else { return 0 }
        let section = lines[(start + 1)...].prefix { !$0.hasPrefix("#") }
        return section.count { BulletLine.parse($0)?.isOpenTask == true }
    }

    /// Inserts lines at the top of a section: under `heading` (added at the end if missing),
    /// or, with no heading given, right after the page's `# ` title (or at the very top).
    static func insert(_ newLines: [String], into text: String, underHeading heading: String? = nil) -> String {
        guard !newLines.isEmpty else { return text }
        var lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }

        let headingIndex: Int?
        if let heading {
            headingIndex = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == heading }
        } else if let first = lines.firstIndex(where: { !isBlank($0) }), lines[first].hasPrefix("# ") {
            headingIndex = first
        } else {
            headingIndex = nil
        }

        var result: [String]
        if let headingIndex {
            let body = Array(lines[(headingIndex + 1)...].drop(while: isBlank))
            result = Array(lines[...headingIndex]) + [""] + newLines + body
        } else if let heading {
            let base = trimmingTrailingBlanks(lines)
            result = base + (base.isEmpty ? [] : [""]) + [heading, ""] + newLines
        } else {
            result = newLines + lines
        }
        return result.joined(separator: "\n") + "\n"
    }

    /// Appends lines to the end of a page.
    static func append(_ newLines: [String], to text: String) -> String {
        guard !newLines.isEmpty else { return text }
        let joined = newLines.joined(separator: "\n") + "\n"
        if text.isEmpty || text.hasSuffix("\n") { return text + joined }
        return text + "\n" + joined
    }

    // MARK: - Helpers

    private static func markedMigrated(_ line: BulletLine) -> String {
        var line = line
        line.bullet = .migrated
        return line.rendered
    }

    /// Removes up to `width` columns of leading whitespace.
    private static func dropIndent(_ line: String, width: Int) -> String {
        var removed = 0
        var rest = Substring(line)
        while removed < width, let first = rest.first, first == " " || first == "\t" {
            removed += first == "\t" ? 2 : 1
            rest = rest.dropFirst()
        }
        return String(rest)
    }
}

func isBlank(_ line: String) -> Bool {
    line.allSatisfy { $0 == " " || $0 == "\t" }
}

func trimmingTrailingBlanks(_ lines: [String]) -> [String] {
    var lines = lines
    while let last = lines.last, isBlank(last) { lines.removeLast() }
    return lines
}
