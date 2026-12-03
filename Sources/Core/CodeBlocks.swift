import Foundation

/// A Markdown code block: the lines between two ``` fences, fences included.
struct CodeBlock: Equatable {
    /// The language after the opening fence, lowercased ("rust"), or "" when there is none.
    let language: String
    /// Line indices, from the opening fence to the closing one.
    let lines: ClosedRange<Int>
    /// Where the block is in the text, without the line break after the closing fence.
    let range: NSRange
    /// Where the code between the fences is, with its last line break.
    let code: NSRange
}

/// Fenced code blocks. Only a closed block counts: a stray ``` must never turn the rest of a
/// page, and its tasks, into code.
enum CodeBlocks {
    /// A line that can open or close a block: three backticks or more, after any indent.
    private struct Fence {
        let indent: Substring
        let ticks: Int
        let info: String

        init?(_ line: String) {
            indent = line.prefix { $0 == " " || $0 == "\t" }
            let rest = line[indent.endIndex...]
            guard rest.hasPrefix("```") else { return nil }
            ticks = rest.prefix { $0 == "`" }.count
            info = rest.dropFirst(ticks).trimmingCharacters(in: .whitespaces)
            // "```code```" on one line is inline code
            if info.contains("`") { return nil }
        }

        /// "Rust,ignore" and "rust title=x" are both "rust".
        var language: String {
            info.prefix { $0 != " " && $0 != "," && $0 != "{" }.lowercased()
        }
    }

    static func find(in text: String) -> [CodeBlock] {
        // Most pages have no code
        guard text.contains("```") else { return [] }
        return scan(text.components(separatedBy: "\n")).blocks
    }

    /// The closed blocks, and whether a fence is left open after them.
    private static func scan(_ lines: [String]) -> (blocks: [CodeBlock], hasOpenFence: Bool) {
        var blocks: [CodeBlock] = []
        var open: (fence: Fence, line: Int, start: Int, codeStart: Int)?
        var location = 0

        for (index, line) in lines.enumerated() {
            let length = line.utf16.count
            defer { location += length + 1 }
            guard let fence = Fence(line) else { continue }

            guard let opening = open else {
                open = (fence, index, location, location + length + 1)
                continue
            }
            // The closing fence is at least as long as the opening one, with nothing after it
            guard fence.info.isEmpty, fence.ticks >= opening.fence.ticks else { continue }
            blocks.append(CodeBlock(
                language: opening.fence.language,
                lines: opening.line...index,
                range: NSRange(location: opening.start, length: location + length - opening.start),
                code: NSRange(location: opening.codeStart, length: location - opening.codeStart)))
            open = nil
        }
        return (blocks, open != nil)
    }

    /// The same lines with every line of a block replaced by a bare fence, indented like the block.
    /// Code can look like tasks, headings or mentions; read these lines to find the real ones.
    static func masked(_ lines: [String]) -> [String] {
        guard lines.contains(where: { $0.contains("```") }) else { return lines }
        var masked = lines
        for block in scan(lines).blocks {
            let fence = (Fence(lines[block.lines.lowerBound])?.indent ?? "") + "```"
            for index in block.lines { masked[index] = String(fence) }
        }
        return masked
    }

    /// `text` with its code blocks masked.
    static func masked(_ text: String) -> String {
        guard text.contains("```") else { return text }
        return masked(text.components(separatedBy: "\n")).joined(separator: "\n")
    }

    /// Every fence line in order. Blocks can only start, end or pair up differently when this changes.
    static func fences(in text: String) -> [String] {
        guard text.contains("```") else { return [] }
        return text.components(separatedBy: "\n").filter { Fence($0) != nil }
    }

    /// The closing fence for the fence line `line`.
    static func closingFence(for line: String) -> String {
        guard let fence = Fence(line) else { return "```" }
        return fence.indent + String(repeating: "`", count: fence.ticks)
    }

    /// Whether the fence on this line was just typed and still needs its closing one: the page's
    /// other fences pair up without it, and it isn't inside one of their blocks.
    static func needsClosingFence(line index: Int, in lines: [String]) -> Bool {
        guard Fence(lines[index]) != nil else { return false }
        var others = lines
        others[index] = ""
        let result = scan(others)
        return !result.hasOpenFence && !result.blocks.contains { $0.lines.contains(index) }
    }
}
