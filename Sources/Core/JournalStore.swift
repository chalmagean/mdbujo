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
    private let cloud: CloudFiles
    /// Set when a page couldn't be read because it isn't downloaded yet.
    var isAwaitingDownloads = false

    init(root: URL, cloud: CloudFiles = ICloudFiles()) {
        self.root = root
        self.cloud = cloud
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
        let url = url(for: page)
        return fileManager.fileExists(atPath: url.path) || hasPlaceholder(url)
    }

    /// Whether the folder already holds a journal.
    var isJournal: Bool {
        exists(.future) || [dailyFolder, monthlyFolder].contains { fileManager.fileExists(atPath: $0.path) }
    }

    /// iCloud can stand a hidden ".2026-12-02.md.icloud" in for a file it hasn't downloaded.
    private func hasPlaceholder(_ url: URL) -> Bool {
        let name = ".\(url.lastPathComponent).icloud"
        return fileManager.fileExists(atPath: url.deletingLastPathComponent().appendingPathComponent(name).path)
    }

    /// The page's text, or "" if it doesn't exist or can't be read. Only for showing: text that
    /// will be changed and written back must come from `contents(of:)`.
    func read(_ page: Page) -> String {
        (try? contents(of: page)) ?? ""
    }

    /// The page's text, or nil if it doesn't exist yet. Throws if it exists but can't be read.
    func contents(of page: Page) throws -> String? {
        try contents(at: url(for: page))
    }

    private func contents(at url: URL) throws -> String? {
        let isPlaceholder = hasPlaceholder(url)
        guard isPlaceholder || fileManager.fileExists(atPath: url.path) else { return nil }
        let state = isPlaceholder ? .missing : cloud.downloadState(of: url)
        if state != .current { cloud.startDownload(url) }
        guard state != .missing else {
            isAwaitingDownloads = true
            throw NotDownloadedError()
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    /// Asks iCloud for pages changed on another device. Until they're downloaded their files keep
    /// their old text and date, so nothing else shows they've changed. Safe on any thread.
    func requestNewerVersions() {
        for url in allPages().map(url(for:)) where cloud.downloadState(of: url) == .outdated {
            cloud.startDownload(url)
        }
    }

    func modificationDate(of page: Page) -> Date? {
        try? fileManager.attributesOfItem(atPath: url(for: page).path)[.modificationDate] as? Date
    }

    func write(_ text: String, to page: Page) throws {
        try coordinateWrite(to: page) { try replace($0, with: text) }
    }

    /// Saves an edited page and returns what was written: `text`, plus anything another device
    /// or app changed in the file since it had `base` in it.
    func save(_ text: String, to page: Page, base: String) throws -> String {
        var saved = text
        try update(page) { current in
            if let current { saved = LineMerge.merge(base: base, mine: text, theirs: current) }
            return saved
        }
        return saved
    }

    /// Changes a page based on the text it has now (nil if it doesn't exist yet).
    private func update(_ page: Page, _ change: (String?) throws -> String) throws {
        try coordinateWrite(to: page) { url in
            let current = try contents(at: url)
            let updated = try change(current)
            if updated != current { try replace(url, with: updated) }
        }
    }

    private func coordinateWrite(to page: Page, _ body: (URL) throws -> Void) throws {
        let url = url(for: page)
        try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try cloud.coordinateWrite(at: url, body)
    }

    private func replace(_ url: URL, with text: String) throws {
        #if os(macOS)
        let folder = url.deletingLastPathComponent()

        // Atomic save: write a hidden temp file next to the page, then rename it over the page,
        // so a crash mid-write never leaves a half-written journal page.
        let temp = folder.appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString).tmp")
        try Data(text.utf8).write(to: temp)
        guard Darwin.rename(temp.path, url.path) == 0 else {
            let error = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            try? fileManager.removeItem(at: temp)
            throw error
        }
        #else
        // The folder belongs to iCloud Drive: keep temporary files out of it, and replace the page
        // in a way that keeps it the same file to iCloud
        let folder = try fileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: url, create: true)
        defer { try? fileManager.removeItem(at: folder) }
        let temp = folder.appendingPathComponent(url.lastPathComponent)
        try Data(text.utf8).write(to: temp)
        if fileManager.fileExists(atPath: url.path) {
            _ = try fileManager.replaceItemAt(url, withItemAt: temp)
        } else {
            try fileManager.moveItem(at: temp, to: url)
        }
        #endif
    }

    func delete(_ page: Page) throws {
        try fileManager.removeItem(at: url(for: page))
    }

    func rename(collection oldName: String, to newName: String) throws {
        try fileManager.moveItem(at: url(for: .collection(oldName)), to: url(for: .collection(newName)))
    }

    // MARK: - Other devices' versions

    /// Merges the versions of a page that iCloud couldn't choose between. Returns whether there were any.
    @discardableResult
    func mergeConflicts(in page: Page) throws -> Bool {
        guard !cloud.conflictVersions(of: url(for: page)).isEmpty else { return false }
        try coordinateWrite(to: page) { url in
            guard let current = try contents(at: url) else { return }
            let versions = cloud.conflictVersions(of: url)
            let merged = try versions.reduce(current) { LineMerge.union($0, try $1.read()) }
            if merged != current { try replace(url, with: merged) }
            versions.forEach { $0.resolve() }
        }
        return true
    }

    func mergeAllConflicts() {
        for page in allPages() { _ = try? mergeConflicts(in: page) }
    }

    /// When two devices each create the same page, iCloud keeps both and calls one "2026-12-02 2.md".
    /// Merges those into the page they belong to. Returns whether there were any.
    @discardableResult
    func mergeCopies() -> Bool {
        var merged = false
        for folder in [dailyFolder, monthlyFolder, root] {
            for name in markdownNames(in: folder) {
                guard let suffix = name.range(of: " [0-9]+$", options: .regularExpression),
                      let page = page(for: folder.appendingPathComponent("\(name[..<suffix.lowerBound]).md"))
                else { continue }
                let copy = folder.appendingPathComponent("\(name).md")
                do {
                    guard let text = try contents(at: copy) else { continue }
                    try update(page) { current in current.map { LineMerge.union($0, text) } ?? text }
                    try cloud.coordinateWrite(at: copy) { try fileManager.removeItem(at: $0) }
                    merged = true
                } catch {
                    NSLog("MDBujo couldn't merge \(copy.lastPathComponent): \(error)")
                }
            }
        }
        return merged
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

    /// Collections that still have open tasks, with how many.
    func collectionTaskCounts() -> [String: Int] {
        var counts: [String: Int] = [:]
        for name in collections() {
            let count = Migration.openTaskCount(in: read(.collection(name)))
            if count > 0 { counts[name] = count }
        }
        return counts
    }

    func collections() -> [String] {
        markdownNames(in: collectionsFolder).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func markdownNames(in folder: URL) -> [String] {
        let files = (try? fileManager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        let names = files.compactMap { file -> String? in
            var name = file.lastPathComponent
            if name.hasPrefix("."), name.hasSuffix(".md.icloud") { name = String(name.dropFirst().dropLast(7)) }
            return name.hasSuffix(".md") && !name.hasPrefix(".") ? String(name.dropLast(3)) : nil
        }
        return Array(Set(names))
    }

    /// Every page's file and when it last changed: differs once anything in the journal has.
    func fingerprint() -> [String: Date] {
        var dates: [String: Date] = [:]
        for folder in [dailyFolder, monthlyFolder, collectionsFolder, root] {
            let files = (try? fileManager.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
            for file in files where file.pathExtension == "md" {
                let values = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                dates["\(folder.lastPathComponent)/\(file.lastPathComponent)"] = values?.contentModificationDate
            }
        }
        return dates
    }

    /// Everything a sidebar lists.
    struct Index: Equatable {
        var days: [Day] = []
        var months: [YearMonth] = []
        var collections: [String] = []
        var people: [Person] = []
        var waiting = 0
        /// Open tasks on today's page, in this month's log, and left on earlier days.
        var todayTasks = 0
        var monthTasks = 0
        var openTasks: [Day: Int] = [:]
        /// Open tasks in each collection that has any.
        var collectionTasks: [String: Int] = [:]

        fileprivate var today: Day?
        fileprivate var fingerprint: [String: Date] = [:]
        fileprivate var isIncomplete = false
    }

    /// Reads the index, or returns `last` if nothing in the journal has changed since.
    func index(today: Day, unlessSameAs last: Index?) -> Index {
        let fingerprint = fingerprint()
        if let last, last.today == today, last.fingerprint == fingerprint, !last.isIncomplete { return last }

        let wasAwaitingDownloads = isAwaitingDownloads
        isAwaitingDownloads = false
        var index = Index(days: dailyDays(), months: months(), collections: collections(), people: people(), waiting: waitingCount(),
                          todayTasks: Migration.openTaskCount(in: read(.daily(today))),
                          monthTasks: Migration.openTaskCount(in: read(.monthly(today.yearMonth)), underHeading: "## Tasks"),
                          openTasks: openTaskCounts(before: today),
                          collectionTasks: collectionTaskCounts())
        index.today = today
        index.fingerprint = fingerprint
        index.isIncomplete = isAwaitingDownloads
        isAwaitingDownloads = isAwaitingDownloads || wasAwaitingDownloads
        return index
    }

    // MARK: - Migration

    /// Brings the journal up to date for `today`: creates today's page, this month's log and
    /// the future log, and rolls open tasks from earlier months forward. Daily pages are not
    /// migrated automatically.
    /// Returns whether any file changed.
    @discardableResult
    func runMigrations(today: Day) -> Bool {
        var changed = mergeCopies()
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

        // Read every source before writing anything: if one can't be read, its tasks would be left behind
        var carried: [String] = []
        var sources: [(page: Page, updated: String)] = []
        for earlier in months().reversed() where earlier < month {
            let result = Migration.extractOpenTasks(from: try contents(of: .monthly(earlier)) ?? "")
            guard !result.carried.isEmpty else { continue }
            sources.append((.monthly(earlier), result.updated))
            carried += result.carried
        }

        if let future = try contents(of: .future) {
            let result = FutureLog.extract(month: month, from: future)
            if !result.carried.isEmpty {
                sources.append((.future, result.updated))
                carried += result.carried
            }
        }

        var text = Templates.monthly(month)
        if !carried.isEmpty { text = Migration.insert(carried, into: text, underHeading: "## Tasks") }
        // The new month first, so tasks are never marked as moved without being there
        try write(text, to: .monthly(month))
        for source in sources { try write(source.updated, to: source.page) }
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
            try update(.daily(day)) { Migration.append(lines, to: $0 ?? Templates.daily(day)) }
        case .month(let month) where exists(.monthly(month)):
            try update(.monthly(month)) { insertAtEndOfTasks(lines, in: $0 ?? Templates.monthly(month)) }
        case .month(let month):
            try update(.future) { FutureLog.add(lines, month: month, to: $0 ?? "") }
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
    /// typed shortcuts (`- note`, `o event`, `x done`, `[ ] task`) become their BuJo symbols.
    func quickCapture(_ entry: String, today: Day) throws {
        let trimmed = entry.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        let line: String
        if let task = LineEditing.convertingCheckbox(trimmed) {
            line = task
        } else if let parsed = BulletLine.parse(trimmed) {
            line = parsed.rendered
        } else if let space = trimmed.firstIndex(of: " "),
                  let prefix = LineEditing.substitution(forTypedLine: String(trimmed[..<space])) {
            line = prefix + trimmed[trimmed.index(after: space)...]
        } else {
            line = "• " + trimmed
        }

        try update(.daily(today)) { Migration.append([line], to: $0 ?? Templates.daily(today)) }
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
