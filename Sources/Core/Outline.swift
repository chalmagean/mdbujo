import Foundation

/// The nesting structure of a page: which lines belong under which item.
enum Outline {
    /// How many lines after `lines[index]` are nested under it: lines indented deeper,
    /// up to the first blank line.
    static func childCount(of index: Int, in lines: [String]) -> Int {
        let parentWidth = indentWidth(of: lines[index])
        var count = 0
        for line in lines[(index + 1)...] {
            guard !isBlank(line), indentWidth(of: line) > parentWidth else { break }
            count += 1
        }
        return count
    }
}
