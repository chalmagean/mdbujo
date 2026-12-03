import Foundation

/// The journals quick capture can add to, in the order it offers them; the first is the default.
enum CaptureTargets {
    /// Journals open in a window come first, most recently used first, then the other recent ones.
    /// `recent` is most recent first; `open` holds the paths of journals open in a window.
    static func ordered(recent: [String], open: Set<String>) -> [String] {
        let openByRecency = recent.filter(open.contains)
        let openNotInRecent = open.subtracting(recent).sorted()
        let closed = recent.filter { !open.contains($0) }
        return openByRecency + openNotInRecent + closed
    }
}
