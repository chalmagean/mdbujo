import AppKit
import SwiftUI

@main
struct MDBujoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    init() {
        // A global `NSAllowContinuousSpellChecking = NO` makes every text view ignore
        // `isContinuousSpellCheckingEnabled`, so misspellings never get underlined. Allowing it in
        // the app's own defaults (which win over the global ones) keeps spell checking working
        // here, before any editor is made
        UserDefaults.standard.set(true, forKey: "NSAllowContinuousSpellChecking")
    }

    var body: some Scene {
        // A window's value is its journal's folder, or nil for the welcome screen. The window
        // opened at launch starts on a journal from the last session, so it opens in that
        // journal's place instead of first appearing empty in the middle
        WindowGroup("MDBujo", id: "journal", for: String?.self) { $path in
            JournalWindow(path: $path)
        } defaultValue: {
            MainActor.assumeIsolated { WindowSession.takeLaunchPath() }
        }
        .defaultSize(width: 1100, height: 760)
        // A journal window is created where it was last time, before it's shown
        .defaultWindowPlacement { _, _ in
            guard let place = MainActor.assumeIsolated({ WindowSession.nextPlacement() }) else {
                return WindowPlacement()
            }
            return WindowPlacement(place.origin, size: place.size)
        }
        // The app reopens its journals itself (WindowSession), whatever macOS's "close windows
        // when quitting" setting is; SwiftUI restoring them too would open them twice
        .restorationBehavior(.disabled)
        .commands { JournalCommands() }

        Settings {
            SettingsView()
        }
    }
}

struct JournalCommands: Commands {
    @FocusedObject private var model: JournalModel?
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("New Window") { openWindow(id: "journal") }
                .keyboardShortcut("n")
            Button("Open Journal Folder…") {
                if let root = RecentJournals.chooseFolder() { openJournal(root) }
            }
            .keyboardShortcut("o")
            Menu("Open Recent") {
                ForEach(RecentJournals.all, id: \.self) { root in
                    Button(JournalModel.displayName(for: root)) { openJournal(root) }
                }
            }
            Divider()
            Button("New Collection…") { model?.isCreatingCollection = true }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(model == nil)
        }

        CommandGroup(after: .saveItem) {
            Button("Show in Finder") { model?.revealInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model == nil)
        }

        CommandGroup(after: .textEditing) {
            // ⌘F finds in the open page (the editor's find bar); this searches the whole journal
            Button("Search Journal") { model?.isSearchFocused = true }
                .keyboardShortcut("f", modifiers: [.command, .option])
                .disabled(model == nil)
            Divider()
            Toggle("Check Spelling While Typing", isOn: Binding(
                get: { model?.checksSpelling ?? false },
                set: { model?.checksSpelling = $0 }
            ))
            .disabled(model == nil)
        }

        CommandMenu("Go") {
            Group {
                Button("Back") { model?.goBack() }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .control])
                    .disabled(model?.canGoBack != true)
                Button("Forward") { model?.goForward() }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .control])
                    .disabled(model?.canGoForward != true)
                Divider()
                Button("Today") { model?.goToday() }
                    .keyboardShortcut("t")
                Button("Previous Day") { model?.goToDay(offset: -1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                Button("Next Day") { model?.goToDay(offset: 1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                Divider()
                Button("Monthly Log") { if let model { model.open(.monthly(model.today.yearMonth)) } }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Button("Future Log") { model?.open(.future) }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
            }
            .disabled(model == nil)
        }

        CommandMenu("Entry") {
            entry("Task  □", #selector(BujoTextView.bujoMakeTask(_:)), "1")
            entry("Event  ○", #selector(BujoTextView.bujoMakeEvent(_:)), "2")
            entry("Note  –", #selector(BujoTextView.bujoMakeNote(_:)), "3")
            entry("Waiting  ~", #selector(BujoTextView.bujoMakeWaiting(_:)), "4")
            Divider()
            entry("Toggle Done  ×", #selector(BujoTextView.bujoToggleDone(_:)), "d")
            entry("Migrate  >", #selector(BujoTextView.bujoToggleMigrated(_:)), ">")
            entry("Cancel Task",#selector(BujoTextView.bujoToggleCancelled(_:)), "x", [.command, .shift])
            entry("Schedule…  <", #selector(BujoTextView.bujoSchedule(_:)), "s", [.command, .shift])
            Divider()
            entry("Priority  *", #selector(BujoTextView.bujoTogglePriority(_:)), "1", [.command, .option])
            entry("Inspiration  !", #selector(BujoTextView.bujoToggleInspiration(_:)), "2", [.command, .option])
            Divider()
            entry("Bold", #selector(BujoTextView.bujoToggleBold(_:)), "b")
            entry("Italic", #selector(BujoTextView.bujoToggleItalic(_:)), "i")
            Divider()
            entry("Indent", #selector(BujoTextView.bujoIndent(_:)), "]")
            entry("Outdent", #selector(BujoTextView.bujoOutdent(_:)), "[")
            entry("Move Up", #selector(BujoTextView.bujoMoveUp(_:)), .upArrow, .option)
            entry("Move Down", #selector(BujoTextView.bujoMoveDown(_:)), .downArrow, .option)
        }

        CommandGroup(after: .help) {
            Button("Quick Capture  ⌃⌥B") { QuickCapture.shared.show() }
        }
    }

    /// Opens a journal in a window of its own, created where that journal's window was last time
    /// (or brings its window to the front, if it's open already).
    private func openJournal(_ root: URL) {
        WindowSession.expectWindow(for: root.path)
        openWindow(id: "journal", value: Optional(root.path))
    }

    /// A menu item that sends an editor action to whichever text view has focus.
    private func entry(_ title: String, _ action: Selector, _ key: KeyEquivalent,
                       _ modifiers: EventModifiers = .command) -> some View {
        Button(title) { NSApp.sendAction(action, to: nil, from: nil) }
            .keyboardShortcut(key, modifiers: modifiers)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Theme.applyAppearance()
        QuickCapture.shared.registerHotKey()
    }

    /// Records the open journals before anything closes, so they all come back at the next launch.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { WindowSession.saveOpenJournals() }
        return .terminateNow
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated { JournalModel.flushAll() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
