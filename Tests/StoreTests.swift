import Foundation

private let dec1 = Day(year: 2026, month: 12, day: 1)
private let dec2 = Day(year: 2026, month: 12, day: 2)

let storeTests: [TestCase] = [
    TestCase(name: "first run creates today, this month, and the future log") {
        let store = JournalStore(root: makeTempDir())
        store.runMigrations(today: dec2)
        expectEqual(store.read(.daily(dec2)), "# Wednesday, 2 December 2026\n\n")
        expect(store.read(.monthly(YearMonth(year: 2026, month: 12))).hasPrefix("# December 2026"))
        expect(store.read(.future).contains("## January 2027"))
    },
    TestCase(name: "open tasks on earlier days stay where they are") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Yesterday\n\n• Call\n× Done\n", to: .daily(dec1))

        store.runMigrations(today: dec2)

        expectEqual(store.read(.daily(dec2)), "# Wednesday, 2 December 2026\n\n")
        expectEqual(store.read(.daily(dec1)), "# Yesterday\n\n• Call\n× Done\n")
    },
    TestCase(name: "counts open tasks left on days before today") {
        let store = JournalStore(root: makeTempDir())
        let nov30 = Day(year: 2026, month: 11, day: 30)
        try store.write("# Old\n\n> moved\n× done\n", to: .daily(nov30))
        try store.write("# Yesterday\n\n• Call\n  • sub\n", to: .daily(dec1))
        try store.write("# Today\n\n• today's\n", to: .daily(dec2))
        try store.write("# Later\n\n• future\n", to: .daily(Day(year: 2026, month: 12, day: 10)))

        expectEqual(store.openTaskCounts(before: dec2), [dec1: 2])
    },
    TestCase(name: "counts open tasks in each collection, leaving out those with none") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Books\n\n• Read Dune\n  • Buy it\n× Read Emma\n~ Loan from @Ana\n", to: .collection("Books"))
        try store.write("# Ideas\n\n- just a note\n× done\n", to: .collection("Ideas"))
        try store.write("# Code\n\n```\n• not a task\n```\n", to: .collection("Code"))

        expectEqual(store.collectionTaskCounts(), ["Books": 2])
    },
    TestCase(name: "the index carries each collection's open tasks") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Books\n\n• Read Dune\n", to: .collection("Books"))
        expectEqual(store.index(today: dec2, unlessSameAs: nil).collectionTasks, ["Books": 1])
    },
    TestCase(name: "an existing page for today is left alone") {
        let store = JournalStore(root: makeTempDir())
        store.runMigrations(today: dec2)
        try store.write("# Today\n\n• mine\n", to: .daily(dec2))
        let changedAgain = store.runMigrations(today: dec2)
        expect(!changedAgain)
        expectEqual(store.read(.daily(dec2)), "# Today\n\n• mine\n")
    },
    TestCase(name: "a new month pulls open monthly tasks and its future log entries") {
        let store = JournalStore(root: makeTempDir())
        let november = YearMonth(year: 2026, month: 11)
        try store.write("# November 2026\n\n## Tasks\n\n• Monthly goal\n× finished\n", to: .monthly(november))
        try store.write("# Future Log\n\n## December 2026\n\n• From future\n○ 24 Party\n", to: .future)

        store.runMigrations(today: dec2)

        let december = store.read(.monthly(YearMonth(year: 2026, month: 12)))
        expect(december.hasSuffix("## Tasks\n\n• Monthly goal\n• From future\n○ 24 Party\n"), december)
        expectEqual(store.read(.monthly(november)), "# November 2026\n\n## Tasks\n\n> Monthly goal\n× finished\n")
        expect(store.read(.future).contains("> From future"))
    },
    TestCase(name: "schedule to a day appends the task to that day's page") {
        let store = JournalStore(root: makeTempDir())
        let target = Day(year: 2026, month: 12, day: 15)
        try store.schedule(["• Renew domain"], to: .day(target))
        expectEqual(store.read(.daily(target)), "# Tuesday, 15 December 2026\n\n• Renew domain\n")
    },
    TestCase(name: "schedule to a month adds it to the future log") {
        let store = JournalStore(root: makeTempDir())
        store.runMigrations(today: dec2)
        try store.schedule(["• Taxes"], to: .month(YearMonth(year: 2027, month: 2)))
        expect(store.read(.future).contains("## February 2027\n\n• Taxes\n"), store.read(.future))
    },
    TestCase(name: "schedule to a month that already has a monthly log adds it to its tasks") {
        let store = JournalStore(root: makeTempDir())
        store.runMigrations(today: dec2)
        try store.schedule(["• This month"], to: .month(YearMonth(year: 2026, month: 12)))
        expect(store.read(.monthly(YearMonth(year: 2026, month: 12))).hasSuffix("## Tasks\n\n• This month\n"))
        expect(!store.read(.future).contains("This month"))
    },
    TestCase(name: "a schedule target's page is the day, the month's log once started, or the future log") {
        let store = JournalStore(root: makeTempDir())
        store.runMigrations(today: dec2)
        let jan15 = Day(year: 2027, month: 1, day: 15)
        expectEqual(store.page(for: .day(jan15)), .daily(jan15))
        expectEqual(store.page(for: .month(YearMonth(year: 2026, month: 12))), .monthly(YearMonth(year: 2026, month: 12)))
        expectEqual(store.page(for: .month(YearMonth(year: 2027, month: 2))), .future)
    },
    TestCase(name: "lists pages, newest days first, collections by name") {
        let store = JournalStore(root: makeTempDir())
        try store.write("x", to: .daily(dec1))
        try store.write("x", to: .daily(dec2))
        try store.write("x", to: .collection("Reading list"))
        try store.write("x", to: .collection("Ideas"))
        expectEqual(store.dailyDays(), [dec2, dec1])
        expectEqual(store.collections(), ["Ideas", "Reading list"])
    },
    TestCase(name: "page from URL recognizes every kind of page") {
        let store = JournalStore(root: makeTempDir())
        for page in [Page.daily(dec2), .monthly(YearMonth(year: 2026, month: 12)), .future, .collection("Ideas")] {
            expectEqual(store.page(for: store.url(for: page)), page)
        }
    },
    TestCase(name: "search finds matching lines across the journal") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• Call the accountant\n– lunch\n", to: .daily(dec2))
        try store.write("# Ideas\n\n– ACCOUNTANT recommendations\n", to: .collection("Ideas"))
        let hits = store.search("accountant")
        expectEqual(hits.count, 2)
        expect(hits.contains(SearchHit(page: .daily(dec2), lineIndex: 2, line: "• Call the accountant")))
        expect(store.search("  ").isEmpty)
    },
    TestCase(name: "quick capture appends to today's page") {
        let store = JournalStore(root: makeTempDir())
        try store.quickCapture("Buy milk", today: dec2)
        try store.quickCapture("- a note", today: dec2)
        try store.quickCapture("o 18:00 Gym", today: dec2)
        expectEqual(store.read(.daily(dec2)),
                    "# Wednesday, 2 December 2026\n\n• Buy milk\n– a note\n○ 18:00 Gym\n")
    },
    TestCase(name: "quick capture takes Markdown checkboxes as tasks") {
        let store = JournalStore(root: makeTempDir())
        try store.quickCapture("[ ] Call", today: dec2)
        try store.quickCapture("- [x] Sent", today: dec2)
        expectEqual(store.read(.daily(dec2)), "# Wednesday, 2 December 2026\n\n• Call\n× Sent\n")
    },
    TestCase(name: "every kind of page has something to start with") {
        let today = Day(year: 2026, month: 12, day: 2)
        expectEqual(Templates.page(.daily(today), today: today), Templates.daily(today))
        expectEqual(Templates.page(.monthly(today.yearMonth), today: today), Templates.monthly(today.yearMonth))
        expectEqual(Templates.page(.future, today: today), Templates.future(startingAfter: today.yearMonth))
        expectEqual(Templates.page(.collection("Ideas"), today: today), "# Ideas\n\n")
    },
]
