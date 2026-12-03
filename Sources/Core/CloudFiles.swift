import Foundation

/// What the journal needs to know about files that are synced between devices.
protocol CloudFiles {
    /// Whether the file's contents are on this device.
    func isDownloaded(_ url: URL) -> Bool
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
    func isDownloaded(_ url: URL) -> Bool {
        let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey])
        return values?.ubiquitousItemDownloadingStatus != .notDownloaded
    }

    func startDownload(_ url: URL) {
        try? FileManager.default.startDownloadingUbiquitousItem(at: url)
    }

    func conflictVersions(of url: URL) -> [ConflictVersion] {
        guard FileManager.default.isUbiquitousItem(at: url) else { return [] }
        return (NSFileVersion.unresolvedConflictVersionsOfItem(at: url) ?? []).map { version in
            ConflictVersion(read: { try String(contentsOf: version.url, encoding: .utf8) }, resolve: {
                version.isResolved = true
                try? version.remove()
            })
        }
    }

    func coordinateWrite(at url: URL, _ body: (URL) throws -> Void) throws {
        // The file itself may not exist yet, so ask about its folder
        guard FileManager.default.isUbiquitousItem(at: url.deletingLastPathComponent()) else { return try body(url) }

        var coordinationError: NSError?
        var bodyError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { url in
            do { try body(url) } catch { bodyError = error }
        }
        if let error = coordinationError ?? bodyError { throw error }
    }
}

struct NotDownloadedError: LocalizedError {
    var errorDescription: String? { "It hasn't been downloaded from iCloud yet." }
}
