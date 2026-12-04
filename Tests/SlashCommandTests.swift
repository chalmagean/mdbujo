import Foundation

/// Applies `command` to `line` with the caret right after the typed command, like picking it from the list.
private func pick(_ command: SlashCommand, _ line: String) -> String {
    let partial = SlashCommand.partial(beforeCaret: line)!
    let length = partial.typed.utf16.count
    let result = command.apply(to: line, removing: NSRange(location: line.utf16.count - length, length: length))
    // The caret shows as "|"
    let ns = result.text as NSString
    return ns.substring(to: result.caret) + "|" + ns.substring(from: result.caret)
}

let slashCommandTests: [TestCase] = [
    TestCase(name: "a slash at the start of a line or after a space starts a command") {
        expectEqual(SlashCommand.partial(beforeCaret: "/"), PartialSlashCommand(query: "", typed: "/"))
        expectEqual(SlashCommand.partial(beforeCaret: "/ta"), PartialSlashCommand(query: "ta", typed: "/ta"))
        expectEqual(SlashCommand.partial(beforeCaret: "• /ev"), PartialSlashCommand(query: "ev", typed: "/ev"))
        expectEqual(SlashCommand.partial(beforeCaret: "  – Call /h1"), PartialSlashCommand(query: "h1", typed: "/h1"))
    },
    TestCase(name: "a slash inside a word, a path or a link isn't a command") {
        expectEqual(SlashCommand.partial(beforeCaret: "and/or"), nil)
        expectEqual(SlashCommand.partial(beforeCaret: "• Due 12/04"), nil)
        expectEqual(SlashCommand.partial(beforeCaret: "see https://"), nil)
        expectEqual(SlashCommand.partial(beforeCaret: "see https://ex"), nil)
        expectEqual(SlashCommand.partial(beforeCaret: "/usr/bin"), nil)
        expectEqual(SlashCommand.partial(beforeCaret: "/ta "), nil)
        expectEqual(SlashCommand.partial(beforeCaret: "/task now"), nil)
    },
    TestCase(name: "commands are found by title, then by other words") {
        expectEqual(SlashCommand.matching("ta", on: ""), [.table, .task])
        expectEqual(SlashCommand.matching("TA", on: ""), [.table, .task])
        expectEqual(SlashCommand.matching("h", on: ""), [.heading1, .heading2, .heading3, .heading4, .heading5, .heading6, .divider])
        expectEqual(SlashCommand.matching("h2", on: ""), [.heading2])
        expectEqual(SlashCommand.matching("heading3", on: ""), [.heading3])
        expectEqual(SlashCommand.matching("todo", on: ""), [.task])
        expectEqual(SlashCommand.matching("idea", on: ""), [.inspiration])
        expectEqual(SlashCommand.matching("code", on: ""), [.code, .inlineCode])
        expectEqual(SlashCommand.matching("header", on: ""), [.heading1, .heading2, .heading3, .heading4, .heading5, .heading6])
        expectEqual(SlashCommand.matching("list", on: ""), [.numberedList, .note])
        expectEqual(SlashCommand.matching("to", on: ""), [.task])
        expectEqual(SlashCommand.matching("t", on: ""), [.table, .heading1, .task, .note])
        expectEqual(SlashCommand.matching("num", on: ""), [.numberedList])
        expectEqual(SlashCommand.matching("q", on: ""), [.quote])
        expectEqual(SlashCommand.matching("div", on: ""), [.divider])
        expectEqual(SlashCommand.matching("tab", on: ""), [.table])
        expectEqual(SlashCommand.matching("im", on: ""), [.image, .priority])
        expectEqual(SlashCommand.matching("", on: "").first, .heading1)
        expectEqual(SlashCommand.matching("", on: "").map(\.group), SlashCommand.matching("", on: "").map(\.group).sorted { $0 == .markdown && $1 == .bujo })
        expectEqual(SlashCommand.matching("str", on: ""), [.strikethrough, .bold])
        expectEqual(SlashCommand.matching("d", on: ""), [.divider, .done, .task, .waiting])
        expectEqual(SlashCommand.matching("b", on: ""), [.bold, .code, .quote, .note])
        expectEqual(SlashCommand.matching("block", on: ""), [.code, .quote])
        expectEqual(SlashCommand.matching("xyz", on: ""), [])
        expectEqual(SlashCommand.matching("2026", on: ""), [])
    },
    TestCase(name: "schedule is only offered on an open task") {
        expect(SlashCommand.matching("", on: "• Renew domain").contains(.schedule))
        expect(!SlashCommand.matching("", on: "").contains(.schedule))
        expect(!SlashCommand.matching("", on: "– A note").contains(.schedule))
        expect(!SlashCommand.matching("", on: "× Done").contains(.schedule))
        expect(!SlashCommand.matching("", on: "• ~~Dropped~~").contains(.schedule))
        expectEqual(SlashCommand.matching("sch", on: "• Renew domain"), [.schedule])
    },
    TestCase(name: "a bullet command sets the bullet, never toggles it off") {
        expectEqual(pick(.task, "/ta"), "• |")
        expectEqual(pick(.task, "• /ta"), "• |")
        expectEqual(pick(.task, "• Call /ta"), "• Call|")
        expectEqual(pick(.event, "• /ev"), "○ |")
        expectEqual(pick(.done, "/do"), "× |")
        expectEqual(pick(.done, "Buy milk /do"), "× Buy milk|")
        expectEqual(pick(.done, "× Buy milk /do"), "× Buy milk|")
        expectEqual(pick(.note, "  • Nested /no"), "  – Nested|")
        expectEqual(pick(.waiting, "* • Contract /wa"), "* ~ Contract|")
        expectEqual(pick(.migrated, "– Note /mi"), "> Note|")
        expectEqual(pick(.task, "## Heading /ta"), "• Heading|")
    },
    TestCase(name: "the caret stays where the command was typed") {
        let line = "/• Call"
        let result = SlashCommand.event.apply(to: line, removing: NSRange(location: 0, length: 1))
        expectEqual(result.text, "○ Call")
        expectEqual(result.caret, 2)

        let before = "/Buy milk"
        let heading = SlashCommand.heading1.apply(to: before, removing: NSRange(location: 0, length: 1))
        expectEqual(heading.text, "# Buy milk")
        expectEqual(heading.caret, 2)
    },
    TestCase(name: "cancelled strikes the task through once") {
        expectEqual(pick(.cancelled, "• Old idea /ca"), "• ~~Old idea|~~")
        expectEqual(pick(.cancelled, "Old idea /ca"), "• ~~Old idea|~~")
        expectEqual(pick(.cancelled, "• ~~Old idea~~ /ca"), "• ~~Old idea~~|")
        expectEqual(pick(.cancelled, "/ca"), "• ~~|~~")
    },
    TestCase(name: "signifiers are set on the bullet, adding one when there's none") {
        expectEqual(pick(.priority, "• Pay rent /pr"), "* • Pay rent|")
        expectEqual(pick(.priority, "* • Pay rent /pr"), "* • Pay rent|")
        expectEqual(pick(.priority, "! • Pay rent /pr"), "* • Pay rent|")
        expectEqual(pick(.priority, "Pay rent /pr"), "* • Pay rent|")
        expectEqual(pick(.inspiration, "Big idea /in"), "! – Big idea|")
        expectEqual(pick(.inspiration, "/in"), "! – |")
    },
    TestCase(name: "headings replace a bullet or another heading level") {
        expectEqual(pick(.heading1, "/h1"), "# |")
        expectEqual(pick(.heading2, "Plans /h2"), "## Plans|")
        expectEqual(pick(.heading3, "# Plans /h3"), "### Plans|")
        expectEqual(pick(.heading1, "  * • Plans /h1"), "# Plans|")
    },
    TestCase(name: "a code block's fence goes on its own line") {
        expectEqual(pick(.code, "/co"), "```|")
        expectEqual(pick(.code, "  /co"), "  ```|")
        expectEqual(pick(.code, "• Run this /co"), "• Run this\n```|")
    },
    TestCase(name: "inline Markdown goes where the slash was, with the caret between the markers") {
        expectEqual(pick(.bold, "/bo"), "**|**")
        expectEqual(pick(.italic, "• Call /it"), "• Call *|*")
        expectEqual(pick(.strikethrough, "– Plan /st"), "– Plan ~~|~~")
        expectEqual(pick(.inlineCode, "Run /in"), "Run `|`")
        expectEqual(pick(.link, "• Read /li"), "• Read [|]()")

        let line = "• Call /bo the bank"
        let result = SlashCommand.bold.apply(to: line, removing: NSRange(location: 7, length: 3))
        expectEqual(result.text, "• Call **** the bank")
        expectEqual(result.caret, 9)
    },
    TestCase(name: "numbered lists count on from the item above at the same depth") {
        expectEqual(pick(.numberedList, "/nu"), "1. |")
        expectEqual(SlashCommand.numberedList.apply(to: "/nu", removing: NSRange(location: 0, length: 3),
                                                    previousLine: "4. Fourth").text, "5. ")
        expectEqual(SlashCommand.numberedList.apply(to: "  /nu", removing: NSRange(location: 2, length: 3),
                                                    previousLine: "4. Fourth").text, "  1. ")
        expectEqual(pick(.numberedList, "• Buy milk /nu"), "1. Buy milk|")
        expectEqual(pick(.task, "2. Buy milk /ta"), "• Buy milk|")
    },
    TestCase(name: "a quote is written without a space after the >") {
        expectEqual(pick(.quote, "/qu"), ">|")
        expectEqual(pick(.quote, "To be or not /qu"), ">To be or not|")
        expectEqual(pick(.quote, "– A note /qu"), ">A note|")
        expectEqual(pick(.note, ">Quoted /no"), "– Quoted|")
    },
    TestCase(name: "headings go down to level 6") {
        expectEqual(pick(.heading6, "Small /h6"), "###### Small|")
    },
    TestCase(name: "a divider is kept off a line of text, with the caret on a new line under it") {
        func divider(_ line: String, after previous: String?) -> SlashCommand.Result {
            let typed = (line as NSString).range(of: "/di")
            return SlashCommand.divider.apply(to: line, removing: typed, previousLine: previous)
        }
        expectEqual(divider("/di", after: nil), SlashCommand.Result(text: "---\n", caret: 4))
        expectEqual(divider("/di", after: ""), SlashCommand.Result(text: "---\n", caret: 4))
        expectEqual(divider("/di", after: "Some text"), SlashCommand.Result(text: "\n---\n", caret: 5))
        expectEqual(divider("Some text /di", after: nil), SlashCommand.Result(text: "Some text\n\n---\n", caret: 15))
    },
    TestCase(name: "a table starts with its first header cell selected") {
        let blank = SlashCommand.table.apply(to: "/ta", removing: NSRange(location: 0, length: 3))
        expectEqual(blank, SlashCommand.Result(text: "| Column | Column |\n| --- | --- |\n|  |  |", caret: 2, selectionLength: 6))
        let underText = SlashCommand.table.apply(to: "/ta", removing: NSRange(location: 0, length: 3), previousLine: "Notes")
        expectEqual(underText.text, "\n| Column | Column |\n| --- | --- |\n|  |  |")
        expectEqual(underText.caret, 3)
    },
    TestCase(name: "an image goes where the slash was") {
        expectEqual(pick(.image, "See /im"), "See ![|]()")
    },
    TestCase(name: "schedule only takes the command out of the line") {
        expectEqual(pick(.schedule, "• Renew domain /sch"), "• Renew domain|")
    },
]
