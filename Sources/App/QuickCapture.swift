import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A floating panel, opened from anywhere with ⌃⌥B, that adds an entry to today's page.
@MainActor
final class QuickCapture: NSObject, NSWindowDelegate {
    static let shared = QuickCapture()

    private var panel: NSPanel?
    private var hotKeyRef: EventHotKeyRef?

    // MARK: - Global hot key (Carbon: works without Accessibility permission)

    func registerHotKey() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { QuickCapture.shared.toggle() }
            return noErr
        }, 1, &eventType, nil, nil)

        let id = EventHotKeyID(signature: OSType(0x4D44_424A), id: 1) // "MDBJ"
        RegisterEventHotKey(UInt32(kVK_ANSI_B), UInt32(controlKey | optionKey), id,
                            GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    // MARK: - Panel

    func toggle() {
        if let panel, panel.isVisible { close() } else { show() }
    }

    func show() {
        guard let root = targetJournal else {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = "Open a journal first"
            alert.informativeText = "Quick capture adds to the journal you used most recently."
            alert.runModal()
            return
        }

        let panel = CapturePanel(contentRect: NSRect(x: 0, y: 0, width: 560, height: 96),
                                 styleMask: [.titled, .fullSizeContentView],
                                 backing: .buffered, defer: false)
        // Set after init: passed to init, AppKit doesn't tell the window server, and the panel
        // can't take keystrokes while another app is active.
        panel.styleMask.insert(.nonactivatingPanel)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: QuickCaptureView(
            journalName: JournalModel.displayName(for: root),
            onSubmit: { [weak self] entry in self?.submit(entry, to: root) },
            onCancel: { [weak self] in self?.close() }
        ))

        // Upper third of the screen, like Spotlight
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.midX - 280, y: screen.minY + screen.height * 0.68))
        }
        self.panel?.close()
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.close()
        panel = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    /// The journal you typed in most recently.
    private var targetJournal: URL? {
        RecentJournals.mostRecent
    }

    private func submit(_ entry: String, to root: URL) {
        if let model = JournalModel.liveModel(for: root) {
            model.quickCapture(entry)
        } else {
            let store = JournalStore(root: root)
            store.runMigrations(today: Day.today())
            try? store.quickCapture(entry, today: Day.today())
        }
        close()
    }
}

/// A panel that takes keyboard focus as soon as it's shown, without activating the app.
private final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct QuickCaptureView: View {
    let journalName: String
    let onSubmit: (String) -> Void
    let onCancel: () -> Void

    @State private var entry = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Add to today…", text: $entry)
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .focused($focused)
                .onSubmit { onSubmit(entry) }
                .onExitCommand { onCancel() }
            Text("\(journalName) · today   ·   plain text = task,  - note,  o event,  x done")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        // Focus on the next run loop pass: on appear the panel isn't key yet, so focus would be dropped
        .onAppear { DispatchQueue.main.async { focused = true } }
    }
}
