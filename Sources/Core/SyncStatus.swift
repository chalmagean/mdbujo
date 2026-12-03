import Foundation

/// Where a journal is kept and whether its pages have reached iCloud, in words.
enum SyncStatus {
    static func location(of root: URL) -> String {
        let parts = root.path.components(separatedBy: "/com~apple~CloudDocs")
        return parts.count == 2 ? "iCloud Drive" + parts[1] : "\(root.lastPathComponent), not in iCloud Drive"
    }

    enum Upload: Equatable {
        case notSaved, notInICloud, waiting, uploading, uploaded
        case failed(String)

        var label: String {
            switch self {
            case .notSaved: return "Nothing written yet"
            case .notInICloud: return "Not synced by iCloud"
            case .waiting: return "Waiting to upload"
            case .uploading: return "Uploading…"
            case .uploaded: return "Uploaded"
            case .failed(let reason): return "Upload failed: \(reason)"
            }
        }
    }

    static func upload(of file: URL) -> Upload {
        guard FileManager.default.fileExists(atPath: file.path) else { return .notSaved }
        let values = try? file.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey,
        ])
        if let error = values?.ubiquitousItemUploadingError { return .failed(error.localizedDescription) }
        if values?.ubiquitousItemIsUploaded == true { return .uploaded }
        if values?.ubiquitousItemIsUploading == true { return .uploading }
        return values?.isUbiquitousItem == true ? .waiting : .notInICloud
    }
}
