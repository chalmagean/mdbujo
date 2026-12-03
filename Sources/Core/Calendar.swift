import Foundation

/// Fixed Gregorian calendar in UTC so day arithmetic never depends on time zones.
private let gregorian: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// English names, so file contents are the same on every machine.
private let posix = Locale(identifier: "en_US_POSIX")

/// A calendar day, independent of time zones. Its `id` is the daily page's file name.
struct Day: Hashable, Comparable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The local calendar day `date` falls on.
    init(date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    init?(id: String) {
        let parts = id.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, id.count == 10 else { return nil }
        let candidate = Day(year: parts[0], month: parts[1], day: parts[2])
        // Reject impossible dates such as 2026-13-02 or 2027-02-30
        guard let date = candidate.utcDate, Day(date: date, calendar: gregorian) == candidate else { return nil }
        self = candidate
    }

    static func today() -> Day { Day(date: Date()) }

    var id: String { String(format: "%04d-%02d-%02d", year, month, day) }

    var yearMonth: YearMonth { YearMonth(year: year, month: month) }

    func adding(days: Int) -> Day {
        let date = gregorian.date(byAdding: .day, value: days, to: utcDate!)!
        return Day(date: date, calendar: gregorian)
    }

    /// Midnight UTC on this day.
    var utcDate: Date? {
        gregorian.date(from: DateComponents(year: year, month: month, day: day))
    }

    /// The same day as a local-time Date, for date pickers.
    var localDate: Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    /// "Wednesday, 2 December 2026"
    var title: String { format("EEEE, d MMMM yyyy") }

    /// "Wed 2"
    var shortTitle: String { format("EEE d") }

    /// "Mon", "Tue"…
    var weekdayAbbreviation: String { format("EEE") }

    private func format(_ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.calendar = gregorian
        formatter.timeZone = gregorian.timeZone
        formatter.locale = posix
        formatter.dateFormat = pattern
        return formatter.string(from: utcDate!)
    }

    static func < (lhs: Day, rhs: Day) -> Bool { lhs.id < rhs.id }
}

/// A month, e.g. for the monthly log and future-log sections. Its `id` is "2026-12".
struct YearMonth: Hashable, Comparable {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    init?(id: String) {
        let parts = id.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, id.count == 7, (1...12).contains(parts[1]) else { return nil }
        self.init(year: parts[0], month: parts[1])
    }

    /// Parses "January 2027".
    init?(title: String) {
        let formatter = YearMonth.titleFormatter
        guard let date = formatter.date(from: title) else { return nil }
        let parts = gregorian.dateComponents([.year, .month], from: date)
        self.init(year: parts.year!, month: parts.month!)
    }

    var id: String { String(format: "%04d-%02d", year, month) }

    /// "December 2026"
    var title: String { YearMonth.titleFormatter.string(from: firstDay.utcDate!) }

    var firstDay: Day { Day(year: year, month: month, day: 1) }

    var numberOfDays: Int { gregorian.range(of: .day, in: .month, for: firstDay.utcDate!)!.count }

    var days: [Day] { (1...numberOfDays).map { Day(year: year, month: month, day: $0) } }

    /// Empty cells before day 1 in a month grid whose weeks start on `firstWeekday`
    /// (1 = Sunday, 2 = Monday… as in `Calendar.firstWeekday`).
    func leadingBlankDays(firstWeekday: Int) -> Int {
        let weekdayOfFirst = gregorian.component(.weekday, from: firstDay.utcDate!)
        return (weekdayOfFirst - firstWeekday + 7) % 7
    }

    func adding(months: Int) -> YearMonth {
        let total = year * 12 + (month - 1) + months
        return YearMonth(year: total / 12, month: total % 12 + 1)
    }

    static func < (lhs: YearMonth, rhs: YearMonth) -> Bool { lhs.id < rhs.id }

    private static var titleFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = gregorian
        formatter.timeZone = gregorian.timeZone
        formatter.locale = posix
        formatter.dateFormat = "MMMM yyyy"
        return formatter
    }
}

/// Starting content for each kind of generated page.
enum Templates {
    /// What an unwritten page starts with.
    static func page(_ page: Page, today: Day) -> String {
        switch page {
        case .daily(let day): return daily(day)
        case .monthly(let month): return monthly(month)
        case .future: return future(startingAfter: today.yearMonth)
        case .collection(let name): return "# \(name)\n\n"
        }
    }

    static func daily(_ day: Day) -> String {
        "# \(day.title)\n\n"
    }

    static func monthly(_ month: YearMonth) -> String {
        let calendar = month.days
            .map { String(format: "%02d", $0.day) + " " + $0.weekdayAbbreviation }
            .joined(separator: "\n")
        return "# \(month.title)\n\n## Calendar\n\n\(calendar)\n\n## Tasks\n\n"
    }

    static let futureLogTitle = "# Future Log"

    static func future(startingAfter month: YearMonth) -> String {
        let sections = (1...6).map { "## \(month.adding(months: $0).title)\n\n" }
        return "\(futureLogTitle)\n\n" + sections.joined()
    }
}
