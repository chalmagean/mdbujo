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
]
