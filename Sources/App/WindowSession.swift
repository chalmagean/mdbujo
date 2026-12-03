import AppKit
import SwiftUI

/// Keeps track of which journal each window shows, so the app can reopen them all at launch
/// in their places. SwiftUI's own window restoration is off (it only runs when macOS keeps
/// windows on quit, and would then fight this), so this is the single source.
@MainActor
enum WindowSession {
    static let session = JournalSession()
    /// The journal shown in each open window.
    private static var paths: [ObjectIdentifier: String] = [:]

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

    /// Puts a journal's window back where it was, if that place is still on a screen.
    static func restoreFrame(of window: NSWindow, path: String) {
        guard let frame = session.frame(for: path),
              NSScreen.screens.contains(where: { $0.visibleFrame.intersects(frame) }) else { return }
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

            // After SwiftUI has given the new window its default size
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.trackedWindow else { return }
                WindowSession.restoreFrame(of: window, path: self.path)
                self.isRestored = true
            }
        }

        @objc private func windowFrameDidChange() {
            guard isRestored, let window = trackedWindow else { return }
            WindowSession.saveFrame(of: window, path: path)
        }

        @objc private func windowWillClose() {
            guard let window = trackedWindow else { return }
            WindowSession.unregister(window)
            NotificationCenter.default.removeObserver(self)
        }
    }
}
