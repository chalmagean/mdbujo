import Foundation

/// Combines two versions of a page, line by line, without losing what either one added.
enum LineMerge {
    /// Both sides' changes since `base`. Lines changed differently on each side are kept from both.
    static func merge(base: String, mine: String, theirs: String) -> String {
        if mine == theirs || theirs == base { return mine }
        if mine == base { return theirs }
        return merge(base: lines(base), mine: lines(mine), theirs: lines(theirs)).joined(separator: "\n")
    }

    /// Everything on either side, for when the version they both came from isn't known.
    static func union(_ mine: String, _ theirs: String) -> String {
        if mine == theirs { return mine }
        let (mine, theirs) = (lines(mine), lines(theirs))
        let matches = matches(from: mine, to: theirs)
        let common = mine.indices.filter { matches[$0] != nil }.map { mine[$0] }
        return merge(base: common, mine: mine, theirs: theirs).joined(separator: "\n")
    }

    /// Where a (UTF-16) position in `old` ends up in `new`: in the same line, if it's still there,
    /// or as far below the closest earlier line that is.
    static func position(_ position: Int, from old: String, to new: String) -> Int {
        let (oldLines, newLines) = (lines(old), lines(new))

        // The line the position is in, and how far into it
        var line = 0
        var column = position
        while line < oldLines.count - 1, column > oldLines[line].utf16.count {
            column -= oldLines[line].utf16.count + 1
            line += 1
        }

        let matches = matches(from: oldLines, to: newLines)
        let anchor = (0...line).last { matches[$0] != nil }
        let target = min(anchor.map { matches[$0]! + line - $0 } ?? line, newLines.count - 1)
        let start = newLines[..<target].reduce(0) { $0 + $1.utf16.count + 1 }
        return start + min(column, newLines[target].utf16.count)
    }

    // MARK: - Helpers

    private static func lines(_ text: String) -> [String] { text.components(separatedBy: "\n") }

    private static func merge(base: [String], mine: [String], theirs: [String]) -> [String] {
        let mine = Changes(from: base, to: mine)
        let theirs = Changes(from: base, to: theirs)
        var result: [String] = []
        for index in 0...base.count {
            result += combine(mine.insertedBefore[index], theirs.insertedBefore[index])
            guard index < base.count else { break }
            if mine.keeps[index] && theirs.keeps[index] {
                result.append(base[index])
            } else {
                result += combine(mine.replacing[index], theirs.replacing[index])
            }
        }
        return result
    }

    /// Lines both sides put in the same place: mine, then theirs, without repeating shared entries.
    private static func combine(_ mine: [String], _ theirs: [String]) -> [String] {
        if mine == theirs || theirs.isEmpty { return mine }
        if mine.isEmpty { return theirs }
        // Dropping a repeated line could break up a code block
        if (mine + theirs).contains(where: { $0.contains("```") }) { return mine + theirs }

        var result = mine
        var unmatched = Array(mine.indices)
        for line in theirs {
            let match = unmatched.firstIndex { result[$0] == line }
                ?? unmatched.firstIndex { isSameTask(result[$0], line) }
            guard let match else {
                result.append(line)
                continue
            }
            let index = unmatched.remove(at: match)
            // Done on one device and still open on the other: it's done
            if BulletLine.parse(result[index])?.isPending == true { result[index] = line }
        }
        return result
    }

    private static func isSameTask(_ a: String, _ b: String) -> Bool {
        guard let a = BulletLine.parse(a), let b = BulletLine.parse(b) else { return false }
        return !a.text.isEmpty && a.text == b.text && a.indent == b.indent
            && [a, b].allSatisfy { $0.bullet != .event && $0.bullet != .note }
    }

    /// For each line of `old`, the line of `new` it became, or nil if it's gone.
    private static func matches(from old: [String], to new: [String]) -> [Int?] {
        // Lines repeat (blank ones mostly): matching the shared start first keeps it lined up
        let start = zip(old, new).prefix { $0 == $1 }.count
        var removed = Set<Int>()
        var inserted = Set<Int>()
        for change in Array(new[start...]).difference(from: Array(old[start...])) {
            switch change {
            case .remove(let offset, _, _): removed.insert(start + offset)
            case .insert(let offset, _, _): inserted.insert(start + offset)
            }
        }
        var kept = new.indices.filter { !inserted.contains($0) }.makeIterator()
        return old.indices.map { removed.contains($0) ? nil : kept.next() }
    }

    /// What one side did to the base's lines.
    private struct Changes {
        var keeps: [Bool]
        /// New lines that took the place of a base line.
        var replacing: [[String]]
        /// New lines added before a base line (or, last, at the end).
        var insertedBefore: [[String]]

        init(from base: [String], to new: [String]) {
            let matches = LineMerge.matches(from: base, to: new)
            keeps = matches.map { $0 != nil }
            replacing = Array(repeating: [], count: base.count)
            insertedBefore = Array(repeating: [], count: base.count + 1)

            var nextNew = 0
            var firstRemoved = 0
            for index in 0...base.count where index == base.count || keeps[index] {
                let end = index == base.count ? new.count : matches[index]!
                for (offset, line) in new[nextNew..<end].enumerated() {
                    if firstRemoved == index {
                        insertedBefore[index].append(line)
                    } else {
                        // Line for line; any extra go with the last one replaced
                        replacing[min(firstRemoved + offset, index - 1)].append(line)
                    }
                }
                nextNew = end + 1
                firstRemoved = index + 1
            }
        }
    }
}
