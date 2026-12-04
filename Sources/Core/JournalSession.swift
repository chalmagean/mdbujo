import CoreGraphics
import Foundation

/// What to bring back at launch: the journals open in windows when the app quit, and where
/// each journal's window was. Frames are kept per journal, so a journal reopened any time,
/// not just at launch, comes back where it was. So is whether its spelling is checked.
final class JournalSession {
    private let defaults: UserDefaults
    private let openKey = "openJournals"
    private let framesKey = "journalWindowFrames"
    private let uncheckedSpellingKey = "journalsWithoutSpellChecking"
    private let viewModesKey = "journalViewModes"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Records the journals open at quit, back to front, so the front one is reopened last (on top).
    func save(openPaths: [String]) {
        defaults.set(openPaths, forKey: openKey)
    }

    /// The journals to open at launch, back to front: those open at quit whose folder still
    /// exists, or else the most recent one.
    func pathsToReopen(mostRecent: String?) -> [String] {
        var seen = Set<String>()
        let saved = (defaults.stringArray(forKey: openKey) ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) && seen.insert($0).inserted }
        if !saved.isEmpty { return saved }
        return mostRecent.map { [$0] } ?? []
    }

    func saveFrame(_ frame: CGRect, for path: String) {
        var frames = defaults.dictionary(forKey: framesKey) ?? [:]
        frames[path] = [frame.origin.x, frame.origin.y, frame.width, frame.height].map(Double.init)
        defaults.set(frames, forKey: framesKey)
    }

    func frame(for path: String) -> CGRect? {
        guard let values = defaults.dictionary(forKey: framesKey)?[path] as? [Double], values.count == 4 else {
            return nil
        }
        return CGRect(x: values[0], y: values[1], width: values[2], height: values[3])
    }

    /// Whether to check spelling in a journal: yes, unless it was turned off there.
    func checksSpelling(for path: String) -> Bool {
        !(defaults.stringArray(forKey: uncheckedSpellingKey) ?? []).contains(path)
    }

    /// How a journal's pages are shown: Hybrid unless another mode was picked there.
    func viewMode(for path: String) -> ViewMode {
        (defaults.dictionary(forKey: viewModesKey)?[path] as? String).flatMap(ViewMode.init(rawValue:)) ?? .hybrid
    }

    func setViewMode(_ mode: ViewMode, for path: String) {
        var modes = defaults.dictionary(forKey: viewModesKey) ?? [:]
        modes[path] = mode.rawValue
        defaults.set(modes, forKey: viewModesKey)
    }

    func setChecksSpelling(_ checks: Bool, for path: String) {
        var unchecked = (defaults.stringArray(forKey: uncheckedSpellingKey) ?? []).filter { $0 != path }
        if !checks { unchecked.append(path) }
        defaults.set(unchecked, forKey: uncheckedSpellingKey)
    }
}
