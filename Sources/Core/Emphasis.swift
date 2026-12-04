import Foundation

/// Markdown emphasis within a line: `**bold**`, and `*italic*` or `_italic_`.
enum Emphasis {
    case bold, italic

    var marker: String { self == .bold ? "**" : "*" }

    private static let boldPattern = try! NSRegularExpression(
        pattern: #"(\*\*(?=\S).+?(?<=\S)\*\*)(?!\*)"#)
    /// Italic text may hold bold text, or be all there is in it. Inside a word the markers are
    /// just characters: 600*400*18, some_file_name.
    private static let italicPattern = try! NSRegularExpression(
        pattern: #"(?<![*\w])(?:\*\*)?(\*(?=\S)(?:[^*\n]|\*\*[^*\n]+\*\*)+(?<=\S)\*|_(?=[^\s_])[^_\n]+(?<=\S)_)(?=(?:\*\*)?(?![*\w]))"#)

    /// Every part of `line` with this emphasis, markers included.
    func spans(in line: String) -> [NSRange] {
        let pattern = self == .bold ? Self.boldPattern : Self.italicPattern
        return pattern.matches(in: line, range: NSRange(location: 0, length: line.utf16.count)).map { $0.range(at: 1) }
    }
}

extension PageEditing {
    /// Bold or italic: adds the markers around the selected text of each line, or removes them if
    /// it's all emphasised already. Without a selection it's the word at the caret, or what's typed next.
    static func toggle(_ emphasis: Emphasis, in text: String, selection: NSRange) -> Edit? {
        let string = text as NSString
        let marker = emphasis.marker.utf16.count
        if selection.length == 0 {
            if isCode(at: selection.location, in: text) { return nil }
            if let edit = toggleTyping(emphasis, in: string, at: selection.location) { return edit }
        }

        let parts = selectedParts(of: text, selection: selection, emphasis: emphasis)
        guard let first = parts.first, let last = parts.last else {
            guard selection.length == 0 else { return nil }
            return Edit(selection, emphasis.marker + emphasis.marker,
                        selection: NSRange(location: selection.location + marker, length: 0))
        }

        let removing = parts.allSatisfy { $0.enclosing != nil }
        let whole = NSUnionRange(first.range, last.range)
        var result = ""
        var copied = whole.location
        var newStart = 0, newEnd = 0
        for (index, part) in parts.enumerated() {
            result += string.substring(with: NSRange(location: copied, length: part.range.location - copied))
            copied = NSMaxRange(part.range)

            // The part without its markers, and where the selection falls in that
            let plain = NSMutableString(string: string.substring(with: part.range))
            var start = part.selected.location - part.range.location
            var end = NSMaxRange(part.selected) - part.range.location
            for span in part.spans.reversed() {
                for location in [NSMaxRange(span) - marker, span.location].map({ $0 - part.range.location }) {
                    plain.deleteCharacters(in: NSRange(location: location, length: marker))
                    start -= min(marker, max(0, start - location))
                    end -= min(marker, max(0, end - location))
                }
            }
            if !removing {
                // All of what's now emphasised gets selected, but a caret stays where it is
                if selection.length > 0 { (start, end) = (0, plain.length) }
                plain.insert(emphasis.marker, at: plain.length)
                plain.insert(emphasis.marker, at: 0)
                start += marker
                end += marker
            }
            if index == 0 { newStart = whole.location + result.utf16.count + start }
            newEnd = whole.location + result.utf16.count + end
            result += plain as String
        }
        return Edit(whole, result, selection: NSRange(location: newStart, length: newEnd - newStart))
    }

    /// With the caret between two empty markers, removes or adds one; at the end of emphasised text,
    /// steps out of it.
    private static func toggleTyping(_ emphasis: Emphasis, in string: NSString, at caret: Int) -> Edit? {
        let marker = emphasis.marker.utf16.count
        let before = (string.substring(to: caret) as String).reversed().prefix { $0 == "*" }.count
        let after = (string.substring(from: caret) as String).prefix { $0 == "*" }.count

        if before > 0, before == after {
            // One star is italic, two are bold, three are both
            let isOn = emphasis == .bold ? before >= 2 : before % 2 == 1
            if isOn {
                return Edit(NSRange(location: caret - marker, length: marker * 2), "")
            }
            return Edit(NSRange(location: caret, length: 0), emphasis.marker + emphasis.marker,
                        selection: NSRange(location: caret + marker, length: 0))
        }

        let line = string.lineRange(for: NSRange(location: caret, length: 0))
        let endsHere = emphasis.spans(in: string.substring(with: line)).contains {
            line.location + NSMaxRange($0) - marker == caret
        }
        return endsHere ? Edit(NSRange(location: caret, length: 0), "",
                               selection: NSRange(location: caret + marker, length: 0)) : nil
    }

    /// The text to emphasise on one line.
    private struct Part {
        /// What changes: the selected text, with the whole of any word or emphasis it's partly in.
        let range: NSRange
        let selected: NSRange
        /// The emphasis already in `range`, and the one holding all the selected text.
        let spans: [NSRange]
        let enclosing: NSRange?
    }

    private static func selectedParts(of text: String, selection: NSRange, emphasis: Emphasis) -> [Part] {
        let string = text as NSString
        let code = CodeBlocks.find(in: text)
        var parts: [Part] = []
        string.enumerateSubstrings(in: string.lineRange(for: selection), options: .byLines) { line, lineRange, _, _ in
            guard let line, !code.contains(where: { NSLocationInRange(lineRange.location, $0.range) }) else { return }
            func absolute(_ range: NSRange) -> NSRange {
                NSRange(location: lineRange.location + range.location, length: range.length)
            }

            // The selected text of this line, without the spaces around it
            var start = max(selection.location, lineRange.location + contentStart(of: line))
            var end = min(NSMaxRange(selection), NSMaxRange(lineRange))
            guard start <= end else { return }
            func isSpace(_ index: Int) -> Bool { [0x20, 0x09].contains(string.character(at: index)) }
            while start < end, isSpace(start) { start += 1 }
            while start < end, isSpace(end - 1) { end -= 1 }
            let selected = NSRange(location: start, length: end - start)
            guard selected.length > 0 || selection.length == 0 else { return }

            func touches(_ range: NSRange) -> Bool {
                selected.length == 0 ? range.location <= start && start <= NSMaxRange(range)
                                     : NSIntersectionRange(range, selected).length > 0
            }
            let spans = emphasis.spans(in: line).map(absolute).filter(touches)
            if let enclosing = spans.first(where: { $0.location <= start && end <= NSMaxRange($0) }) {
                parts.append(Part(range: enclosing, selected: selected, spans: [enclosing], enclosing: enclosing))
                return
            }

            var range = selected
            spans.forEach { range = NSUnionRange(range, $0) }
            string.enumerateSubstrings(in: lineRange, options: [.byWords, .substringNotRequired]) { _, word, _, _ in
                if touches(word) { range = NSUnionRange(range, word) }
            }
            guard range.length > 0 else { return }
            parts.append(Part(range: range, selected: selected, spans: spans, enclosing: nil))
        }
        return parts
    }

    /// Where a line's own text starts: after its bullet, heading marker or calendar day.
    private static func contentStart(of line: String) -> Int {
        if let bullet = BulletLine.parse(line) { return line.utf16.count - bullet.text.utf16.count }
        let prefix = #"^[ \t]*(#{1,6} +|\d{1,2} (Mon|Tue|Wed|Thu|Fri|Sat|Sun)( +|$)|\d{1,9}[.)] +|>(?! ))?"#
        return line.range(of: prefix, options: .regularExpression).map { line[$0].utf16.count } ?? 0
    }
}
