import Foundation

/// Applies an edit to text with the caret marked "|", and marks the new caret or selection.
private func result(_ marked: String, _ edit: (String, Int) -> PageEditing.Edit?) -> String? {
    let caret = (marked as NSString).range(of: "|").location
    let text = marked.replacingOccurrences(of: "|", with: "")
    return edit(text, caret).map { apply($0, to: text) }
}

private func apply(_ edit: PageEditing.Edit, to text: String) -> String {
    let result = NSMutableString(string: text)
    result.replaceCharacters(in: edit.range, with: edit.text)
    if edit.selection.length > 0 { result.insert("|", at: NSMaxRange(edit.selection)) }
    result.insert("|", at: edit.selection.location)
    return result as String
}

private func newline(_ marked: String) -> String? { result(marked) { PageEditing.newline(in: $0, at: $1) } }
private func space(_ marked: String) -> String? { result(marked) { PageEditing.space(in: $0, at: $1) } }
private func backspace(_ marked: String) -> String? { result(marked) { PageEditing.backspace(in: $0, at: $1) } }

/// Moves the section at the marked caret, or between two "|" marks, and marks where it ends up.
private func moveSection(_ marked: String, _ direction: PageEditing.Direction) -> String? {
    let first = (marked as NSString).range(of: "|").location
    let last = (marked as NSString).range(of: "|", options: .backwards).location
    let text = marked.replacingOccurrences(of: "|", with: "")
    let selection = NSRange(location: first, length: max(0, last - first - 1))
    return PageEditing.moveSection(direction, in: text, selection: selection).map { apply($0.edit, to: text) }
}

/// Where the first character of `marker` in `text` lands after moving the section at `caret`.
private func movedPosition(of marker: String, _ direction: PageEditing.Direction, in text: String, caret: Int) -> String? {
    guard let move = PageEditing.moveSection(direction, in: text, selection: NSRange(location: caret, length: 0))
    else { return nil }
    let moved = (text as NSString).replacingCharacters(in: move.edit.range, with: move.edit.text) as NSString
    let location = move.position((text as NSString).range(of: marker).location)
    return moved.substring(from: location)
}


let pageEditingTests: [TestCase] = [
    TestCase(name: "Return continues a list, and ends it on an empty bullet") {
        expectEqual(newline("• A|\nB"), "• A\n• |\nB")
        expectEqual(newline("  – A|"), "  – A\n  – |")
        expectEqual(newline("• A\n• |\nB"), "• A\n|\nB")
    },
    TestCase(name: "Return is left alone in plain text and before a bullet's text") {
        expectEqual(newline("plain|"), nil)
        expectEqual(newline("|• A"), nil)
    },
    TestCase(name: "Return after a new fence closes it; in code it only keeps the indent") {
        expectEqual(newline("```rust|"), "```rust\n|\n```")
        expectEqual(newline("```\n  • a|\n```"), "```\n  • a\n  |\n```")
    },
    TestCase(name: "a space turns a typed symbol into a bullet, except in code") {
        expectEqual(space("A\n-|"), "A\n– |")
        expectEqual(space("A\n– [ ]|"), "A\n• |")
        expectEqual(space("word|"), nil)
        expectEqual(space("```\n-|\n```"), nil)
    },
    TestCase(name: "backspace after an empty bullet removes the whole bullet") {
        expectEqual(backspace("A\n  • |"), "A\n  |")
        expectEqual(backspace("• A|"), nil)
    },
    TestCase(name: "backspace removes what one Tab added") {
        expectEqual(backspace("A\n      |"), "A\n    |")
        expectEqual(backspace("    |• A"), "  |• A")
        expectEqual(backspace("```\n    |a\n```"), "```\n  |a\n```")
        expectEqual(backspace("A\n |"), nil)
        expectEqual(backspace("  \n|"), nil)
        expectEqual(backspace("X      |"), "X    |")
        expectEqual(backspace("```\n• a  |\n```"), "```\n• a|\n```")
        expectEqual(backspace("X |"), nil)
        // On a bullet's line Tab indents, so spaces after the bullet were typed
        expectEqual(backspace("• A  |"), nil)
        expectEqual(backspace("•  |A"), nil)
    },
    TestCase(name: "a command changes the caret's line and keeps the caret in place") {
        expectEqual(result("A\n• B|b\nC") {
            PageEditing.transformLines(of: $0, selection: NSRange(location: $1, length: 0), LineEditing.indent)
        }, "A\n  • B|b\nC")
    },
    TestCase(name: "a command changes every selected line, but not code") {
        let text = "• A\n```\n• B\n```\n• C"
        let all = NSRange(location: 0, length: (text as NSString).length)
        let edit = PageEditing.transformLines(of: text, selection: all, LineEditing.toggleDone)
        expectEqual(edit.map { apply($0, to: text) }, "|× A\n```\n• B\n```\n× C|")
        expectEqual(PageEditing.transformLines(of: "plain", selection: NSRange(location: 0, length: 0), LineEditing.toggleDone), nil)
    },
    TestCase(name: "finds the bullet of a line, past its indent and signifier") {
        let text = "A\n  * • Call\n```\n• code\n```"
        expectEqual(PageEditing.bullet(onLineAt: 9, in: text)?.index, 6)
        expectEqual(PageEditing.bullet(onLineAt: 9, in: text)?.bullet, .task)
        expect(PageEditing.bullet(onLineAt: 0, in: text) == nil)
        expect(PageEditing.bullet(onLineAt: (text as NSString).range(of: "code").location, in: text) == nil)
    },
    TestCase(name: "finds what changed between two versions of the text") {
        expectEqual(PageEditing.changedRange(from: "abc", to: "abXc"), NSRange(location: 2, length: 1))
        expectEqual(PageEditing.changedRange(from: "aa", to: "aaa"), NSRange(location: 2, length: 1))
        expectEqual(PageEditing.changedRange(from: "abc", to: "ac"), NSRange(location: 1, length: 0))
        expectEqual(PageEditing.changedRange(from: "", to: "new"), NSRange(location: 0, length: 3))
    },
    TestCase(name: "⌥↑ moves an item with its nested lines above the sibling before it") {
        expectEqual(moveSection("• a\n  – x\n• b|\n  – y\n• c", .up), "• b|\n  – y\n• a\n  – x\n• c")
        expectEqual(moveSection("• a\n• b\n  – y|\n  – z", .up), nil)
        expectEqual(moveSection("• a\n  – x\n  – y|", .up), "• a\n  – y|\n  – x")
    },
    TestCase(name: "⌥↓ moves an item with its nested lines below the sibling after it") {
        expectEqual(moveSection("• a|\n  – x\n• b\n  – y\n• c", .down), "• b\n  – y\n• a|\n  – x\n• c")
        expectEqual(moveSection("• a\n  – x|\n• b", .down), nil)
        expectEqual(moveSection("• a\n• b|", .down), nil)
    },
    TestCase(name: "moving a section keeps the blank lines between siblings where they are") {
        expectEqual(moveSection("• a\n\n• b|\n  – y\n\n• c", .up), "• b|\n  – y\n\n• a\n\n• c")
        expectEqual(moveSection("• a|\n  – x\n\n• b\n", .down), "• b\n\n• a|\n  – x\n")
    },
    TestCase(name: "moving a section keeps the caret or selection on the moved text") {
        expectEqual(moveSection("• a\n• b|b", .up), "• b|b\n• a")
        expectEqual(moveSection("• a\n• |b\n• c|\n• d", .up), "• |b\n• c|\n• a\n• d")
        expectEqual(moveSection("• a\n• |b\n• c|\n• d", .down), "• a\n• d\n• |b\n• c|")
    },
    TestCase(name: "moving a section says where every position in the swapped lines ends up") {
        // Section, gap and sibling all move by different amounts when there's a gap
        let down = "• a\n  – x\n\n\n• b\n  – y\n• c"
        expectEqual(movedPosition(of: "\n  – x", .down, in: down, caret: 0), "\n  – x\n• c")
        expectEqual(movedPosition(of: "\n  – y", .down, in: down, caret: 0), "\n  – y\n\n\n• a\n  – x\n• c")
        expectEqual(movedPosition(of: "\n\n• b", .down, in: down, caret: 0), "\n\n• a\n  – x\n• c")
        expectEqual(movedPosition(of: "• c", .down, in: down, caret: 0), "• c")

        let up = "• a\n  – x\n\n• b\n  – y"
        let caret = (up as NSString).range(of: "• b").location
        expectEqual(movedPosition(of: "\n  – x", .up, in: up, caret: caret), "\n  – x")
        expectEqual(movedPosition(of: "\n  – y", .up, in: up, caret: caret), "\n  – y\n\n• a\n  – x")
    },
    TestCase(name: "an item never swaps places with a heading") {
        expectEqual(moveSection("### A\n• a\n• b|\n\n### B\n• c", .down), nil)
        expectEqual(moveSection("### A\n• a|\n• b\n\n### B\n• c", .up), nil)
        expectEqual(moveSection("### A\n• a|\n\n### B\n• c", .down), nil)
        expectEqual(moveSection("### A|\n• a\n\n### B\n• c", .down), nil)
        expectEqual(moveSection("• |a\n### B|\n• c", .down), nil)
    },
    TestCase(name: "lines indented by a stray space move as the nested lines they're drawn as") {
        // The item takes them along, and there's nothing but a heading below to pass
        expectEqual(moveSection("### Step 4\n~ a|\n × b\n • c\n\n### Step 5\n× d", .down), nil)
        expectEqual(moveSection("### Step 4\n~ a\n × b|\n • c\n\n### Step 5\n× d", .down),
                    "### Step 4\n~ a\n • c\n × b|\n\n### Step 5\n× d")
    },
    TestCase(name: "a blank line, or a selection reaching out of its level, doesn't move") {
        expectEqual(moveSection("• a\n|\n• b", .up), nil)
        expectEqual(moveSection("• a\n  – |x\n• b|", .down), nil)
    },
]
