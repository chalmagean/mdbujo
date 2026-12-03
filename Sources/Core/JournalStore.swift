import Foundation

/// A page of the journal.
enum Page: Hashable {
    case daily(Day)
    case monthly(YearMonth)
    case future
    case collection(String)

    var title: String {
        switch self {
        case .daily(let day): return day.title
        case .monthly(let month): return month.title
        case .future: return "Future Log"
        case .collection(let name): return name
        }
    }
}

/// Where a scheduled task should go.
enum ScheduleTarget: Equatable {
    case day(Day)
    case month(YearMonth)

    var label: String {
        switch self {
        case .day(let day): return day.id
        case .month(let month): return month.title
        }
    }

    /// Reads a label back: "2027-01-15" or "January 2027".
    init?(label: String) {
        if let day = Day(id: label) {
            self = .day(day)
        } else if let month = YearMonth(title: label) {
            self = .month(month)
        } else {
            return nil
        }
    }

    /// Where an entry such as "< Renew the domain → 2027-01-15" points, and the label's range in the line.
    static func pointed(in line: String) -> (target: ScheduleTarget, range: NSRange)? {
        guard BulletLine.parse(line) != nil,
              let arrow = line.range(of: " → ", options: .backwards) else { return nil }
        let label = line[arrow.upperBound...]
        guard let target = ScheduleTarget(label: String(label)) else { return nil }
        return (target, NSRange(label.startIndex..<label.endIndex, in: line))
    }
}

struct SearchHit: Hashable {
    let page: Page
    let lineIndex: Int
    let line: String
}

/// Waiting entries that mention one person, or (with no person) those that mention no one.
struct WaitingGroup: Equatable {
    let person: String?
    let entries: [SearchHit]
}

/// The journal on disk: plain Markdown files in a folder.
///
///     <chosen folder>/
///       daily/2026-12-02.md
///       monthly/2026-12.md
///       future.md
///       collections/Reading list.md
final class JournalStore {
    let root: URL
    private let fileManager = FileManager.default

    init(root: URL) {
        self.root = root
    }

    // MARK: - Locations

    var dailyFolder: URL { root.appendingPathComponent("daily") }
    var monthlyFolder: URL { root.appendingPathComponent("monthly") }
    var collectionsFolder: URL { root.appendingPathComponent("collections") }
    var futureURL: URL { root.appendingPathComponent("future.md") }

    func url(for page: Page) -> URL {
        switch page {
        case .daily(let day): return dailyFolder.appendingPathComponent("\(day.id).md")
        case .monthly(let month): return monthlyFolder.appendingPathComponent("\(month.id).md")
        case .future: return futureURL
        case .collection(let name): return collectionsFolder.appendingPathComponent("\(name).md")
        }
    }

    func page(for url: URL) -> Page? {
        guard url.pathExtension == "md" else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        let folder = url.deletingLastPathComponent().standardizedFileURL.path
        switch folder {
        case dailyFolder.standardizedFileURL.path: return Day(id: name).map(Page.daily)
        case monthlyFolder.standardizedFileURL.path: return YearMonth(id: name).map(Page.monthly)
        case collectionsFolder.standardizedFileURL.path: return .collection(name)
        case root.standardizedFileURL.path: return name == "future" ? .future : nil
        default: return nil
        }
    }

    // MARK: - Reading and writing

    func exists(_ page: Page) -> Bool {
        fileManager.fileExists(atPath: url(for: page).path)
    }

    /// The page's text, or "" if it doesn't exist yet.
    func read(_ page: Page) -> String {
        (try? String(contentsOf: url(for: page), encoding: .utf8)) ?? ""
    }

    func modificationDate(of page: Page) -> Date? {
        try? fileManager.attributesOfItem(atPath: url(for: page).path)[.modificationDate] as? Date
    }

    func write(_ text: String, to page: Page) throws {
        let url = url(for: page)
        let folder = url.deletingLastPathComponent()
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)

        // Atomic save: write a hidden temp file next to the page, then rename it over the page,
        // so a crash mid-write never leaves a half-written journal page.
        let temp = folder.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        try Data(text.utf8).write(to: temp)
        guard Darwin.rename(temp.path, url.path) == 0 else {
            let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            try? fileManager.removeItem(at: temp)
            throw error
        }
    }

    func delete(_ page: Page) throws {
        try fileManager.removeItem(at: url(for: page))
    }

    func rename(collection oldName: String, to newName: String) throws {
        try fileManager.moveItem(at: url(for: .collection(oldName)), to: url(for: .collection(newName)))
    }

    // MARK: - Listing

    /// Daily pages, newest first.
    func dailyDays() -> [Day] {
        markdownNames(in: dailyFolder).compactMap(Day.init(id:)).sorted(by: >)
    }

    /// Monthly logs, newest first.
    func months() -> [YearMonth] {
        markdownNames(in: monthlyFolder).compactMap(YearMonth.init(id:)).sorted(by: >)
    }

    /// Days before `today` that still have open tasks, with how many: the ones left to migrate.
    func openTaskCounts(before today: Day) -> [Day: Int] {
        var counts: [Day: Int] = [:]
        for day in dailyDays() where day < today {
            let count = Migration.openTaskCount(in: read(.daily(day)))
            if count > 0 { counts[day] = count }
        }
        return counts
    }

    func collections() -> [String] {
        markdownNames(in: collectionsFolder).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func markdownNames(in folder: URL) -> [String] {
        let files = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "md" }.map { $0.deletingPathExtension().lastPathComponent }
    }

    // MARK: - Migration

    /// Brings the journal up to date for `today`: creates today's page, this month's log and
    /// the future log, and rolls open tasks from earlier months forward. Daily pages are not
    /// migrated automatically.
    /// Returns whether any file changed.
    @discardableResult
    func runMigrations(today: Day) -> Bool {
        var changed = false
        do {
            changed = try migrateMonths(into: today.yearMonth) || changed
            if !exists(.future) {
                try write(Templates.future(startingAfter: today.yearMonth), to: .future)
                changed = true
            }
            changed = try createToday(today) || changed
        } catch {
            NSLog("MDBujo migration failed: \(error)")
        }
        return changed
    }

    /// Creates today's page if it doesn't exist yet. Open tasks on earlier days are left
    /// where they are, to be carried forward by hand with their context.
    private func createToday(_ today: Day) throws -> Bool {
        guard !exists(.daily(today)) else { return false }
        try write(Templates.daily(today), to: .daily(today))
        return true
    }

    /// A new month's log is created once, pulling open tasks from earlier monthly logs and
    /// that month's entries from the future log.
    private func migrateMonths(into month: YearMonth) throws -> Bool {
        guard !exists(.monthly(month)) else { return false }

        var carried: [String] = []
        for earlier in months().reversed() where earlier < month {
            let result = Migration.extractOpenTasks(from: read(.monthly(earlier)))
            guard !result.carried.isEmpty else { continue }
            try write(result.updated, to: .monthly(earlier))
            carried += result.carried
        }

        if exists(.future) {
            let result = FutureLog.extract(month: month, from: read(.future))
            if !result.carried.isEmpty {
                try write(result.updated, to: .future)
                carried += result.carried
            }
        }

        var text = Templates.monthly(month)
        if !carried.isEmpty { text = Migration.insert(carried, into: text, underHeading: "## Tasks") }
        try write(text, to: .monthly(month))
        return true
    }

    // MARK: - Scheduling and capture

    /// The page a scheduled task lands on: the day, the month's log if it has started, or the future log.
    func page(for target: ScheduleTarget) -> Page {
        switch target {
        case .day(let day): return .daily(day)
        case .month(let month): return exists(.monthly(month)) ? .monthly(month) : .future
        }
    }

    /// Puts task lines on a future day's page, the month's log if it has started, or the future log.
    func schedule(_ lines: [String], to target: ScheduleTarget) throws {
        switch target {
        case .day(let day):
            let page = Page.daily(day)
            let text = exists(page) ? read(page) : Templates.daily(day)
            try write(Migration.append(lines, to: text), to: page)
        case .month(let month) where exists(.monthly(month)):
            let text = read(.monthly(month))
            try write(insertAtEndOfTasks(lines, in: text), to: .monthly(month))
        case .month(let month):
            try write(FutureLog.add(lines, month: month, to: read(.future)), to: .future)
        }
    }

    /// Adds lines at the end of a monthly log's `## Tasks` section.
    private func insertAtEndOfTasks(_ newLines: [String], in text: String) -> String {
        var lines = text.components(separatedBy: "\n")
        guard let heading = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "## Tasks" }) else {
            return Migration.insert(newLines, into: text, underHeading: "## Tasks")
        }
        let sectionEnd = CodeBlocks.masked(lines)[(heading + 1)...].firstIndex { $0.hasPrefix("#") } ?? lines.count
        let lastContent = lines[(heading + 1)..<sectionEnd].lastIndex { !isBlank($0) } ?? heading + 1
        lines.insert(contentsOf: newLines, at: lastContent + 1)
        return lines.joined(separator: "\n")
    }

    /// Appends a quickly captured entry to today's page. Plain text becomes a task;
    /// typed shortcuts (`- note`, `o event`, `x done`) become their BuJo symbols.
    func quickCapture(_ entry: String, today: Day) throws {
        let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let line: String
        if let parsed = BulletLine.parse(trimmed) {
            line = parsed.rendered
        } else if let space = trimmed.firstIndex(of: " "),
                  let prefix = LineEditing.substitution(forTypedLine: String(trimmed[..<space])) {
            line = prefix + trimmed[trimmed.index(after: space)...]
        } else {
            line = "• " + trimmed
        }

        let page = Page.daily(today)
        let text = exists(page) ? read(page) : Templates.daily(today)
        try write(Migration.append([line], to: text), to: page)
    }

    // MARK: - Search

    /// Lines containing `query`. A query that is just "@Name" finds the lines mentioning that
    /// person, and not @Names or plain "Name".
    func search(_ query: String, limit: Int = 500) -> [SearchHit] {
        let needle = query.trimmingCharacters(in: .whitespaces)
        guard !needle.isEmpty else { return [] }

        let matches: (String) -> Bool
        let person = Mentions.person(inQuery: needle)
        if let person {
            let key = Mentions.key(person)
            matches = { line in Mentions.names(in: line).contains { Mentions.key($0) == key } }
        } else {
            matches = { line in line.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }

        var hits: [SearchHit] = []
        for page in allPages() where exists(page) {
            let lines = read(page).components(separatedBy: "\n")
            // Text is found in code too, but an "@State" there isn't a person
            let searched = person == nil ? lines : CodeBlocks.masked(lines)
            for (index, line) in lines.enumerated() where matches(searched[index]) {
                hits.append(SearchHit(page: page, lineIndex: index, line: line))
                if hits.count >= limit { return hits }
            }
        }
        return hits
    }

    /// Everyone mentioned with @Name, by name, with how many pages mention them.
    /// A person is shown with the spelling used most often.
    func people() -> [Person] {
        // Per person: how often each spelling is used, and how many pages mention them
        var spellings: [String: [String: Int]] = [:]
        var pageCounts: [String: Int] = [:]
        for page in allPages() where exists(page) {
            var onThisPage = Set<String>()
            for name in Mentions.names(in: CodeBlocks.masked(read(page))) {
                let key = Mentions.key(name)
                spellings[key, default: [:]][name, default: 0] += 1
                onThisPage.insert(key)
            }
            onThisPage.forEach { pageCounts[$0, default: 0] += 1 }
        }
        return spellings.map { key, uses in
            // Most used spelling; ties go to the alphabetically first, so the result is stable
            let name = uses.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }!.key
            return Person(name: name, pageCount: pageCounts[key] ?? 0)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: - Waiting

    /// Open waiting entries (`~`) grouped by the people they mention, by name, newest pages
    /// first within each. An entry mentioning two people is under both; those mentioning no
    /// one come last, with no person.
    func waiting() -> [WaitingGroup] {
        let entries = waitingEntries()
        guard !entries.isEmpty else { return [] }

        // Each person's name as the People list spells it
        let spelled = Dictionary(people().map { (Mentions.key($0.name), $0.name) }, uniquingKeysWith: { first, _ in first })

        var byPerson: [String: [SearchHit]] = [:]
        var mentioningNoOne: [SearchHit] = []
        for entry in entries {
            let keys = Set(Mentions.names(in: entry.line).map(Mentions.key))
            if keys.isEmpty { mentioningNoOne.append(entry) }
            keys.forEach { byPerson[$0, default: []].append(entry) }
        }

        var groups = byPerson
            .map { key, entries in (name: spelled[key] ?? key, entries: entries) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .map { WaitingGroup(person: $0.name, entries: $0.entries) }
        if !mentioningNoOne.isEmpty { groups.append(WaitingGroup(person: nil, entries: mentioningNoOne)) }
        return groups
    }

    /// How many open waiting entries the journal has.
    func waitingCount() -> Int {
        waitingEntries().count
    }

    private func waitingEntries() -> [SearchHit] {
        var entries: [SearchHit] = []
        for page in allPages() where exists(page) {
            for (index, line) in CodeBlocks.masked(read(page).components(separatedBy: "\n")).enumerated()
            where BulletLine.parse(line)?.bullet == .waiting {
                entries.append(SearchHit(page: page, lineIndex: index, line: line))
            }
        }
        return entries
    }

    /// Every page: days newest first, monthly logs, the future log, then collections.
    private func allPages() -> [Page] {
        dailyDays().map(Page.daily) + months().map(Page.monthly) + [.future] + collections().map(Page.collection)
    }
}
