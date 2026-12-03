import Foundation

private let dec1 = Day(year: 2026, month: 12, day: 1)
private let dec2 = Day(year: 2026, month: 12, day: 2)

let mentionTests: [TestCase] = [
    TestCase(name: "finds @mentions in a line") {
        expectEqual(Mentions.names(in: "• Call @Mike about the @acme-site"), ["Mike", "acme-site"])
        expectEqual(Mentions.names(in: "@Ana at the start"), ["Ana"])
        expectEqual(Mentions.names(in: "– Lunch (with @Ioana)"), ["Ioana"])
    },
    TestCase(name: "a mention ends before punctuation") {
        expectEqual(Mentions.names(in: "Ask @Mike's team, then @Ana. Done @Bob-"), ["Mike", "Ana", "Bob"])
    },
    TestCase(name: "email addresses and lone @ are not mentions") {
        expectEqual(Mentions.names(in: "Mail mike@example.com or @ the desk, or @1st"), [])
    },
    TestCase(name: "full names go in brackets") {
        expectEqual(Mentions.names(in: "• Call @[Mike Lee] and @[Johnny Lee Lewis], then @Ana"),
                    ["Mike Lee", "Johnny Lee Lewis", "Ana"])
        expectEqual(Mentions.names(in: "– with @[ Mike  Lee ] and @[Sean O'Neil]"), ["Mike Lee", "Sean O'Neil"])
    },
    TestCase(name: "empty or unclosed brackets are not mentions") {
        expectEqual(Mentions.names(in: "@[] and @[ ] and @[Mike Lee"), [])
    },
    TestCase(name: "bracketed and plain mentions of one name are the same person") {
        expectEqual(Mentions.key("Mike"), Mentions.key("mike"))
        expectEqual(Mentions.key("Mike Lee"), Mentions.key("mike  lee"))
    },
    TestCase(name: "a name is written plain when it can be, in brackets otherwise") {
        expectEqual(Mentions.written("Mike"), "@Mike")
        expectEqual(Mentions.written("Mike_Lee"), "@Mike_Lee")
        expectEqual(Mentions.written("Mike Lee"), "@[Mike Lee]")
        expectEqual(Mentions.written("O'Neil"), "@[O'Neil]")
    },
    TestCase(name: "an @name search query names the person") {
        expectEqual(Mentions.person(inQuery: "@Mike"), "Mike")
        expectEqual(Mentions.person(inQuery: "  @mike "), "mike")
        expectEqual(Mentions.person(inQuery: "@[Mike Lee]"), "Mike Lee")
        expectEqual(Mentions.person(inQuery: "@Mike lunch"), nil)
        expectEqual(Mentions.person(inQuery: "@[Mike Lee] lunch"), nil)
        expectEqual(Mentions.person(inQuery: "Mike"), nil)
    },
    TestCase(name: "finds the name being typed after an @") {
        expectEqual(Mentions.partial(beforeCaret: "• Call @Mi"), PartialMention(name: "Mi", typed: "@Mi"))
        expectEqual(Mentions.partial(beforeCaret: "• Call @"), PartialMention(name: "", typed: "@"))
        expectEqual(Mentions.partial(beforeCaret: "@an"), PartialMention(name: "an", typed: "@an"))
        expectEqual(Mentions.partial(beforeCaret: "(with @Mike_S"), PartialMention(name: "Mike_S", typed: "@Mike_S"))
    },
    TestCase(name: "finds a full name being typed in brackets") {
        expectEqual(Mentions.partial(beforeCaret: "• Call @[Mike L"), PartialMention(name: "Mike L", typed: "@[Mike L"))
        expectEqual(Mentions.partial(beforeCaret: "• Call @["), PartialMention(name: "", typed: "@["))
    },
    TestCase(name: "no name is being typed away from an @") {
        expectEqual(Mentions.partial(beforeCaret: "• Call Mike"), nil)
        expectEqual(Mentions.partial(beforeCaret: "• Call @Mike "), nil)
        expectEqual(Mentions.partial(beforeCaret: "• Call @[Mike Lee] "), nil)
        expectEqual(Mentions.partial(beforeCaret: "mail mike@exa"), nil)
        expectEqual(Mentions.partial(beforeCaret: "• @1"), nil)
    },
    TestCase(name: "suggests people whose name starts with what was typed, most mentioned first") {
        let people = [Person(name: "Ana", pageCount: 3), Person(name: "Mihai", pageCount: 1),
                      Person(name: "Mike", pageCount: 5), Person(name: "Mikey", pageCount: 5)]
        expectEqual(Mentions.suggestions(for: "mi", among: people), ["Mike", "Mikey", "Mihai"])
        expectEqual(Mentions.suggestions(for: "", among: people), ["Mike", "Mikey", "Ana", "Mihai"])
        expectEqual(Mentions.suggestions(for: "zz", among: people), [])
    },
    TestCase(name: "suggests full names by any of their words") {
        let people = [Person(name: "Mike Lee", pageCount: 2), Person(name: "Johnny Lee Lewis", pageCount: 1),
                      Person(name: "Leo", pageCount: 1)]
        expectEqual(Mentions.suggestions(for: "lee", among: people), ["Mike Lee", "Johnny Lee Lewis"])
        expectEqual(Mentions.suggestions(for: "mike l", among: people), ["Mike Lee"])
    },
    TestCase(name: "a name typed out in full is not suggested again") {
        let people = [Person(name: "Mike", pageCount: 5), Person(name: "Mikey", pageCount: 1)]
        expectEqual(Mentions.suggestions(for: "mike", among: people), ["Mikey"])
    },
    TestCase(name: "people lists everyone mentioned, with how many pages mention them") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• Call @Mike\n– @mike again, then @Mike\n– @Ana\n", to: .daily(dec1))
        try store.write("# Day\n\n• Email @MIKE and @[Mike Lee]\n", to: .daily(dec2))
        try store.write("# Ideas\n\n– from @Ana\n", to: .collection("Ideas"))

        expectEqual(store.people(), [Person(name: "Ana", pageCount: 2), Person(name: "Mike", pageCount: 2),
                                     Person(name: "Mike Lee", pageCount: 1)])
    },
    TestCase(name: "searching @name finds only lines that mention that person") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• Call @Mike\n– Mike's birthday\n– ask @Mikey\n– @mike, @Ana\n– @[Mike Lee]\n",
                        to: .daily(dec2))
        try store.write("# Ideas\n\n– from @Ana\n", to: .collection("Ideas"))

        expectEqual(store.search("@mike"), [
            SearchHit(page: .daily(dec2), lineIndex: 2, line: "• Call @Mike"),
            SearchHit(page: .daily(dec2), lineIndex: 5, line: "– @mike, @Ana"),
        ])
        expectEqual(store.search("@[mike lee]"), [
            SearchHit(page: .daily(dec2), lineIndex: 6, line: "– @[Mike Lee]"),
        ])
    },
]
