import Foundation

/// The nesting structure of a page: which lines belong under which item.
enum Outline {
    /// How many lines after `lines[index]` are nested under it: lines indented deeper,
    /// and any blank lines between them. Blank lines after the last one aren't counted, and a
    /// heading ends the nesting.
    static func childCount(of index: Int, in lines: [String]) -> Int {
        let parentWidth = indentWidth(of: lines[index])
        var count = 0
        for (offset, line) in lines[(index + 1)...].enumerated() where !isBlank(line) {
            guard indentWidth(of: line) > parentWidth, headingLevel(of: line) == nil else { break }
            count = offset + 1
        }
        return count
    }
}
