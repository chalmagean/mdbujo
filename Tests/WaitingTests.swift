import Foundation

private let dec1 = Day(year: 2026, month: 12, day: 1)
private let dec2 = Day(year: 2026, month: 12, day: 2)

let waitingTests: [TestCase] = [
    // MARK: - The symbol

    TestCase(name: "~ marks a task waiting on someone else") {
        let line = BulletLine.parse("  * ~ Contract back from @Mike")
        expectEqual(line?.bullet, .waiting)
        expectEqual(line?.signifier, .priority)
        expectEqual(line?.text, "Contract back from @Mike")
        expectEqual(line?.rendered, "  * ~ Contract back from @Mike")
    },
    TestCase(name: "strikethrough at the start of a line is not a waiting entry") {
        expect(BulletLine.parse("~~Old idea~~") == nil)
    },
    TestCase(name: "a waiting entry is pending but not an open task of yours") {
        let waiting = BulletLine.parse("~ Quote from @Ana")!
        expect(waiting.isPending)
        expect(!waiting.isOpenTask)
        expect(!waiting.bullet.isClosedTask)
        expect(BulletLine.parse("• Mine")!.isPending)
        expect(!BulletLine.parse("× Done")!.isPending)
        expect(!BulletLine.parse("• ~~Dropped~~")!.isPending)
    },

    // MARK: - Editing

    TestCase(name: "a waiting entry can be marked done, and migrated") {
        expectEqual(LineEditing.toggleDone("~ Quote from @Ana"), "× Quote from @Ana")
        expectEqual(LineEditing.toggleMigrated("~ Quote from @Ana"), "> Quote from @Ana")
    },
    TestCase(name: "any line can be made a waiting entry, and back") {
        expectEqual(LineEditing.setBullet("• Quote from @Ana", to: .waiting), "~ Quote from @Ana")
        expectEqual(LineEditing.setBullet("Quote from @Ana", to: .waiting), "~ Quote from @Ana")
        expectEqual(LineEditing.setBullet("~ Quote from @Ana", to: .waiting), "Quote from @Ana")
    },
    TestCase(name: "Return after a waiting entry starts another") {
        expectEqual(LineEditing.continuation(after: "  ~ Quote from @Ana"), .prefix("  ~ "))
    },

    // MARK: - Migration

    TestCase(name: "waiting entries don't count as tasks left to migrate") {
        expectEqual(Migration.openTaskCount(in: "• Mine\n~ Theirs\n"), 1)
    },
    TestCase(name: "a new month carries waiting entries forward as they are") {
        let result = Migration.extractOpenTasks(from: "## Tasks\n\n• Mine\n~ Theirs\n  ~ nested\n× Done\n")
        expectEqual(result.carried, ["• Mine", "~ Theirs", "  ~ nested"])
        expectEqual(result.updated, "## Tasks\n\n> Mine\n> Theirs\n  > nested\n× Done\n")
    },
    TestCase(name: "the future log hands waiting entries to their month") {
        let source = "# Future Log\n\n## January 2027\n\n~ Visa from the embassy\n"
        let result = FutureLog.extract(month: YearMonth(year: 2027, month: 1), from: source)
        expectEqual(result.carried, ["~ Visa from the embassy"])
        expectEqual(result.updated, "# Future Log\n\n## January 2027\n\n> Visa from the embassy\n")
    },

    // MARK: - The waiting list

    TestCase(name: "lists open waiting entries by the people they mention") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n~ Contract from @Mike\n~ Quote from @ana\n× Invoice from @Mike\n", to: .daily(dec1))
        try store.write("# Day\n\n• Call @Mike\n~ Joint reply from @Ana and @Mike\n~ Parcel\n", to: .daily(dec2))

        let groups = store.waiting()
        expectEqual(groups.map(\.person), ["Ana", "Mike", nil])
        expectEqual(groups[0].entries, [
            SearchHit(page: .daily(dec2), lineIndex: 3, line: "~ Joint reply from @Ana and @Mike"),
            SearchHit(page: .daily(dec1), lineIndex: 3, line: "~ Quote from @ana"),
        ])
        expectEqual(groups[1].entries.map(\.line), ["~ Joint reply from @Ana and @Mike", "~ Contract from @Mike"])
        expectEqual(groups[2].entries.map(\.line), ["~ Parcel"])
    },
    TestCase(name: "counts each waiting entry once, however many people it mentions") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n~ Joint reply from @Ana and @Mike\n~ Parcel\n", to: .daily(dec2))
        expectEqual(store.waitingCount(), 2)
        expectEqual(JournalStore(root: makeTempDir()).waiting(), [])
    },

    // MARK: - The waiting page

    TestCase(name: "the waiting page has a heading per person with their entries under it") {
        let contract = SearchHit(page: .daily(dec1), lineIndex: 2, line: "~ Contract from @Mike")
        let joint = SearchHit(page: .daily(dec2), lineIndex: 3, line: "  ~ Joint reply from @Ana and @Mike")
        let parcel = SearchHit(page: .daily(dec2), lineIndex: 4, line: "~ Parcel")
        let page = ListingPage.waiting([
            WaitingGroup(person: "Ana", entries: [joint]),
            WaitingGroup(person: "Mike", entries: [joint, contract]),
            WaitingGroup(person: nil, entries: [parcel]),
        ])

        // Entries lose their indent: nesting from the source page means nothing here
        expectEqual(page.text, """
        # Waiting

        ## @Ana

        ~ Joint reply from @Ana and @Mike

        ## @Mike

        ~ Joint reply from @Ana and @Mike
        ~ Contract from @Mike

        ## No one mentioned

        ~ Parcel

        """)
        expectEqual(page.entries, [4: joint, 8: joint, 9: contract, 13: parcel])
    },
    TestCase(name: "an empty waiting page says how to add an entry") {
        let page = ListingPage.waiting([])
        expectEqual(page.text, "# Waiting\n\nNothing to wait for. Mark an entry with ~ (⌘4) when it's in someone else's hands.\n")
        expectEqual(page.entries, [:])
    },

    // MARK: - The search results page

    TestCase(name: "search results are a page with a heading per page they're on") {
        let first = SearchHit(page: .daily(dec2), lineIndex: 2, line: "• Call @Ana")
        let second = SearchHit(page: .daily(dec2), lineIndex: 5, line: "    – @Ana prefers mornings")
        let third = SearchHit(page: .collection("Ideas"), lineIndex: 3, line: "! Ask @Ana about the trip")
        let page = ListingPage.search("@Ana", hits: [first, second, third])

        expectEqual(page.text, """
        # @Ana

        ## \(dec2.title)

        • Call @Ana
        – @Ana prefers mornings

        ## Ideas

        ! Ask @Ana about the trip

        """)
        expectEqual(page.entries, [4: first, 5: second, 9: third])
    },
    TestCase(name: "a search for words is titled with the words") {
        let hit = SearchHit(page: .future, lineIndex: 4, line: "• Book the dentist")
        let page = ListingPage.search("  dentist ", hits: [hit])
        expect(page.text.hasPrefix("# Search: dentist\n\n## Future Log\n\n• Book the dentist\n"))
    },
    TestCase(name: "a heading that matches a search shows as a plain line, keeping the page's outline") {
        let hit = SearchHit(page: .monthly(dec1.yearMonth), lineIndex: 0, line: "## Tasks")
        let page = ListingPage.search("tasks", hits: [hit])
        expectEqual(page.text, "# Search: tasks\n\n## \(dec1.yearMonth.title)\n\nTasks\n")
        expectEqual(page.entries, [4: hit])
    },
    TestCase(name: "a search with no results says so") {
        expectEqual(ListingPage.search("zebra", hits: []).text, "# Search: zebra\n\nNo matches.\n")
    },
]
