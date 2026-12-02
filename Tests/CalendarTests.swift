import Foundation

let calendarTests: [TestCase] = [
    TestCase(name: "Day round-trips through its file name") {
        let day = Day(year: 2026, month: 12, day: 2)
        expectEqual(day.id, "2026-12-02")
        expectEqual(Day(id: "2026-12-02"), day)
        expect(Day(id: "2026-13-02") == nil)
        expect(Day(id: "notes") == nil)
    },
    TestCase(name: "Day arithmetic crosses month and year boundaries") {
        expectEqual(Day(year: 2026, month: 12, day: 31).adding(days: 1), Day(year: 2027, month: 1, day: 1))
        expectEqual(Day(year: 2027, month: 3, day: 1).adding(days: -1), Day(year: 2027, month: 2, day: 28))
        expect(Day(year: 2026, month: 12, day: 1) < Day(year: 2026, month: 12, day: 2))
    },
    TestCase(name: "YearMonth names and arithmetic") {
        let month = YearMonth(year: 2026, month: 12)
        expectEqual(month.id, "2026-12")
        expectEqual(month.title, "December 2026")
        expectEqual(month.adding(months: 1), YearMonth(year: 2027, month: 1))
        expectEqual(YearMonth(id: "2027-01"), YearMonth(year: 2027, month: 1))
        expectEqual(YearMonth(title: "January 2027"), YearMonth(year: 2027, month: 1))
        expectEqual(month.numberOfDays, 31)
        expectEqual(YearMonth(year: 2027, month: 2).numberOfDays, 28)
    },
    TestCase(name: "leading blank days for a month grid depend on the first weekday") {
        // December 2026 starts on a Tuesday; February 2027 on a Monday
        let december = YearMonth(year: 2026, month: 12)
        let february = YearMonth(year: 2027, month: 2)
        expectEqual(december.leadingBlankDays(firstWeekday: 2), 1)   // weeks start Monday
        expectEqual(december.leadingBlankDays(firstWeekday: 1), 2)   // weeks start Sunday
        expectEqual(february.leadingBlankDays(firstWeekday: 2), 0)
        expectEqual(february.leadingBlankDays(firstWeekday: 1), 1)
        expectEqual(YearMonth(year: 2027, month: 8).leadingBlankDays(firstWeekday: 2), 6) // a Sunday start
    },
    TestCase(name: "daily template has a readable title") {
        expectEqual(Templates.daily(Day(year: 2026, month: 12, day: 2)),
                    "# Wednesday, 2 December 2026\n\n")
    },
    TestCase(name: "monthly template has a calendar and a tasks section") {
        let text = Templates.monthly(YearMonth(year: 2027, month: 2))
        expect(text.hasPrefix("# February 2027\n\n## Calendar\n\n01 Mon\n02 Tue\n"), text)
        expect(text.contains("28 Sun\n\n## Tasks\n\n"), text)
        expect(!text.contains("29 "), "February 2027 has 28 days")
    },
    TestCase(name: "future log template lists the next six months") {
        let text = Templates.future(startingAfter: YearMonth(year: 2026, month: 12))
        expect(text.hasPrefix("# Future Log\n\n## January 2027\n\n## February 2027\n\n"), text)
        expect(text.contains("## June 2027\n"), text)
        expect(!text.contains("July 2027"), text)
    },
]
