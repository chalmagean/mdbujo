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
    TestCase(name: "an @name search query names the person") {
        expectEqual(Mentions.person(inQuery: "@Mike"), "Mike")
        expectEqual(Mentions.person(inQuery: "  @mike "), "mike")
        expectEqual(Mentions.person(inQuery: "@Mike lunch"), nil)
        expectEqual(Mentions.person(inQuery: "Mike"), nil)
    },
    TestCase(name: "people lists everyone mentioned, with how many pages mention them") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• Call @Mike\n– @mike again, then @Mike\n– @Ana\n", to: .daily(dec1))
        try store.write("# Day\n\n• Email @MIKE\n", to: .daily(dec2))
        try store.write("# Ideas\n\n– from @Ana\n", to: .collection("Ideas"))

        expectEqual(store.people(), [Person(name: "Ana", pageCount: 2), Person(name: "Mike", pageCount: 2)])
    },
    TestCase(name: "searching @name finds only lines that mention that person") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• Call @Mike\n– Mike's birthday\n– ask @Mikey\n– @mike, @Ana\n", to: .daily(dec2))
        try store.write("# Ideas\n\n– from @Ana\n", to: .collection("Ideas"))

        let hits = store.search("@mike")
        expectEqual(hits, [
            SearchHit(page: .daily(dec2), lineIndex: 2, line: "• Call @Mike"),
            SearchHit(page: .daily(dec2), lineIndex: 5, line: "– @mike, @Ana"),
        ])
    },
]
