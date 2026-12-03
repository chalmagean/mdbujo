import Foundation

private let dec2 = Day(year: 2026, month: 12, day: 2)
private let december = YearMonth(year: 2026, month: 12)
private let november = YearMonth(year: 2026, month: 11)

/// Stands in for iCloud: files can be missing their contents, or have conflicting versions.
private final class FakeCloud: CloudFiles {
    var undownloaded: Set<String> = []
    var outdated: Set<String> = []
    var requested: [String] = []
    var conflicts: [String: [String]] = [:]

    func downloadState(of url: URL) -> DownloadState {
        if undownloaded.contains(url.lastPathComponent) { return .missing }
        return outdated.contains(url.lastPathComponent) ? .outdated : .current
    }
    func startDownload(_ url: URL) { requested.append(url.lastPathComponent) }
    func conflictVersions(of url: URL) -> [ConflictVersion] {
        let name = url.lastPathComponent
        return (conflicts[name] ?? []).map { text in
            ConflictVersion(read: { text }, resolve: { self.conflicts[name]?.removeAll { $0 == text } })
        }
    }
    func coordinateWrite(at url: URL, _ body: (URL) throws -> Void) throws { try body(url) }
}

private func expectThrows(_ message: String, _ body: () throws -> Void) {
    do {
        try body()
        expect(false, "should have thrown: \(message)")
    } catch {}
}

let syncTests: [TestCase] = [
    TestCase(name: "a page that isn't downloaded is asked for, and never read as empty") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        expectEqual(try store.contents(of: .daily(dec2)), nil)
        try store.write("# Day\n\n• Mine\n", to: .daily(dec2))
        cloud.undownloaded = ["2026-12-02.md"]

        expectThrows("contents") { _ = try store.contents(of: .daily(dec2)) }
        expectEqual(cloud.requested, ["2026-12-02.md"])
        expect(store.isAwaitingDownloads)
    },
    TestCase(name: "nothing is added to or saved over a page that isn't downloaded") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        try store.write("# Day\n\n• Mine\n", to: .daily(dec2))
        try store.write("# Future Log\n\n• Later\n", to: .future)
        cloud.undownloaded = ["2026-12-02.md", "future.md"]

        expectThrows("capture") { try store.quickCapture("New", today: dec2) }
        expectThrows("schedule to a day") { try store.schedule(["• New"], to: .day(dec2)) }
        expectThrows("schedule to a month") { try store.schedule(["• New"], to: .month(YearMonth(year: 2027, month: 2))) }
        expectThrows("save") { _ = try store.save("New", to: .daily(dec2), base: "") }

        cloud.undownloaded = []
        expectEqual(store.read(.daily(dec2)), "# Day\n\n• Mine\n")
        expectEqual(store.read(.future), "# Future Log\n\n• Later\n")
    },
    TestCase(name: "a page whose file can't be read as text is left alone") {
        let store = JournalStore(root: makeTempDir())
        try store.write("x", to: .daily(dec2))
        let bytes = Data([0xFF, 0xFE, 0xFF])
        try bytes.write(to: store.url(for: .daily(dec2)))
        expectThrows("capture") { try store.quickCapture("New", today: dec2) }
        expectEqual(try Data(contentsOf: store.url(for: .daily(dec2))), bytes)
    },
    TestCase(name: "a new month waits until every page it takes tasks from is downloaded") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        try store.write("# November 2026\n\n## Tasks\n\n• Goal\n", to: .monthly(november))
        cloud.undownloaded = ["2026-11.md"]
        store.runMigrations(today: dec2)
        expect(!store.exists(.monthly(december)))

        cloud.undownloaded = []
        store.runMigrations(today: dec2)
        expect(store.read(.monthly(december)).hasSuffix("## Tasks\n\n• Goal\n"))
    },
    TestCase(name: "saving keeps what another device wrote since the page was loaded") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• A\n• Phone\n", to: .daily(dec2))
        let saved = try store.save("# Day\n\n× A\n", to: .daily(dec2), base: "# Day\n\n• A\n")
        expectEqual(saved, "# Day\n\n× A\n• Phone\n")
        expectEqual(store.read(.daily(dec2)), saved)
    },
    TestCase(name: "saving an unchanged or new page writes it as typed") {
        let store = JournalStore(root: makeTempDir())
        expectEqual(try store.save("one", to: .daily(dec2), base: "template"), "one")
        expectEqual(try store.save("two", to: .daily(dec2), base: "one"), "two")
        expectEqual(store.read(.daily(dec2)), "two")
    },
    TestCase(name: "conflicting versions are merged into the page") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        try store.write("# Day\n\n• Mac\n", to: .daily(dec2))
        cloud.conflicts["2026-12-02.md"] = ["# Day\n\n• Phone\n"]

        expect(try store.mergeConflicts(in: .daily(dec2)))
        expectEqual(store.read(.daily(dec2)), "# Day\n\n• Mac\n• Phone\n")
        expectEqual(cloud.conflicts["2026-12-02.md"], [])
        expect(try !store.mergeConflicts(in: .daily(dec2)))
    },
    TestCase(name: "a second copy of a dated page is merged into it and removed") {
        let store = JournalStore(root: makeTempDir())
        try store.write("# Day\n\n• Mac\n", to: .daily(dec2))
        try store.write("## Tasks\n\n• Goal\n", to: .monthly(december))
        let dayCopy = store.dailyFolder.appendingPathComponent("2026-12-02 2.md")
        let monthCopy = store.monthlyFolder.appendingPathComponent("2026-12 2.md")
        try Data("# Day\n\n• Phone\n".utf8).write(to: dayCopy)
        try Data("## Tasks\n\n• Goal\n".utf8).write(to: monthCopy)

        expect(store.mergeCopies())
        expectEqual(store.read(.daily(dec2)), "# Day\n\n• Mac\n• Phone\n")
        expectEqual(store.read(.monthly(december)), "## Tasks\n\n• Goal\n")
        expect(!FileManager.default.fileExists(atPath: dayCopy.path))
        expect(!FileManager.default.fileExists(atPath: monthCopy.path))
        expect(!store.mergeCopies())
    },
    TestCase(name: "collections with a number in their name are not copies") {
        let store = JournalStore(root: makeTempDir())
        try store.write("a", to: .collection("Ideas"))
        try store.write("b", to: .collection("Ideas 2"))
        expect(!store.mergeCopies())
        expectEqual(store.collections(), ["Ideas", "Ideas 2"])
    },
    TestCase(name: "a copy that isn't downloaded stays until it is") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        try store.write("# Day\n", to: .daily(dec2))
        let copy = store.dailyFolder.appendingPathComponent("2026-12-02 2.md")
        try Data("• Phone\n".utf8).write(to: copy)
        cloud.undownloaded = ["2026-12-02 2.md"]
        expect(!store.mergeCopies())
        expect(FileManager.default.fileExists(atPath: copy.path))
    },
    TestCase(name: "a page that's only an iCloud placeholder exists, and isn't written over") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        try FileManager.default.createDirectory(at: store.dailyFolder, withIntermediateDirectories: true)
        try Data().write(to: store.dailyFolder.appendingPathComponent(".2026-12-02.md.icloud"))

        expect(store.exists(.daily(dec2)))
        expectEqual(store.dailyDays(), [dec2])
        expectThrows("capture") { try store.quickCapture("New", today: dec2) }
        expectEqual(cloud.requested, ["2026-12-02.md"])
        expect(!FileManager.default.fileExists(atPath: store.url(for: .daily(dec2)).path))
    },
    TestCase(name: "the journal's fingerprint changes when any page is added, changed or removed") {
        let store = JournalStore(root: makeTempDir())
        try store.write("a", to: .daily(dec2))
        let first = store.fingerprint()
        expectEqual(store.fingerprint(), first)

        try store.write("b", to: .collection("Ideas"))
        let second = store.fingerprint()
        expect(second != first, "added")

        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)],
                                              ofItemAtPath: store.url(for: .collection("Ideas")).path)
        expect(store.fingerprint() != second, "changed")

        try store.delete(.collection("Ideas"))
        expectEqual(store.fingerprint(), first)
    },
    TestCase(name: "a folder is a journal once it has a journal's files") {
        let store = JournalStore(root: makeTempDir())
        expect(!store.isJournal)
        try store.write("a", to: .daily(dec2))
        expect(store.isJournal)
    },
    TestCase(name: "says where in iCloud Drive a journal is, or that it isn't there") {
        let drive = "/private/var/mobile/Library/Mobile Documents/com~apple~CloudDocs"
        expectEqual(SyncStatus.location(of: URL(fileURLWithPath: "\(drive)/Work/Journal")), "iCloud Drive/Work/Journal")
        expectEqual(SyncStatus.location(of: URL(fileURLWithPath: drive)), "iCloud Drive")
        expectEqual(SyncStatus.location(of: URL(fileURLWithPath: "/private/var/mobile/Local/Journal")), "Journal, not in iCloud Drive")
    },
    TestCase(name: "a page outside iCloud isn't reported as uploaded") {
        let store = JournalStore(root: makeTempDir())
        expectEqual(SyncStatus.upload(of: store.url(for: .daily(dec2))), .notSaved)
        try store.write("x", to: .daily(dec2))
        expectEqual(SyncStatus.upload(of: store.url(for: .daily(dec2))), .notInICloud)
    },
    TestCase(name: "the index lists the journal's pages and open tasks") {
        let store = JournalStore(root: makeTempDir())
        let dec1 = Day(year: 2026, month: 12, day: 1)
        try store.write("• left\n", to: .daily(dec1))
        try store.write("• one\n• two\n× done\n", to: .daily(dec2))
        try store.write("# December 2026\n\n## Tasks\n\n• goal\n", to: .monthly(december))
        try store.write("~ Reply from @Ana", to: .collection("Ideas"))

        let index = store.index(today: dec2, unlessSameAs: nil)
        expectEqual(index.days, [dec2, dec1])
        expectEqual(index.months, [december])
        expectEqual(index.collections, ["Ideas"])
        expectEqual(index.todayTasks, 2)
        expectEqual(index.monthTasks, 1)
        expectEqual(index.openTasks, [dec1: 1])
        expectEqual(index.people, [Person(name: "Ana", pageCount: 1)])
        expectEqual(index.waiting, 1)
    },
    TestCase(name: "the index is read again when a page changes, the day does, or a download was missing") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        try store.write("• one\n", to: .daily(dec2))
        cloud.undownloaded = ["2026-12-02.md"]
        let missing = store.index(today: dec2, unlessSameAs: nil)
        expectEqual(missing.todayTasks, 0)

        cloud.undownloaded = []
        let downloaded = store.index(today: dec2, unlessSameAs: missing)
        expectEqual(downloaded.todayTasks, 1)
        expectEqual(store.index(today: dec2, unlessSameAs: downloaded), downloaded)
        expectEqual(store.index(today: dec2.adding(days: 1), unlessSameAs: downloaded).openTasks, [dec2: 1])

        try store.write("• one\n", to: .collection("New"))
        expectEqual(store.index(today: dec2, unlessSameAs: downloaded).collections, ["New"])
    },
    TestCase(name: "an out-of-date page can be read, and its newer version is asked for") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        try store.write("• old\n", to: .daily(dec2))
        cloud.outdated = ["2026-12-02.md"]

        expectEqual(try store.contents(of: .daily(dec2)), "• old\n")
        expectEqual(cloud.requested, ["2026-12-02.md"])
        expect(!store.isAwaitingDownloads)
    },
    TestCase(name: "newer versions are asked for without reading, and only where there are any") {
        let cloud = FakeCloud()
        let store = JournalStore(root: makeTempDir(), cloud: cloud)
        try store.write("• old\n", to: .daily(dec2))
        try store.write("• current\n", to: .collection("Ideas"))
        cloud.outdated = ["2026-12-02.md"]
        cloud.requested = []

        store.requestNewerVersions()
        expectEqual(cloud.requested, ["2026-12-02.md"])
    },
]
