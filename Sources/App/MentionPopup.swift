import AppKit
import SwiftUI

/// What the mention list shows: the people to pick from, what was typed, and the highlighted row.
@MainActor
final class MentionSuggestions: ObservableObject {
    @Published var people: [Person] = []
    @Published var typed = ""
    @Published var selected = 0
}

/// A small themed list of people just under the caret, for picking a mention.
///
/// The text view keeps the keyboard focus: it moves the highlight and picks (↑ ↓ ↩ ⇥ esc),
/// so the panel never becomes key. The list itself only draws and takes clicks.
@MainActor
final class MentionPopup {
    let suggestions = MentionSuggestions()
    /// Called with the person clicked, or picked with Return or Tab.
    var onPick: ((Person) -> Void)?
    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible == true }

    /// Shows `people` below the caret (above it when there's no room), keeping the highlighted
    /// person highlighted when the list is refined.
    func show(_ people: [Person], typed: String, caret: NSRect, in window: NSWindow) {
        let highlighted = suggestions.people.indices.contains(suggestions.selected)
            ? suggestions.people[suggestions.selected] : nil
        suggestions.people = people
        suggestions.typed = typed
        suggestions.selected = highlighted.flatMap { people.firstIndex(of: $0) } ?? 0

        let panel = self.panel ?? makePanel()
        panel.appearance = window.effectiveAppearance

        // The names line up under the "@"; the list flips above the line near the bottom of the screen
        let size = NSSize(width: MentionList.width, height: MentionList.height(for: people.count))
        let screen = window.screen?.visibleFrame ?? .infinite
        var origin = NSPoint(x: caret.minX - MentionList.nameInset, y: caret.minY - 4 - size.height)
        if origin.y < screen.minY { origin.y = caret.maxY + 4 }
        origin.x = min(max(origin.x, screen.minX), screen.maxX - size.width)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)

        if panel.parent !== window {
            panel.parent?.removeChildWindow(panel)
            window.addChildWindow(panel, ordered: .above)
        }
        panel.orderFront(nil)
        panel.invalidateShadow()
    }

    func hide() {
        guard let panel, panel.isVisible else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
    }

    /// Moves the highlight up or down, wrapping around.
    func move(by offset: Int) {
        let count = suggestions.people.count
        guard count > 0 else { return }
        suggestions.selected = (suggestions.selected + offset + count) % count
    }

    func pickSelected() {
        guard suggestions.people.indices.contains(suggestions.selected) else { return }
        onPick?(suggestions.people[suggestions.selected])
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.contentView = FirstClickHostingView(rootView: MentionList(suggestions: suggestions) { [weak self] in
            self?.onPick?($0)
        })
        self.panel = panel
        return panel
    }
}

/// Takes the first click, so a name can be clicked without the panel being made key first.
private final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The rows: an initials badge, the name with the typed part in bold, and how many pages mention them.
struct MentionList: View {
    @ObservedObject var suggestions: MentionSuggestions
    let onPick: (Person) -> Void

    static let width: CGFloat = 260
    static let rowHeight: CGFloat = 30
    static let padding: CGFloat = 5
    static let maxRows = 6
    private static let badgeSize: CGFloat = 20
    private static let rowInset: CGFloat = 8
    private static let badgeSpacing: CGFloat = 8
    /// From the list's left edge to where names start.
    static let nameInset = padding + rowInset + badgeSize + badgeSpacing

    static func height(for count: Int) -> CGFloat {
        CGFloat(min(count, maxRows)) * rowHeight + padding * 2
    }

    var body: some View {
        let theme = Theme.current
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(Array(suggestions.people.enumerated()), id: \.element) { index, person in
                        row(person, selected: index == suggestions.selected, theme: theme)
                            .id(index)
                            .onHover { inside in if inside { suggestions.selected = index } }
                            .onTapGesture { onPick(person) }
                    }
                }
                .padding(Self.padding)
            }
            .scrollIndicators(.never)
            .onChange(of: suggestions.selected) { _, index in proxy.scrollTo(index) }
        }
        .frame(width: Self.width, height: Self.height(for: suggestions.people.count))
        .background(shape.fill(Color(theme.background)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(theme.text).opacity(0.14), lineWidth: 0.5))
    }

    private func row(_ person: Person, selected: Bool, theme: Theme) -> some View {
        HStack(spacing: Self.badgeSpacing) {
            Text(initials(of: person.name))
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .foregroundStyle(selected ? Color(theme.accent) : Color(theme.onAccent))
                .frame(width: Self.badgeSize, height: Self.badgeSize)
                .background(Circle().fill(selected ? Color(theme.onAccent) : Color(theme.accent).opacity(0.85)))

            Text(name(person.name))
                .font(.system(size: 13))
                .foregroundStyle(selected ? Color(theme.onAccent) : Color(theme.text))
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(person.pageCount == 1 ? "1 page" : "\(person.pageCount) pages")
                .font(.system(size: 11))
                .monospacedDigit()
                .foregroundStyle(selected ? Color(theme.onAccent).opacity(0.75) : Color(theme.secondaryText))
        }
        .padding(.horizontal, Self.rowInset)
        .frame(height: Self.rowHeight)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(selected ? Color(theme.accent) : Color.clear))
        .contentShape(Rectangle())
    }

    /// The name with the part already typed in bold.
    private func name(_ name: String) -> AttributedString {
        var text = AttributedString(name)
        let typedCount = suggestions.typed.trimmingCharacters(in: .whitespaces).count
        let matches = Mentions.key(String(name.prefix(typedCount))) == Mentions.key(suggestions.typed)
        if typedCount > 0, matches,
           let end = text.characters.index(text.startIndex, offsetBy: typedCount, limitedBy: text.endIndex) {
            text[text.startIndex..<end].font = .system(size: 13, weight: .semibold)
        }
        return text
    }

    /// "Mike" → "M", "John D." → "JD".
    private func initials(of name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map { String($0).uppercased() }.joined()
    }
}
