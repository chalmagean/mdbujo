import Foundation

/// Where a journal is kept and whether its pages have reached iCloud, in words.
enum SyncStatus {
    static func location(of root: URL) -> String {
        let parts = root.path.components(separatedBy: "/com~apple~CloudDocs")
        return parts.count == 2 ? "iCloud Drive" + parts[1] : "\(root.lastPathComponent), not in iCloud Drive"
    }

    static func upload(of file: URL) -> String {
        guard FileManager.default.fileExists(atPath: file.path) else { return "not saved yet" }
        let values = try? file.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey,
        ])
        if let error = values?.ubiquitousItemUploadingError { return "upload failed: \(error.localizedDescription)" }
        if values?.ubiquitousItemIsUploaded == true { return "uploaded" }
        if values?.ubiquitousItemIsUploading == true { return "uploading…" }
        return values?.isUbiquitousItem == true ? "waiting to upload" : "not synced by iCloud"
    }
}
