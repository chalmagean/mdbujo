import SwiftUI
import UIKit

/// The open journal on the iPhone. Files are only touched on a background queue, because iCloud
/// can keep a read or write waiting.
@MainActor
final class PhoneJournal: ObservableObject {
    enum Status { case loading, ready, unavailable }
    /// Lines from across the journal, shown over the page. Searching for "@Name" lists a person's mentions.
    enum Listing: Hashable { case search(String), waiting }

    let name: String
    let location: String
    @Published private(set) var today = Day.today()
    @Published private(set) var page = Page.daily(Day.today())
    /// Unavailable: the page exists but can't be read, e.g. because iCloud hasn't downloaded it yet.
    @Published private(set) var status = Status.loading
    /// What the sidebar lists.
    @Published private(set) var index = JournalStore.Index()
    /// Whether the current page has reached iCloud.
    @Published private(set) var upload = SyncStatus.Upload.notSaved
    @Published var listing: Listing?
    @Published var errorMessage: String?

    /// Changes whenever the editor must show another page.
    @Published private(set) var loadToken = UUID()
    /// Shows `text` in the editor right away, keeping the caret where it is.
    var replaceEditorText: (() -> Void)?
    var hideKeyboard: (() -> Void)?
    /// A line the editor should bring into view when it shows the page.
    var lineToReveal: Int?

    /// The page's text; kept un-published so typing doesn't re-render SwiftUI.
    private(set) var text = ""
    /// The text when last read or saved: what edits made elsewhere are compared with.
    private var savedText = ""
    private var saving: Task<Bool, Never>?
    private var nextSave: Task<Void, Never>?
    /// Whether the last save failed, so that's only reported once.
    private var saveFailed = false
    /// Counts edits, so a read that started before one doesn't undo it.
    private var edits = 0

    private let root: URL
    private let store: JournalStore
    private let disk = DispatchQueue(label: "app.mdbujo.disk")
    /// The last day the journal was brought up to date for.
    private var migratedDay: Day?
    private var isMigrating = false

    /// `root` must already be accessible; access ends with the journal.
    init(root: URL) {
        self.root = root
        name = root.lastPathComponent
        location = SyncStatus.location(of: root)
        store = JournalStore(root: root)
    }

    deinit { root.stopAccessingSecurityScopedResource() }

    // MARK: - Navigation

    func open(_ target: Page) {
        Task { await load(target) }
    }

    /// Opens a listed line where it was written.
    func open(_ hit: SearchHit) {
        Task {
            await load(hit.page, revealing: hit.lineIndex)
            listing = nil
        }
    }

    /// The listing written out as a page.
    func contents(of listing: Listing) async -> ListingPage? {
        await save()
        return try? await onDisk { store in
            switch listing {
            case .search(let query): return ListingPage.search(query, hits: store.search(query))
            case .waiting: return ListingPage.waiting(store.waiting())
            }
        }
    }

    /// Follows a scheduled task to the page it was sent to.
    func open(_ target: ScheduleTarget) {
        Task {
            if let page = try? await onDisk({ $0.page(for: target) }) { await load(page) }
        }
    }

    func goToDay(offset: Int) {
        if case .daily(let day) = page { open(.daily(day.adding(days: offset))) } else { open(.daily(today.adding(days: offset))) }
    }

    /// Leaves the current page only once it's saved.
    private func load(_ target: Page, revealing line: Int? = nil) async {
        saveFailed = false   // say so if it fails again: the page won't change
        let reading = await read(target)
        while isDirty {
            guard await save() else { return }
        }
        page = target
        lineToReveal = line
        show(reading)
    }

    // MARK: - Reading

    private struct Reading {
        /// nil if the page couldn't be read.
        let text: String?
        let index: JournalStore.Index
        let upload: SyncStatus.Upload
    }

    private func read(_ page: Page) async -> Reading {
        let (today, lastIndex) = (today, index)
        let reading = try? await onDisk { store in
            store.mergeCopies()
            _ = try? store.mergeConflicts(in: page)
            return Reading(text: try? store.contents(of: page) ?? Templates.page(page, today: today),
                           index: store.index(today: today, unlessSameAs: lastIndex),
                           upload: SyncStatus.upload(of: store.url(for: page)))
        }
        return reading ?? Reading(text: nil, index: index, upload: upload)
    }

    private func showStatus(_ reading: Reading) {
        if index != reading.index { index = reading.index }
        if upload != reading.upload { upload = reading.upload }
    }

    private func show(_ reading: Reading) {
        showStatus(reading)
        text = reading.text ?? ""
        savedText = text
        status = reading.text == nil ? .unavailable : .ready
        loadToken = UUID()
    }

    /// Picks up what changed on disk, and moves on to a new day.
    func refresh() async {
        let now = Day.today()
        if now != today {
            let wasOnToday = page == .daily(today)
            today = now
            if wasOnToday { await load(.daily(now)) }
        }
        if isDirty { await save() }

        let (page, edits) = (page, edits)
        let reading = await read(page)
        if page == self.page, edits == self.edits, !isDirty {
            if status != .ready {
                if reading.text != nil || status == .loading { show(reading) }
            } else if let new = reading.text, new != text {
                text = new
                savedText = new
                replaceEditorText?()
            }
        }
        if page == self.page { showStatus(reading) }
        await migrateIfNeeded()
    }

    /// Creates today's page and a new month's log. Only once iCloud's list of files is current:
    /// otherwise pages made on the Mac would look missing, and be made again.
    private func migrateIfNeeded() async {
        let day = today
        guard migratedDay != day, !isMigrating else { return }
        isMigrating = true
        defer { isMigrating = false }

        let folders = [root, store.dailyFolder, store.monthlyFolder, store.collectionsFolder]
        // Not on the disk queue: without a connection this can take a while, and saving mustn't wait
        let isListed = await withCheckedContinuation { continuation in
            DispatchQueue.global().async { continuation.resume(returning: ICloudFiles().updateListing(of: folders)) }
        }
        guard isListed else { return }

        let isDone = try? await onDisk { store in
            store.runMigrations(today: day)
            return store.exists(.monthly(day.yearMonth)) && store.exists(.daily(day))
        }
        if isDone == true { migratedDay = day }
    }

    // MARK: - Saving

    private var isDirty: Bool { text != savedText || saving != nil }

    func textDidChange(_ newText: String) {
        text = newText
        edits += 1
        nextSave?.cancel()
        nextSave = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { await save() }
        }
    }

    /// Saves the page, with other devices' changes merged in. Returns whether it's saved.
    /// One at a time: each save has to build on what the one before it wrote.
    @discardableResult
    func save() async -> Bool {
        while let saving { _ = await saving.value }
        guard text != savedText else { return true }
        let task = Task { () -> Bool in
            defer { saving = nil }
            return await write()
        }
        saving = task
        return await task.value
    }

    private func write() async -> Bool {
        let (page, sent, base) = (page, text, savedText)
        do {
            let saved = try await onDisk { try $0.save(sent, to: page, base: base) }
            saveFailed = false
            savedText = saved
            // There may have been more typing meanwhile
            let merged = LineMerge.merge(base: sent, mine: text, theirs: saved)
            if merged != text {
                text = merged
                replaceEditorText?()
            }
            return true
        } catch {
            if !saveFailed { errorMessage = "Couldn't save \(page.title). \(error.localizedDescription)" }
            saveFailed = true
            return false
        }
    }

    /// Runs on the disk queue, in order, and finishes even if you leave the app meanwhile.
    private func onDisk<T>(_ work: @escaping (JournalStore) throws -> T) async throws -> T {
        let store = store
        let background = BackgroundTime()
        defer { background.end() }
        return try await withCheckedThrowingContinuation { continuation in
            disk.async { continuation.resume(with: Result { try work(store) }) }
        }
    }
}

/// Time to finish a save after the app leaves the screen.
@MainActor
private final class BackgroundTime {
    private var id = UIBackgroundTaskIdentifier.invalid

    init() {
        id = UIApplication.shared.beginBackgroundTask(withName: "Save journal") { [weak self] in self?.end() }
    }

    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}
