import Foundation

let futureLogTests: [TestCase] = [
    TestCase(name: "extract pulls a month's entries and migrates its tasks") {
        let source = """
        # Future Log

        ## January 2027

        • Renew domain
        ○ 15 Conference
        × already done

        ## February 2027

        • Taxes

        """
        let result = FutureLog.extract(month: YearMonth(year: 2027, month: 1), from: source)
        expectEqual(result.carried, ["• Renew domain", "○ 15 Conference"])
        expectEqual(result.updated, """
        # Future Log

        ## January 2027

        > Renew domain
        ○ 15 Conference
        × already done

        ## February 2027

        • Taxes

        """)
    },
    TestCase(name: "extract for a month with no section changes nothing") {
        let source = "# Future Log\n\n## March 2027\n\n• x\n"
        let result = FutureLog.extract(month: YearMonth(year: 2027, month: 1), from: source)
        expectEqual(result.carried, [])
        expectEqual(result.updated, source)
    },
    TestCase(name: "add appends to an existing month section") {
        let source = "# Future Log\n\n## January 2027\n\n• a\n\n## February 2027\n\n"
        expectEqual(FutureLog.add(["• b"], month: YearMonth(year: 2027, month: 1), to: source),
                    "# Future Log\n\n## January 2027\n\n• a\n• b\n\n## February 2027\n\n")
    },
    TestCase(name: "add creates a missing month section in date order") {
        let source = "# Future Log\n\n## January 2027\n\n## March 2027\n\n• m\n"
        expectEqual(FutureLog.add(["• f"], month: YearMonth(year: 2027, month: 2), to: source),
                    "# Future Log\n\n## January 2027\n\n## February 2027\n\n• f\n\n## March 2027\n\n• m\n")
        expectEqual(FutureLog.add(["• z"], month: YearMonth(year: 2027, month: 9), to: source),
                    "# Future Log\n\n## January 2027\n\n## March 2027\n\n• m\n\n## September 2027\n\n• z\n")
    },
]
