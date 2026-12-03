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
    TestCase(name: "a name can end in an initial with a dot") {
        expectEqual(Mentions.names(in: "• Call @John D. about it, then @Ana"), ["John D.", "Ana"])
        expectEqual(Mentions.names(in: "– (with @ana-maria P.)"), ["ana-maria P."])
    },
    TestCase(name: "any other word after a name is not part of it") {
        expectEqual(Mentions.names(in: "• Call @Mike Lee about it"), ["Mike"])
        expectEqual(Mentions.names(in: "@Ana I need a favor"), ["Ana"])
        expectEqual(Mentions.names(in: "@Ana You need to go"), ["Ana"])
        expectEqual(Mentions.names(in: "• Call @John D about it, @John d. too"), ["John", "John"])
    },
    TestCase(name: "an initial doesn't join across double spaces or lines") {
        expectEqual(Mentions.names(in: "Met @John  D."), ["John"])
        expectEqual(Mentions.names(in: "Met @John\nD."), ["John"])
    },
    TestCase(name: "differently cased mentions are the same person") {
        expectEqual(Mentions.key("Mike"), Mentions.key("mike"))
        expectEqual(Mentions.key("John D."), Mentions.key("john  d."))
    },
    TestCase(name: "an @name search query names the person") {
        expectEqual(Mentions.person(inQuery: "@Mike"), "Mike")
        expectEqual(Mentions.person(inQuery: "  @mike "), "mike")
        expectEqual(Mentions.person(inQuery: "@John D."), "John D.")
        expectEqual(Mentions.person(inQuery: "@Mike Lee"), nil)
        expectEqual(Mentions.person(inQuery: "@Mike lunch"), nil)
        expectEqual(Mentions.person(inQuery: "Mike"), nil)
    },
    TestCase(name: "finds the name being typed after an @") {
        expectEqual(Mentions.partial(beforeCaret: "• Call @Mi"), PartialMention(name: "Mi", typed: "@Mi"))
        expectEqual(Mentions.partial(beforeCaret: "• Call @"), PartialMention(name: "", typed: "@"))
        expectEqual(Mentions.partial(beforeCaret: "@an"), PartialMention(name: "an", typed: "@an"))
        expectEqual(Mentions.partial(beforeCaret: "(with @Mike_S"), PartialMention(name: "Mike_S", typed: "@Mike_S"))
    },
    TestCase(name: "finds a name with an initial being typed") {
        expectEqual(Mentions.partial(beforeCaret: "• Call @John "), PartialMention(name: "John ", typed: "@John "))
        expectEqual(Mentions.partial(beforeCaret: "• Call @John D"), PartialMention(name: "John D", typed: "@John D"))
        expectEqual(Mentions.partial(beforeCaret: "• Call @John D."), PartialMention(name: "John D.", typed: "@John D."))
    },
    TestCase(name: "no name is being typed away from an @") {
        expectEqual(Mentions.partial(beforeCaret: "• Call Mike"), nil)
        expectEqual(Mentions.partial(beforeCaret: "• Call @Mike about"), nil)
        expectEqual(Mentions.partial(beforeCaret: "• Call @Mike Le"), nil)
        expectEqual(Mentions.partial(beforeCaret: "• Call @John D. "), nil)
        expectEqual(Mentions.partial(beforeCaret: "• Call @Mike, "), nil)
        expectEqual(Mentions.partial(beforeCaret: "• Call @ "), nil)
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
    TestCase(name: "a space after a name suggests only the names with an initial going on from it") {
        let people = [Person(name: "John", pageCount: 3), Person(name: "Johnny", pageCount: 2),
                      Person(name: "John D.", pageCount: 1), Person(name: "John P.", pageCount: 1)]
        expectEqual(Mentions.suggestions(for: "John ", among: people), ["John D.", "John P."])
        expectEqual(Mentions.suggestions(for: "john d", among: people), ["John D."])
    },
    TestCase(name: "a name typed out in full is not suggested again") {
        let people = [Person(name: "Mike", pageCount: 5), Person(name: "Mikey", pageCount: 1)]
        expectEqual(Mentions.suggestions(for: "mike", among: people), ["Mikey"])
    },
    TestCase(name: "people lists everyone mentioned, with how many pages mention them") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• Call @Mike\n– @mike again, then @Mike\n– @Ana\n", to: .daily(dec1))
        try store.write("# Day\n\n• Email @MIKE and @Mike L.\n", to: .daily(dec2))
        try store.write("# Ideas\n\n– from @Ana\n", to: .collection("Ideas"))

        expectEqual(store.people(), [Person(name: "Ana", pageCount: 2), Person(name: "Mike", pageCount: 2),
                                     Person(name: "Mike L.", pageCount: 1)])
    },
    TestCase(name: "searching @name finds only lines that mention that person") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• Call @Mike\n– Mike's birthday\n– ask @Mikey\n– @mike, @Ana\n– @Mike L.\n",
                        to: .daily(dec2))
        try store.write("# Ideas\n\n– from @Ana\n", to: .collection("Ideas"))

        expectEqual(store.search("@mike"), [
            SearchHit(page: .daily(dec2), lineIndex: 2, line: "• Call @Mike"),
            SearchHit(page: .daily(dec2), lineIndex: 5, line: "– @mike, @Ana"),
        ])
        expectEqual(store.search("@Mike L."), [
            SearchHit(page: .daily(dec2), lineIndex: 6, line: "– @Mike L."),
        ])
    },
]
