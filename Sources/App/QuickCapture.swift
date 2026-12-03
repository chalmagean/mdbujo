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
        let targets = captureTargets
        guard !targets.isEmpty else {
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
            targets: targets,
            onSubmit: { [weak self] entry, root in self?.submit(entry, to: root) ?? nil },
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

    /// The journals to offer, the default first: open ones by the window you used last, then recent ones.
    private var captureTargets: [URL] {
        let recent = RecentJournals.all.map { $0.standardizedFileURL.path }
        return CaptureTargets.ordered(recent: recent, open: JournalModel.openPaths)
            .map { URL(fileURLWithPath: $0) }
    }

    /// Adds the entry and closes the panel, or returns why it couldn't be added.
    private func submit(_ entry: String, to root: URL) -> String? {
        do {
            if let model = JournalModel.liveModel(for: root) {
                try model.quickCapture(entry)
            } else {
                let store = JournalStore(root: root)
                store.runMigrations(today: Day.today())
                try store.quickCapture(entry, today: Day.today())
            }
            close()
            return nil
        } catch {
            return "Couldn't add it to today. \(error.localizedDescription)"
        }
    }
}

/// A panel that takes keyboard focus as soon as it's shown, without activating the app.
private final class CapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private struct QuickCaptureView: View {
    /// The journals to choose from, the default first.
    let targets: [URL]
    /// Returns what went wrong, if anything.
    let onSubmit: (String, URL) -> String?
    let onCancel: () -> Void

    @State private var entry = ""
    @State private var chosen = 0
    @State private var problem: String?
    @FocusState private var focused: Bool

    /// ⌘1–⌘9 pick a journal, so only the first nine get a shortcut.
    private var shortcutCount: Int { min(targets.count, 9) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Add to today…", text: $entry)
                .textFieldStyle(.plain)
                .font(.system(size: 22))
                .focused($focused)
                .onSubmit { submit() }
                .onExitCommand { onCancel() }
            HStack(spacing: 4) {
                journalMenu
                Text(problem ?? "· today   ·   plain text = task,  - note,  o event,  x done")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .background(journalShortcuts)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .themed()
        // Focus on the next run loop pass: on appear the panel isn't key yet, so focus would be dropped
        .onAppear { DispatchQueue.main.async { focused = true } }
    }

    /// The journal the entry goes to; click to pick another.
    private var journalMenu: some View {
        Menu {
            ForEach(targets.indices, id: \.self) { index in
                Button {
                    choose(index)
                } label: {
                    if index == chosen {
                        Label(name(of: index), systemImage: "checkmark")
                    } else {
                        Text(name(of: index))
                    }
                }
            }
        } label: {
            Text(name(of: chosen))
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help(shortcutCount > 1 ? "Choose the journal (⌘1–⌘\(shortcutCount))" : "The journal the entry goes to")
    }

    /// Hidden buttons that give ⌘1–⌘9 to the journals, in the menu's order.
    private var journalShortcuts: some View {
        ZStack {
            ForEach(0..<shortcutCount, id: \.self) { index in
                Button("") { choose(index) }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func submit() {
        problem = onSubmit(entry, targets[chosen])
        // Return takes the focus away; the entry is still there to try again
        if problem != nil { DispatchQueue.main.async { focused = true } }
    }

    private func name(of index: Int) -> String {
        JournalModel.displayName(for: targets[index])
    }

    /// Picks a journal and puts the cursor back in the entry field.
    private func choose(_ index: Int) {
        chosen = index
        focused = true
    }
}
