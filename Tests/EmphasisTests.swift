import Foundation

/// Toggles emphasis on text with the caret, or both ends of the selection, marked "|".
/// nil when nothing would change.
private func toggle(_ emphasis: Emphasis, _ marked: String) -> String? {
    let parts = marked.components(separatedBy: "|")
    let text = parts.joined()
    let selection = NSRange(location: parts[0].utf16.count, length: parts.count > 2 ? parts[1].utf16.count : 0)
    guard let edit = PageEditing.toggle(emphasis, in: text, selection: selection) else { return nil }

    let result = NSMutableString(string: text)
    result.replaceCharacters(in: edit.range, with: edit.text)
    if edit.selection.length > 0 { result.insert("|", at: NSMaxRange(edit.selection)) }
    result.insert("|", at: edit.selection.location)
    return result as String
}

private func bold(_ marked: String) -> String? { toggle(.bold, marked) }
private func italic(_ marked: String) -> String? { toggle(.italic, marked) }

/// The emphasised parts of a line, markers included.
private func spans(_ emphasis: Emphasis, _ line: String) -> [String] {
    emphasis.spans(in: line).map { (line as NSString).substring(with: $0) }
}

let emphasisTests: [TestCase] = [
    // MARK: - Finding emphasis

    TestCase(name: "finds bold and italic text") {
        expectEqual(spans(.bold, "• a **b c** d **e**"), ["**b c**", "**e**"])
        expectEqual(spans(.italic, "• a *b c* d _e_"), ["*b c*", "_e_"])
        expectEqual(spans(.italic, "a **b** c"), [])
        expectEqual(spans(.bold, "a *b* c"), [])
    },
    TestCase(name: "finds text that is both bold and italic") {
        expectEqual(spans(.bold, "a ***b*** c"), ["***b***"])
        expectEqual(spans(.italic, "a ***b*** c"), ["*b*"])
        expectEqual(spans(.italic, "*a **b** c*"), ["*a **b** c*"])
        expectEqual(spans(.italic, "**a *b***"), ["*b*"])
        expectEqual(spans(.bold, "**a *b***"), ["**a *b***"])
    },
    TestCase(name: "sizes, names with underscores and signifiers aren't italic") {
        expectEqual(spans(.italic, "600*400*18 and some_file_name"), [])
        expectEqual(spans(.italic, "* • Call *"), [])
    },

    // MARK: - With a selection

    TestCase(name: "a selection is wrapped, and unwrapped again") {
        expectEqual(bold("• Call |Dana now|"), "• Call **|Dana now|**")
        expectEqual(bold("• Call **|Dana now|**"), "• Call |Dana now|")
        expectEqual(bold("• Call |**Dana now**|"), "• Call |Dana now|")
        expectEqual(italic("• Call |Dana|"), "• Call *|Dana|*")
        expectEqual(italic("• Call _|Dana|_"), "• Call |Dana|")
    },
    TestCase(name: "bold and italic are toggled separately") {
        expectEqual(italic("**|a|**"), "***|a|***")
        expectEqual(italic("***|a|***"), "**|a|**")
        expectEqual(bold("***|a|***"), "*|a|*")
    },
    TestCase(name: "markers stay off bullets, headings, dates and outer spaces") {
        expectEqual(bold("|  * • Call Dana\n|B"), "  * • **|Call Dana|**\nB")
        expectEqual(bold("|## Plans|"), "## **|Plans|**")
        expectEqual(bold("|06 Sun Dentist|"), "06 Sun **|Dentist|**")
        expectEqual(bold("a| b |c"), "a **|b|** c")
    },
    TestCase(name: "half a word becomes the whole word") {
        expectEqual(italic("a wo|r|d b"), "a *|word|* b")
    },
    TestCase(name: "a selection that is partly bold becomes one bold part") {
        expectEqual(bold("|**a** and **b**|"), "**|a and b|**")
    },
    TestCase(name: "each selected line is wrapped on its own, and blank lines and code are skipped") {
        expectEqual(bold("|• a\n\n– b|"), "• **|a**\n\n– **b|**")
        expectEqual(bold("• **|a**\n\n– **b|**"), "• |a\n\n– b|")
        expectEqual(bold("|• a\n– **b**|"), "• **|a**\n– **b|**")
        expectEqual(bold("```\n|code|\n```"), nil)
    },

    // MARK: - With just a caret

    TestCase(name: "without a selection, the word at the caret is toggled") {
        expectEqual(bold("• Call Da|na"), "• Call **Da|na**")
        expectEqual(bold("• Call **Da|na**"), "• Call Da|na")
        expectEqual(italic("Call| Dana"), "*Call|* Dana")
    },
    TestCase(name: "between words, typing starts bold and the shortcut ends it") {
        expectEqual(bold("• |"), "• **|**")
        expectEqual(bold("• **|**"), "• |")
        expectEqual(bold("• **Dana|**"), "• **Dana**|")
        expectEqual(italic("• **|**"), "• ***|***")
        expectEqual(italic("• ***|***"), "• **|**")
        expectEqual(bold("```\n|\n```"), nil)
    },
]
