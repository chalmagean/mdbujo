import AppKit
import SwiftUI

/// A task waiting for the user to pick where to schedule it.
struct PendingSchedule: Identifiable {
    let id = UUID()
    let lines: [String]
    /// Marks the source lines as scheduled in the editor once a target is chosen.
    let markSource: (ScheduleTarget) -> Void
}

/// Lines from across the journal that the detail pane can list in place of a page.
enum Listing: Equatable {
    /// Open waiting entries.
    case waiting
    /// What the search field finds (a person's mentions, for "@Name").
    case search
}

/// Somewhere the detail pane can show, for Back and Forward.
enum Place: Equatable {
    case page(Page)
    case waiting
    case search(String)
}

/// State for one journal window.
@MainActor
final class JournalModel: ObservableObject {
    let store: JournalStore
    let name: String

    @Published private(set) var page: Page
    @Published private(set) var today: Day
    @Published private(set) var days: [Day] = []
    @Published private(set) var months: [YearMonth] = []
    @Published private(set) var collections: [String] = []
    /// Past days with open tasks still to migrate, and how many.
    @Published private(set) var openTaskCounts: [Day: Int] = [:]
    /// Collections with open tasks, and how many.
    @Published private(set) var collectionTaskCounts: [String: Int] = [:]
    /// Open tasks on today's page.
    @Published private(set) var todayTaskCount = 0
    /// Open tasks in this month's log, under `## Tasks`.
    @Published private(set) var monthTaskCount = 0
    /// Everyone mentioned with @Name in the journal.
    @Published private(set) var people: [Person] = []
    /// Open waiting entries (`~`), by person.
    @Published private(set) var waiting: [WaitingGroup] = []
    /// What the detail pane lists in place of the editor, if anything.
    @Published private(set) var listing: Listing?
    /// Where the window has been, for Back and Forward.
    @Published private var history = NavigationHistory<Place>()
    /// Set while going back or forward, so that move isn't recorded as a new visit.
    private var isMovingThroughHistory = false
    @Published var searchText = "" { didSet { searchTextDidChange() } }
    @Published private(set) var searchResults: [SearchHit] = []
    /// Whether the toolbar's journal search field has the keyboard (⌥⌘F puts it there).
    @Published var isSearchFocused = false
    @Published var pendingSchedule: PendingSchedule?
    @Published var isCreatingCollection = false
    @Published var errorMessage: String?
    /// Whether the editor checks (and corrects) spelling; remembered for each journal.
    @Published var checksSpelling: Bool {
        didSet { WindowSession.session.setChecksSpelling(checksSpelling, for: store.root.standardizedFileURL.path) }
    }

    /// Changes whenever the editor must replace its contents with `text`.
    @Published private(set) var loadToken = UUID()
    /// A line the editor should reveal and select after the next load.
    private(set) var lineToReveal: Int?

    /// The current page's text; kept un-published so typing doesn't re-render SwiftUI.
    private(set) var text = ""
    private var isDirty = false
    /// The page's text when last loaded or saved: what edits made elsewhere are compared with.
    private var savedText = ""
    /// Whether the page exists but can't be read, e.g. because iCloud hasn't downloaded it yet.
    @Published private(set) var isUnavailable = false
    /// Shows `text` in the editor right away, keeping the caret where it is. Waiting for SwiftUI's
    /// next update would let a keystroke in between bring the old text back.
    var replaceEditorText: (() -> Void)?
    private var savedModificationDate: Date?
    /// The journal's files when the sidebar's lists were last read.
    private var listedFingerprint: [String: Date] = [:]
    /// Who the page mentioned when last loaded or saved, to tell when the people list needs a rescan.
    private var savedMentions: Set<String> = []
    /// The page's waiting entries when last loaded or saved, to tell when the waiting list needs a rescan.
    private var savedWaiting: [String] = []
    private var saveWork: DispatchWorkItem?

    /// Open journals by root path, so quick capture and app quit can reach them.
    private static var live: [String: WeakModel] = [:]

    init(root: URL) {
        store = JournalStore(root: root)
        name = JournalModel.displayName(for: root)
        checksSpelling = WindowSession.session.checksSpelling(for: root.standardizedFileURL.path)
        today = Day.today()
        page = .daily(Day.today())

        store.mergeAllConflicts()
        store.runMigrations(today: today)
        refreshLists()
        load(.daily(today))
        JournalModel.live[root.standardizedFileURL.path] = WeakModel(model: self)
        RecentJournals.add(root)
    }

    /// "Acme Corp" for `~/Clients/Acme Corp/Journal`, otherwise the folder's own name.
    static func displayName(for root: URL) -> String {
        root.lastPathComponent == "Journal"
            ? root.deletingLastPathComponent().lastPathComponent
            : root.lastPathComponent
    }

    static func liveModel(for root: URL) -> JournalModel? {
        live[root.standardizedFileURL.path]?.model
    }

    /// Paths of the journals open in a window.
    static var openPaths: Set<String> {
        Set(live.filter { $0.value.model != nil }.keys)
    }

    static func flushAll() {
        live.values.forEach { $0.model?.flush() }
    }

    // MARK: - Navigation

    func open(_ target: Page, revealing line: Int? = nil) {
        let from = currentPlace
        flush()
        guard !isDirty else { return }   // it couldn't be saved: leaving the page would lose it
        if from != .page(target) { remember(from) }
        // Going to a page leaves any listing; the search is done with too
        withoutRecording { if !searchText.isEmpty { searchText = "" } }
        listing = nil
        load(target, revealing: line)
    }

    /// Lists the open waiting entries in place of the editor.
    func showWaiting() {
        if listing != .waiting { remember(currentPlace) }
        flush()
        withoutRecording { if !searchText.isEmpty { searchText = "" } }
        listing = .waiting
    }

    // MARK: - Back and forward

    /// What the detail pane shows now.
    var currentPlace: Place {
        switch listing {
        case .waiting: return .waiting
        case .search: return .search(searchText)
        case nil: return .page(page)
        }
    }

    var canGoBack: Bool { history.canGoBack }
    var canGoForward: Bool { history.canGoForward }

    func goBack() {
        var trial = history
        guard let place = trial.back(from: currentPlace), show(place) else { return }
        history = trial
    }

    func goForward() {
        var trial = history
        guard let place = trial.forward(from: currentPlace), show(place) else { return }
        history = trial
    }

    /// Shows a place from the history without recording it; false if the page couldn't be left.
    private func show(_ place: Place) -> Bool {
        flush()
        guard !isDirty else { return false }   // it couldn't be saved: leaving the page would lose it
        isMovingThroughHistory = true
        defer { isMovingThroughHistory = false }
        switch place {
        case .page(let target):
            if !searchText.isEmpty { searchText = "" }
            listing = nil
            load(target)
        case .waiting:
            showWaiting()
        case .search(let query):
            searchText = query
        }
        return true
    }

    private func remember(_ place: Place) {
        guard !isMovingThroughHistory else { return }
        history.leave(place)
    }

    private func withoutRecording(_ change: () -> Void) {
        let wasMoving = isMovingThroughHistory
        isMovingThroughHistory = true
        change()
        isMovingThroughHistory = wasMoving
    }

    func goToday() { open(.daily(today)) }

    /// Follows a scheduled task to the page it was sent to.
    func open(_ target: ScheduleTarget) { open(store.page(for: target)) }

    func goToDay(offset: Int) {
        guard case .daily(let day) = page else {
            open(.daily(today.adding(days: offset)))
            return
        }
        open(.daily(day.adding(days: offset)))
    }

    var currentDay: Day? {
        if case .daily(let day) = page { return day }
        return nil
    }

    private func load(_ target: Page, revealing line: Int? = nil) {
        page = target
        lineToReveal = line
        readPage()
        loadToken = UUID()
    }

    /// Picks up the current page's changes on disk, keeping the caret where it is.
    private func reload() {
        readPage()
        loadToken = UUID()
        replaceEditorText?()
    }

    private func readPage() {
        _ = try? store.mergeConflicts(in: page)
        // Before reading, so a change made meanwhile is noticed later
        savedModificationDate = store.modificationDate(of: page)
        do {
            // A new page is only saved once the user types
            text = try store.contents(of: page) ?? Templates.page(page, today: today)
            isUnavailable = false
        } catch {
            text = ""
            isUnavailable = true
            retryUnavailablePage()
        }
        isDirty = false
        savedText = text
        savedMentions = mentionKeys(in: text)
        savedWaiting = waitingLines(in: text)
    }

    private func retryUnavailablePage() {
        let wanted = page
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, self.isUnavailable, self.page == wanted else { return }
            self.load(wanted, revealing: self.lineToReveal)
        }
    }

    func consumeLineToReveal() -> Int? {
        defer { lineToReveal = nil }
        return lineToReveal
    }

    // MARK: - Editing and saving

    func textDidChange(_ newText: String) {
        text = newText
        isDirty = true
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.flush() }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func flush() {
        saveWork?.cancel()
        saveWork = nil
        guard isDirty else { return }
        do {
            let saved = try store.save(text, to: page, base: savedText)
            isDirty = false
            savedText = saved
            savedModificationDate = store.modificationDate(of: page)
            if saved != text {
                // Another device changed the page too
                text = saved
                loadToken = UUID()
                replaceEditorText?()
            }
            refreshListsIfNeeded()
            updateOpenTaskCount()
            updatePeopleIfMentionsChanged()
            updateWaitingIfChanged()
        } catch {
            errorMessage = "Couldn't save \(page.title): \(error.localizedDescription)"
        }
    }

    // MARK: - Keeping up with time and the disk

    /// Called periodically and when the app becomes active: handles a new day and
    /// edits made to the files by other apps.
    func tick() {
        // What this downloads is picked up by a later tick
        DispatchQueue.global(qos: .utility).async { [store] in store.requestNewerVersions() }

        let now = Day.today()
        if now != today {
            flush()
            let wasOnToday = page == .daily(today)
            today = now
            store.mergeAllConflicts()
            store.runMigrations(today: now)
            refreshLists()
            if wasOnToday, !isDirty { load(.daily(now)) } else { reloadIfChangedOnDisk() }
            return
        }
        if store.mergeCopies() || store.isAwaitingDownloads {
            store.runMigrations(today: now)
            refreshLists()
        } else if store.fingerprint() != listedFingerprint {
            refreshLists()
        }
        reloadIfChangedOnDisk()
    }

    private func reloadIfChangedOnDisk() {
        guard !isDirty, !isUnavailable, store.exists(page) else { return }
        let merged = (try? store.mergeConflicts(in: page)) ?? false
        if merged || store.modificationDate(of: page) != savedModificationDate {
            reload()
            refreshLists()
        }
    }

    func refreshLists() {
        store.isAwaitingDownloads = false   // set again if any page still is
        listedFingerprint = store.fingerprint()
        days = store.dailyDays()
        months = store.months()
        collections = store.collections()
        openTaskCounts = store.openTaskCounts(before: today)
        collectionTaskCounts = store.collectionTaskCounts()
        todayTaskCount = Migration.openTaskCount(in: store.read(.daily(today)))
        monthTaskCount = Migration.openTaskCount(in: store.read(.monthly(today.yearMonth)), underHeading: "## Tasks")
        people = store.people()
        waiting = store.waiting()
    }

    /// How many open waiting entries there are; an entry mentioning two people counts once.
    var waitingCount: Int {
        Set(waiting.flatMap(\.entries)).count
    }

    /// Rescans the journal for waiting entries only when the saved page's ones changed.
    private func updateWaitingIfChanged() {
        let lines = waitingLines(in: text)
        guard lines != savedWaiting else { return }
        savedWaiting = lines
        waiting = store.waiting()
    }

    private func waitingLines(in text: String) -> [String] {
        CodeBlocks.masked(text.components(separatedBy: "\n")).filter { BulletLine.parse($0)?.bullet == .waiting }
    }

    /// Rescans the journal for people only when the saved page gained or lost a mention.
    private func updatePeopleIfMentionsChanged() {
        let mentions = mentionKeys(in: text)
        guard mentions != savedMentions else { return }
        savedMentions = mentions
        people = store.people()
    }

    private func mentionKeys(in text: String) -> Set<String> {
        Set(Mentions.names(in: CodeBlocks.masked(text)).map(Mentions.key))
    }

    /// Keeps the current page's count in step with what was just saved, without rescanning every day.
    private func updateOpenTaskCount() {
        if page == .daily(today) {
            todayTaskCount = Migration.openTaskCount(in: text)
        } else if page == .monthly(today.yearMonth) {
            monthTaskCount = Migration.openTaskCount(in: text, underHeading: "## Tasks")
        } else if case .collection(let name) = page {
            let count = Migration.openTaskCount(in: text)
            if collectionTaskCounts[name] != (count > 0 ? count : nil) {
                collectionTaskCounts[name] = count > 0 ? count : nil
            }
        }
        guard case .daily(let day) = page, day < today else { return }
        let count = Migration.openTaskCount(in: text)
        if openTaskCounts[day] != (count > 0 ? count : nil) {
            openTaskCounts[day] = count > 0 ? count : nil
        }
    }

    private func refreshListsIfNeeded() {
        switch page {
        case .daily(let day) where !days.contains(day): refreshLists()
        case .monthly(let month) where !months.contains(month): refreshLists()
        default: break
        }
    }

    // MARK: - Collections

    func createCollection(named rawName: String) {
        let name = sanitized(rawName)
        guard !name.isEmpty else { return }
        flush()
        if !store.exists(.collection(name)) {
            try? store.write("# \(name)\n\n", to: .collection(name))
        }
        refreshLists()
        open(.collection(name))
    }

    func renameCollection(_ oldName: String, to rawName: String) {
        let name = sanitized(rawName)
        guard !name.isEmpty, name != oldName, !store.exists(.collection(name)) else { return }
        flush()
        guard !isDirty else { return }
        do {
            try store.rename(collection: oldName, to: name)
            history.update { $0 == .page(.collection(oldName)) ? .page(.collection(name)) : $0 }
            refreshLists()
            if page == .collection(oldName) { load(.collection(name)) }
        } catch {
            errorMessage = "Couldn't rename \(oldName): \(error.localizedDescription)"
        }
    }

    func deleteCollection(_ name: String) {
        if page == .collection(name) {
            saveWork?.cancel()
            isDirty = false
        }
        do {
            try store.delete(.collection(name))
            history.removeAll { $0 == .page(.collection(name)) }
            refreshLists()
            if page == .collection(name) { load(.daily(today)) }
        } catch {
            errorMessage = "Couldn't delete \(name): \(error.localizedDescription)"
        }
    }

    private func sanitized(_ name: String) -> String {
        name.components(separatedBy: CharacterSet(charactersIn: "/:\\")).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func revealInFinder() {
        flush()
        let url = store.exists(page) ? store.url(for: page) : store.root
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    // MARK: - Scheduling and capture

    func requestSchedule(lines: [String], markSource: @escaping (ScheduleTarget) -> Void) {
        guard !lines.isEmpty else { return }
        pendingSchedule = PendingSchedule(lines: lines, markSource: markSource)
    }

    func confirmSchedule(_ pending: PendingSchedule, to target: ScheduleTarget) {
        pendingSchedule = nil

        // The editor's copy of this page would overwrite what we add to the file
        let destination = store.page(for: target)
        guard destination != page else {
            errorMessage = "That task is already on \(page.title). Pick another day or month."
            return
        }

        do {
            // Save first: the target may be another page; marking the source edits this one
            flush()
            try store.schedule(pending.lines, to: target)
            pending.markSource(target)
            refreshLists()
        } catch {
            errorMessage = "Couldn't schedule: \(error.localizedDescription)"
        }
    }

    func quickCapture(_ entry: String) throws {
        flush()
        store.runMigrations(today: Day.today())
        try store.quickCapture(entry, today: Day.today())
        refreshLists()
        if page == .daily(Day.today()), !isDirty { reload() }
    }

    // MARK: - Search

    /// Lists the lines that mention a person, in place of the editor.
    func showMentions(of name: String) {
        let query = Mentions.written(name)
        guard currentPlace != .search(query) else { return }
        remember(currentPlace)
        withoutRecording { searchText = query }
    }

    /// The person being listed, when the search is just "@Name".
    var searchedPerson: String? { Mentions.person(inQuery: searchText) }

    /// Typing a search lists what it finds; clearing it goes back to the page it was over.
    private func searchTextDidChange() {
        flush()
        searchResults = store.search(searchText)
        if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
            // Starting a search leaves the page or list it was over; typing on refines the same search
            if listing != .search { remember(listing == .waiting ? .waiting : .page(page)) }
            listing = .search
        } else if listing == .search {
            listing = nil
        }
    }
}

private struct WeakModel {
    weak var model: JournalModel?
}

/// Recently opened journals, most recent first.
enum RecentJournals {
    private static let key = "recentJournals"

    static var all: [URL] {
        (UserDefaults.standard.stringArray(forKey: key) ?? [])
            .map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static var mostRecent: URL? { all.first }

    static func add(_ root: URL) {
        var paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        paths.removeAll { $0 == root.path }
        paths.insert(root.path, at: 0)
        UserDefaults.standard.set(Array(paths.prefix(15)), forKey: key)
    }

    static func remove(_ root: URL) {
        var paths = UserDefaults.standard.stringArray(forKey: key) ?? []
        paths.removeAll { $0 == root.path }
        UserDefaults.standard.set(paths, forKey: key)
    }

    /// Asks for a folder and returns it; the journal is kept directly in that folder.
    @MainActor
    static func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Open Journal"
        panel.message = "Choose the folder to keep the journal in."
        guard panel.runModal() == .OK, let folder = panel.url else { return nil }
        return folder
    }
}
