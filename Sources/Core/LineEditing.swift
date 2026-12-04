import Foundation

/// Pure single-line transformations used by the editor's commands.
enum LineEditing {
    enum Continuation: Equatable {
        /// Start the next line with this prefix.
        case prefix(String)
        /// The current line is an empty bullet: clear it and stop the list.
        case endList
    }

    static func toggleDone(_ line: String) -> String {
        guard var parsed = BulletLine.parse(line) else { return line }
        switch parsed.bullet {
        case .task, .waiting: parsed.bullet = .done
        case .done: parsed.bullet = .task
        default: return line
        }
        return parsed.rendered
    }

    /// Marks an open task (or waiting entry) as migrated `>` once it has been copied forward;
    /// undoes it on a `>` line.
    static func toggleMigrated(_ line: String) -> String {
        guard var parsed = BulletLine.parse(line) else { return line }
        switch parsed.bullet {
        case .task where !parsed.isCancelled, .waiting: parsed.bullet = .migrated
        case .migrated: parsed.bullet = .task
        default: return line
        }
        return parsed.rendered
    }

    /// Sets the line's bullet; applying the bullet it already has removes it.
    static func setBullet(_ line: String, to bullet: Bullet) -> String {
        if var parsed = BulletLine.parse(line) {
            if parsed.bullet == bullet {
                return parsed.indent + parsed.text
            }
            parsed.bullet = bullet
            return parsed.rendered
        }
        let indent = String(line.prefix { $0 == " " || $0 == "\t" })
        let text = String(line.dropFirst(indent.count))
        return BulletLine(indent: indent, signifier: nil, bullet: bullet, text: text).rendered
    }

    static func toggleCancelled(_ line: String) -> String {
        guard var parsed = BulletLine.parse(line), parsed.bullet == .task else { return line }
        if parsed.isCancelled {
            parsed.text = String(parsed.text.dropFirst(2).dropLast(2))
        } else {
            parsed.text = "~~\(parsed.text)~~"
        }
        return parsed.rendered
    }

    static func toggleSignifier(_ line: String, _ signifier: Signifier) -> String {
        guard var parsed = BulletLine.parse(line) else { return line }
        parsed.signifier = parsed.signifier == signifier ? nil : signifier
        return parsed.rendered
    }

    /// A monthly-log calendar line: "01 Tue …" or "1 Tue …".
    static func isCalendarLine(_ line: String) -> Bool {
        line.range(of: #"^\d{1,2} (Mon|Tue|Wed|Thu|Fri|Sat|Sun)(\s|$)"#, options: .regularExpression) != nil
    }

    /// What to insert when Return is pressed at the end of `line`.
    static func continuation(after line: String) -> Continuation {
        // More entries for the same calendar day go on indented lines beneath it
        if isCalendarLine(line) { return .prefix("  ") }

        guard let parsed = BulletLine.parse(line) else {
            return .prefix(String(line.prefix { $0 == " " || $0 == "\t" }))
        }
        if parsed.text.isEmpty { return .endList }
        let next: Bullet = parsed.bullet.isClosedTask ? .task : parsed.bullet
        return .prefix("\(parsed.indent)\(next.symbol) ")
    }

    /// When a space is typed after `typedLine`, the full replacement for the line, if any.
    /// `.` → •, `-` → –, `o` → ○, `x` → ×, also after a signifier (`* .`). So do `[ ]` → • and `[x]` → ×.
    static func substitution(forTypedLine typedLine: String) -> String? {
        if let task = convertingCheckbox(typedLine), BulletLine.parse(task)?.text.isEmpty == true { return task }

        let indent = String(typedLine.prefix { $0 == " " || $0 == "\t" })
        var rest = Substring(typedLine.dropFirst(indent.count))
        var signifierPrefix = ""
        if rest.count == 3, let first = rest.first, Signifier(symbol: first) != nil,
           rest.dropFirst().first == " " {
            signifierPrefix = String(rest.prefix(2))
            rest = rest.dropFirst(2)
        }
        let map: [String: Bullet] = [".": .task, "-": .note, "o": .event, "x": .done]
        guard let bullet = map[String(rest)] else { return nil }
        return "\(indent)\(signifierPrefix)\(bullet.symbol) "
    }

    /// Turns pasted Markdown into BuJo bullets, keeping indentation: checkbox lines
    /// (`- [ ] task`, `[x] done`, `- [-] dropped`) become tasks, plain list items
    /// (`- item`, `* item`, `+ item`) become notes. Every other line is left as it is, and so is code.
    static func convertingMarkdownTasks(_ text: String) -> String {
        let lines = text.components(separatedBy: "\n")
        let codeLines = Set(CodeBlocks.find(in: text).flatMap(\.lines))
        return lines.enumerated()
            .map { index, line in codeLines.contains(index) ? line : convertingMarkdownLine(line) }
            .joined(separator: "\n")
    }

    private static func convertingMarkdownLine(_ line: String) -> String {
        if let task = convertingCheckbox(line) { return task }

        // Already a BuJo line ("* • priority", "> migrated"…); "- item" comes back as "– item"
        if let bullet = BulletLine.parse(line) { return bullet.rendered }

        // Any other list item ("* item", "+ item") is a note
        if let match = line.range(of: #"^[ \t]*[*+] "#, options: .regularExpression) {
            let indent = String(line[match].dropLast(2))
            return BulletLine(indent: indent, signifier: nil, bullet: .note, text: String(line[match.upperBound...])).rendered
        }
        return line
    }

    /// The task a Markdown checkbox stands for, with or without a list marker. A typed "-" is a "–" by then.
    static func convertingCheckbox(_ line: String) -> String? {
        // Groups: 1 indent, 2 checkbox state, 3 the task text (optional)
        let pattern = #"^([ \t]*)(?:[-–*+] )?\[([ xX-])\](?: (.*))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else {
            return nil
        }
        func group(_ index: Int) -> String {
            Range(match.range(at: index), in: line).map { String(line[$0]) } ?? ""
        }

        let indent = group(1)
        let text = group(3)
        switch group(2) {
        case "x", "X": return BulletLine(indent: indent, signifier: nil, bullet: .done, text: text).rendered
        case "-": return BulletLine(indent: indent, signifier: nil, bullet: .task, text: "~~\(text)~~").rendered
        default: return BulletLine(indent: indent, signifier: nil, bullet: .task, text: text).rendered
        }
    }

    static func indent(_ line: String) -> String { "  " + line }

    static func outdent(_ line: String) -> String {
        if line.hasPrefix("\t") { return String(line.dropFirst()) }
        if line.hasPrefix("  ") { return String(line.dropFirst(2)) }
        if line.hasPrefix(" ") { return String(line.dropFirst()) }
        return line
    }

    /// Marks an open task as scheduled, pointing at where it went.
    static func markScheduled(_ line: String, target: String) -> String {
        guard var parsed = BulletLine.parse(line), parsed.isOpenTask else { return line }
        parsed.bullet = .scheduled
        parsed.text += " → \(target)"
        return parsed.rendered
    }
}
