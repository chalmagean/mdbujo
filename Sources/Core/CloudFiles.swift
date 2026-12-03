import Foundation

/// How much of a synced file is on this device. Outdated: an older version than iCloud has.
enum DownloadState { case missing, outdated, current }

/// What the journal needs to know about files that are synced between devices.
protocol CloudFiles {
    func downloadState(of url: URL) -> DownloadState
    /// Asks for the file's newest version, without waiting for it.
    func startDownload(_ url: URL)
    /// Other devices' versions of the file that lost out to the current one.
    func conflictVersions(of url: URL) -> [ConflictVersion]
    /// Runs `body` while no sync is changing the file. Use the URL it's given. Don't nest.
    func coordinateWrite(at url: URL, _ body: (URL) throws -> Void) throws
}

struct ConflictVersion {
    let read: () throws -> String
    /// Discards the version, once its text is in the page. Call it in a coordinated write.
    let resolve: () -> Void
}

/// Journals in iCloud Drive. Does nothing special for files kept anywhere else.
struct ICloudFiles: CloudFiles {
    func downloadState(of url: URL) -> DownloadState {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        switch values?.ubiquitousItemDownloadingStatus {
        case .notDownloaded?: return .missing
        case .downloaded?: return .outdated   // .current is the up-to-date one
        default: return .current
        }
    }

    func startDownload(_ url: URL) {
        do {
            try FileManager.default.startDownloadingUbiquitousItem(at: url)
        } catch {
            // Reading a file through a coordinator downloads it too, but waits for it
            CoordinatedDownloads.start(url)
        }
    }

    /// Waits for iCloud's current list of what's in these folders. Returns false if it can't be had.
    func updateListing(of folders: [URL]) -> Bool {
        folders.allSatisfy { folder in
            guard FileManager.default.fileExists(atPath: folder.path) else { return true }
            var error: NSError?
            NSFileCoordinator().coordinate(readingItemAt: folder, options: [], error: &error) { _ in }
            return error == nil
        }
    }

    private func isSynced(_ url: URL) -> Bool {
        #if os(macOS)
        return FileManager.default.isUbiquitousItem(at: url)
        #else
        return true   // a folder picked on iPhone belongs to iCloud Drive or another file provider
        #endif
    }

    func conflictVersions(of url: URL) -> [ConflictVersion] {
        guard isSynced(url) else { return [] }
        return (NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).map { version in
            ConflictVersion(read: { try String(contentsOf: version.url, encoding: .utf8) }, resolve: {
                version.isResolved = true
                try? version.remove()
            })
        }
    }

    func coordinateWrite(at url: URL, _ body: (URL) throws -> Void) throws {
        // The file itself may not exist yet, so ask about its folder
        guard isSynced(url.deletingLastPathComponent()) else { return try body(url) }

        var coordinationError: NSError?
        var bodyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { url in
            do { try body(url) } catch { bodyError = error }
        }
        if let error = coordinationError ?? bodyError { throw error }
    }
}

/// Downloads files by reading them, each only once at a time.
private enum CoordinatedDownloads {
    private static let queue = DispatchQueue(label: "app.mdbujo.downloads")
    private static let lock = NSLock()
    private static var pending: Set<URL> = []

    static func start(_ url: URL) {
        guard lock.withLock({ pending.insert(url).inserted }) else { return }
        queue.async {
            NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: nil) { _ in }
            lock.withLock { _ = pending.remove(url) }
        }
    }
}

struct NotDownloadedError: LocalizedError {
    var errorDescription: String? { "It hasn't been downloaded from iCloud yet." }
}
