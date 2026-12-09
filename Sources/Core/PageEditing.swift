import Foundation

/// What typing and commands do to a page's text, as edits for a text view to make.
/// Positions are UTF-16, like a text view's. nil means: nothing special, type as usual.
enum PageEditing {
    struct Edit: Equatable {
        let range: NSRange
        let text: String
        /// The caret or selection afterwards.
        let selection: NSRange

        init(_ range: NSRange, _ text: String, selection: NSRange? = nil) {
            self.range = range
            self.text = text
            self.selection = selection ?? NSRange(location: range.location + text.utf16.count, length: 0)
        }
    }

    /// Return: continues a list, ends it on an empty bullet, or closes a new code block.
    static func newline(in text: String, at caret: Int) -> Edit? {
        let string = text as NSString
        let line = lineRange(at: caret, in: string)
        let lineText = string.substring(with: line)
        let here = NSRange(location: caret, length: 0)
        let indent = String(lineText.prefix { $0 == " " || $0 == "\t" })

        if caret == NSMaxRange(line), lineText.contains("```") {
            let index = string.substring(to: line.location).components(separatedBy: "\n").count - 1
            if CodeBlocks.needsClosingFence(line: index, in: text.components(separatedBy: "\n")) {
                let opening = "\n" + indent
                return Edit(here, opening + "\n" + CodeBlocks.closingFence(for: lineText),
                            selection: NSRange(location: caret + opening.utf16.count, length: 0))
            }
        }
        if isCode(at: caret, in: text) {
            let before = string.substring(with: NSRange(location: line.location, length: caret - line.location))
            return Edit(here, "\n" + before.prefix { $0 == " " || $0 == "\t" })
        }
        // With the caret before the bullet's text, just open a line above
        if let bullet = BulletLine.parse(lineText), !bullet.text.isEmpty,
           caret - line.location < line.length - bullet.text.utf16.count { return nil }

        switch LineEditing.continuation(after: lineText) {
        case .endList: return Edit(line, indent)
        case .prefix(let prefix): return prefix.isEmpty ? nil : Edit(here, "\n" + prefix)
        }
    }

    /// Space: turns ".", "-", "o", "x" or a "[ ]" at the start of a line into a bullet.
    static func space(in text: String, at caret: Int) -> Edit? {
        let string = text as NSString
        let start = lineRange(at: caret, in: string).location
        let typed = NSRange(location: start, length: caret - start)
        guard let bullet = LineEditing.substitution(forTypedLine: string.substring(with: typed)),
              !isCode(at: caret, in: text) else { return nil }
        return Edit(typed, bullet)
    }

    /// Backspace: right after an empty bullet, removes the whole bullet; after a Tab, both its spaces.
    static func backspace(in text: String, at caret: Int) -> Edit? {
        let string = text as NSString
        let line = lineRange(at: caret, in: string)
        let lineText = string.substring(with: line)

        let before = string.substring(with: NSRange(location: line.location, length: caret - line.location))
        // After a bullet Tab indents the line instead, so spaces there were typed one by one
        if before.hasSuffix("  "), BulletLine.parse(before) == nil || isCode(at: caret, in: text) {
            return Edit(NSRange(location: caret - 2, length: 2), "")
        }
        guard caret == NSMaxRange(line), lineText.hasSuffix(" "), let bullet = BulletLine.parse(lineText),
              bullet.text.isEmpty, !isCode(at: caret, in: text) else { return nil }
        return Edit(line, bullet.indent)
    }

    /// Changes every selected line. Lines of code are left alone unless `includingCode` is set.
    static func transformLines(of text: String, selection: NSRange, includingCode: Bool = false,
                               _ transform: (String) -> String) -> Edit? {
        let string = text as NSString
        var lines = string.lineRange(for: selection)
        if string.substring(with: lines).hasSuffix("\n") { lines.length -= 1 }
        let original = string.substring(with: lines)

        let code = includingCode ? [] : CodeBlocks.find(in: text)
        var location = lines.location
        let updated = original.components(separatedBy: "\n").map { line -> String in
            defer { location += line.utf16.count + 1 }
            return code.contains { NSLocationInRange(location, $0.range) } ? line : transform(line)
        }.joined(separator: "\n")
        guard updated != original else { return nil }

        let length = updated.utf16.count
        if selection.length > 0 {
            return Edit(lines, updated, selection: NSRange(location: lines.location, length: length))
        }
        // The caret keeps its distance from the end of the line
        let caret = max(lines.location, lines.location + length - (NSMaxRange(lines) - selection.location))
        return Edit(lines, updated, selection: NSRange(location: caret, length: 0))
    }

    enum Direction { case up, down }

    /// A section swapped with its sibling: the lower lines come first, then the blank lines that
    /// were between them, then the upper lines.
    struct SectionMove {
        var edit: Edit
        /// UTF-16 offsets where the upper lines, the blank lines between and the lower lines start,
        /// and where the lower lines end (past their line break)
        let topStart, gapStart, bottomStart, end: Int

        /// Where a position in the text before the move is afterwards.
        func position(_ location: Int) -> Int {
            let (top, gap, bottom) = (gapStart - topStart, bottomStart - gapStart, end - bottomStart)
            switch location {
            case topStart..<gapStart: return location + bottom + gap
            case gapStart..<bottomStart: return location - top + bottom
            case bottomStart..<end: return location - top - gap
            default: return location
            }
        }
    }

    /// ⌥↑ ⌥↓: swaps the selected item, with everything nested under it, with its sibling above or
    /// below. Blank lines between the two stay where they are. nil where there's no sibling to pass:
    /// headings are never moved, nor passed.
    static func moveSection(_ direction: Direction, in text: String, selection: NSRange) -> SectionMove? {
        let lines = text.components(separatedBy: "\n")
        let string = text as NSString
        func lineIndex(at location: Int) -> Int {
            string.substring(to: location).components(separatedBy: "\n").count - 1
        }
        func isHeading(_ line: String) -> Bool { headingLevel(of: line) != nil }

        // The selected lines and everything nested under them, all at or below the first line's
        // level, and none of them a heading
        let first = lineIndex(at: selection.location)
        let last = selection.length > 0 ? lineIndex(at: NSMaxRange(selection) - 1) : first
        guard !isBlank(lines[first]) else { return nil }
        let level = indentWidth(of: lines[first])
        let selected = first...last
        guard selected.allSatisfy({ isBlank(lines[$0]) || (indentWidth(of: lines[$0]) >= level && !isHeading(lines[$0])) })
        else { return nil }
        let end = selected.map { $0 + Outline.childCount(of: $0, in: lines) }.max()! + 1
        let section = first..<end

        // The sibling's lines, and the blank lines between it and the section
        let sibling: Range<Int>
        let gap: Range<Int>
        switch direction {
        case .up:
            guard let start = lines[..<first].lastIndex(where: { !isBlank($0) && (indentWidth(of: $0) <= level || isHeading($0)) }),
                  !isHeading(lines[start]), indentWidth(of: lines[start]) == level else { return nil }
            sibling = start..<(start + 1 + Outline.childCount(of: start, in: lines))
            gap = sibling.upperBound..<first
        case .down:
            guard let start = lines[end...].firstIndex(where: { !isBlank($0) }),
                  !isHeading(lines[start]), indentWidth(of: lines[start]) == level else { return nil }
            sibling = start..<(start + 1 + Outline.childCount(of: start, in: lines))
            gap = end..<start
        }

        let (top, bottom) = direction == .up ? (sibling, section) : (section, sibling)
        let reordered = Array(lines[bottom]) + Array(lines[gap]) + Array(lines[top])

        // UTF-16 offset where each line starts
        var starts = [0]
        for line in lines { starts.append(starts.last! + line.utf16.count + 1) }

        // The last line break stays out of the edit: the page's last line may not have one
        let range = NSRange(location: starts[top.lowerBound],
                            length: starts[bottom.upperBound] - 1 - starts[top.lowerBound])
        let text = reordered.joined(separator: "\n")
        var move = SectionMove(edit: Edit(range, text), topStart: starts[top.lowerBound], gapStart: starts[gap.lowerBound],
                               bottomStart: starts[bottom.lowerBound], end: starts[bottom.upperBound])

        // The selection goes with the section's lines
        move.edit = Edit(range, text, selection: NSRange(location: move.position(selection.location),
                                                         length: selection.length))
        return move
    }

    /// The bullet of the line containing `location`, and where its symbol is.
    static func bullet(onLineAt location: Int, in text: String) -> (index: Int, bullet: Bullet)? {
        let string = text as NSString
        let line = lineRange(at: location, in: string)
        guard let entry = BulletLine.parse(string.substring(with: line)), !isCode(at: location, in: text) else { return nil }
        return (line.location + entry.indent.utf16.count + (entry.signifier == nil ? 0 : 2), entry.bullet)
    }

    /// The part of `new` that isn't in `old`; empty where text was only removed.
    static func changedRange(from old: String, to new: String) -> NSRange {
        let (old, new) = (Array(old.utf16), Array(new.utf16))
        let start = zip(old, new).prefix { $0 == $1 }.count
        let end = zip(old[start...].reversed(), new[start...].reversed()).prefix { $0 == $1 }.count
        return NSRange(location: start, length: new.count - start - end)
    }

    static func isCode(at location: Int, in text: String) -> Bool {
        CodeBlocks.find(in: text).contains { $0.range.location <= location && location <= NSMaxRange($0.range) }
    }

    /// The line containing `location`, without its line break.
    private static func lineRange(at location: Int, in string: NSString) -> NSRange {
        var range = string.lineRange(for: NSRange(location: location, length: 0))
        if string.substring(with: range).hasSuffix("\n") { range.length -= 1 }
        return range
    }
}
