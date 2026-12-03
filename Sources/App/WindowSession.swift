import AppKit
import SwiftUI

/// Keeps track of which journal each window shows, so the app can reopen them all at launch
/// in their places. SwiftUI's own window restoration is off (it only runs when macOS keeps
/// windows on quit, and would then fight this), so this is the single source.
///
/// A window is put in place as SwiftUI creates it (`placement`), before it's shown, so it
/// never appears at the default spot first. SwiftUI doesn't say which journal a new window is
/// for, so whatever opens a journal window queues that journal's frame first (`expectWindow`),
/// and each new window takes the next frame in the queue.
@MainActor
enum WindowSession {
    static let session = JournalSession()
    /// The journal shown in each open window.
    private static var paths: [ObjectIdentifier: String] = [:]

    /// Saved frames for the journal windows about to be created, in the order they'll open.
    /// Nil for a journal with no saved frame: that window gets the default placement.
    private static var pendingFrames: [CGRect?] = []

    /// The journals to open at launch, back to front; nil until worked out.
    private static var launchPaths: [String]?
    private static var didTakeLaunchPath = false
    private static var didTakeRemainingLaunchPaths = false

    /// Works out the journals to reopen, once, and queues their frames in the order they'll open.
    private static func prepareLaunch() {
        guard launchPaths == nil else { return }
        let paths = session.pathsToReopen(mostRecent: RecentJournals.mostRecent?.path)
        launchPaths = paths
        pendingFrames += paths.map(session.frame(for:))
    }

    /// The journal for the window SwiftUI opens at launch: the backmost of those open at quit
    /// (or the last one used). Only the first call gets one; later windows start on the welcome screen.
    static func takeLaunchPath() -> String? {
        prepareLaunch()
        guard !didTakeLaunchPath else { return nil }
        didTakeLaunchPath = true
        return launchPaths?.first
    }

    /// The other journals to open at launch, back to front; empty once taken.
    static func takeRemainingLaunchPaths() -> [String] {
        prepareLaunch()
        guard !didTakeRemainingLaunchPaths else { return [] }
        didTakeRemainingLaunchPaths = true
        return Array((launchPaths ?? []).dropFirst())
    }

    /// Call before opening a window on a journal (other than at launch), so the window is
    /// created in that journal's place. A journal already open just comes to the front, with no
    /// new window to place, so nothing is queued for it.
    static func expectWindow(for path: String) {
        guard JournalModel.liveModel(for: URL(fileURLWithPath: path)) == nil else { return }
        pendingFrames.append(session.frame(for: path))
    }

    /// Where SwiftUI should create the next journal window, in SwiftUI's placement coordinates:
    /// the next queued frame, if it's still on a screen, or nil for SwiftUI's default placement.
    static func nextPlacement() -> CGRect? {
        prepareLaunch()
        guard !pendingFrames.isEmpty, let frame = pendingFrames.removeFirst(),
              NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }),
              let mainScreen = NSScreen.screens.first else {
            return nil
        }
        // AppKit frames start at the bottom left of the main screen; SwiftUI places a window
        // by its top-left corner, measured from the main screen's top left, y going down
        let top = mainScreen.frame.maxY - frame.maxY
        return CGRect(x: frame.minX, y: top, width: frame.width, height: frame.height)
    }

    static func register(_ window: NSWindow, path: String) {
        paths[ObjectIdentifier(window)] = path
    }

    static func unregister(_ window: NSWindow) {
        paths[ObjectIdentifier(window)] = nil
    }

    /// Records the journals open now, back to front, for the next launch.
    static func saveOpenJournals() {
        let frontToBack = NSApp.orderedWindows.compactMap { paths[ObjectIdentifier($0)] }
        session.save(openPaths: frontToBack.reversed())
    }

    /// Records where a journal's window is, unless it's full screen (that frame is the screen's).
    static func saveFrame(of window: NSWindow, path: String) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        session.saveFrame(window.frame, for: path)
    }

    /// Where a journal's window was last time, if that place is still on a screen.
    static func savedFrame(for path: String) -> CGRect? {
        guard let frame = session.frame(for: path),
              NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) else { return nil }
        return frame
    }

    /// Puts a journal's window back where it was, if that place is still on a screen.
    static func restoreFrame(of window: NSWindow, path: String) {
        guard let frame = savedFrame(for: path), frame != window.frame else { return }
        window.setFrame(frame, display: true)
    }
}

/// Placed in a journal window: registers the window under its journal, puts it where that
/// journal's window was last time, and remembers each move and resize.
struct JournalWindowTracker: NSViewRepresentable {
    let path: String

    func makeNSView(context: Context) -> TrackerView {
        TrackerView(path: path)
    }

    func updateNSView(_ view: TrackerView, context: Context) {}

    final class TrackerView: NSView {
        let path: String
        private weak var trackedWindow: NSWindow?
        /// Frame changes before the saved frame is applied are SwiftUI's initial sizing: not saved.
        private var isRestored = false
        /// Until a new window is shown, it's held at its saved frame. SwiftUI creates it there,
        /// but macOS then cascades a window opened while another is in front (29 points down
        /// and right of it), which would show it in the wrong place before it's moved back.
        private var pinnedFrame: CGRect?

        init(path: String) {
            self.path = path
            super.init(frame: .zero)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window !== trackedWindow else { return }
            trackedWindow = window
            WindowSession.register(window, path: path)

            let center = NotificationCenter.default
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                center.addObserver(self, selector: #selector(windowFrameDidChange), name: name, object: window)
            }
            center.addObserver(self, selector: #selector(windowWillClose), name: NSWindow.willCloseNotification,
                               object: window)

            // Hold a window that isn't shown yet at its saved frame, until it is shown
            if !window.isVisible, let frame = WindowSession.savedFrame(for: path) {
                pinnedFrame = frame
                for name in [NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification] {
                    center.addObserver(self, selector: #selector(windowMayBeShown), name: name, object: window)
                }
            }

            // The window was normally created in place already (WindowSession.placement); this puts
            // right any difference, and places a window that switched to this journal in-place
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.trackedWindow else { return }
                WindowSession.restoreFrame(of: window, path: self.path)
                self.isRestored = true
            }
        }

        @objc private func windowFrameDidChange() {
            guard let window = trackedWindow else { return }

            // Not shown yet: undo any move (the cascade) before the window appears
            if let pinned = pinnedFrame {
                if window.frame != pinned { window.setFrame(pinned, display: false) }
                return
            }

            guard isRestored else { return }
            WindowSession.saveFrame(of: window, path: path)
        }

        /// Once the window is on screen it's the user's to move: stop holding it in place.
        @objc private func windowMayBeShown() {
            guard let window = trackedWindow, window.isVisible, pinnedFrame != nil else { return }
            pinnedFrame = nil
            let center = NotificationCenter.default
            center.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: window)
            center.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }

        @objc private func windowWillClose() {
            guard let window = trackedWindow else { return }
            WindowSession.unregister(window)
            NotificationCenter.default.removeObserver(self)
        }
    }
}
