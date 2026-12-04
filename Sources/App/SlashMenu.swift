import AppKit
import SwiftUI

/// What the slash menu shows: the commands for what was typed, and the highlighted row.
@MainActor
final class SlashCommandChoices: ObservableObject {
    @Published var commands: [SlashCommand] = []
    @Published var selected = 0
}

/// The list of commands under a typed "/", like Notion's.
///
/// As with the mention list, the text view keeps the keyboard focus and moves the highlight
/// and picks (↑ ↓ ↩ ⇥ esc); the panel only draws and takes clicks.
@MainActor
final class SlashMenu {
    let choices = SlashCommandChoices()
    /// Called with the command clicked, or picked with Return or Tab.
    var onPick: ((SlashCommand) -> Void)?
    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible == true }

    /// Shows `commands` below the "/" at `caret` (above it when there's no room). The first one is
    /// highlighted whenever the list is refined, like in Notion.
    func show(_ commands: [SlashCommand], caret: NSRect, in window: NSWindow) {
        if commands != choices.commands { choices.selected = 0 }
        choices.commands = commands

        let panel = self.panel ?? makePanel()
        panel.appearance = window.effectiveAppearance

        let size = NSSize(width: SlashCommandList.width, height: SlashCommandList.height(for: commands))
        let screen = window.screen?.visibleFrame ?? .infinite
        var origin = NSPoint(x: caret.minX - SlashCommandList.titleInset, y: caret.minY - 4 - size.height)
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
        let count = choices.commands.count
        guard count > 0 else { return }
        choices.selected = (choices.selected + offset + count) % count
    }

    func pickSelected() {
        guard choices.commands.indices.contains(choices.selected) else { return }
        onPick?(choices.commands[choices.selected])
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.contentView = FirstClickHostingView(rootView: SlashCommandList(choices: choices) { [weak self] in
            self?.onPick?($0)
        })
        self.panel = panel
        return panel
    }
}

/// The rows, under a small title per group (Markdown, MDBujo): the command's symbol in a badge,
/// its title, and the menu shortcut that does the same. Titles can't be highlighted or picked.
struct SlashCommandList: View {
    @ObservedObject var choices: SlashCommandChoices
    let onPick: (SlashCommand) -> Void

    static let width: CGFloat = 240
    static let rowHeight: CGFloat = 30
    static let padding: CGFloat = 5
    static let headerHeight: CGFloat = 24
    /// About eight rows; more scroll.
    static let maxHeight: CGFloat = 8 * rowHeight + headerHeight + padding * 2
    private static let badgeSize: CGFloat = 22
    private static let rowInset: CGFloat = 8
    private static let badgeSpacing: CGFloat = 8
    /// From the list's left edge to where titles start.
    static let titleInset = padding + rowInset + badgeSize + badgeSpacing

    private static func headerID(_ group: SlashCommand.Group) -> String { "group-\(group.title)" }

    static func height(for commands: [SlashCommand]) -> CGFloat {
        let groups = Set(commands.map(\.group)).count
        return min(CGFloat(commands.count) * rowHeight + CGFloat(groups) * headerHeight + padding * 2, maxHeight)
    }

    /// The commands, split where the group changes (they come group by group), each with its
    /// place in the whole list, which is what the highlight counts in.
    private var sections: [(group: SlashCommand.Group, items: [(index: Int, command: SlashCommand)])] {
        var sections: [(group: SlashCommand.Group, items: [(index: Int, command: SlashCommand)])] = []
        for (index, command) in choices.commands.enumerated() {
            if sections.last?.group != command.group { sections.append((command.group, [])) }
            sections[sections.count - 1].items.append((index, command))
        }
        return sections
    }

    var body: some View {
        let theme = Theme.current
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(sections, id: \.group) { section in
                        Text(section.group.title)
                            .id(Self.headerID(section.group))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(theme.secondaryText))
                            .padding(.horizontal, Self.rowInset)
                            .frame(height: Self.headerHeight, alignment: .bottomLeading)
                            .padding(.bottom, 2)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(section.items, id: \.command) { item in
                            row(item.command, selected: item.index == choices.selected, theme: theme)
                                .id(item.index)
                                .onHover { inside in if inside { choices.selected = item.index } }
                                .onTapGesture { onPick(item.command) }
                        }
                    }
                }
                .padding(Self.padding)
            }
            .scrollIndicators(.never)
            // The first row of a group brings its title into view with it
            .onChange(of: choices.selected) { _, index in
                if let section = sections.first(where: { $0.items.first?.index == index }) {
                    proxy.scrollTo(Self.headerID(section.group), anchor: .top)
                } else {
                    proxy.scrollTo(index)
                }
            }
            .onChange(of: choices.commands) { _, _ in
                if let first = sections.first { proxy.scrollTo(Self.headerID(first.group), anchor: .top) }
            }
            .onAppear {
                if let first = sections.first { proxy.scrollTo(Self.headerID(first.group), anchor: .top) }
            }
        }
        .frame(width: Self.width, height: Self.height(for: choices.commands))
        .background(shape.fill(Color(theme.background)))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color(theme.text).opacity(0.14), lineWidth: 0.5))
    }

    private func row(_ command: SlashCommand, selected: Bool, theme: Theme) -> some View {
        HStack(spacing: Self.badgeSpacing) {
            Text(command.symbol)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(selected ? Color(theme.onAccent) : Color(theme.text))
                .frame(width: Self.badgeSize, height: Self.badgeSize)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(selected ? Color(theme.onAccent).opacity(0.2) : Color(theme.text).opacity(0.08)))
                .accessibilityHidden(true)

            Text(command.title)
                .font(.system(size: 13))
                .foregroundStyle(selected ? Color(theme.onAccent) : Color(theme.text))
                .lineLimit(1)

            Spacer(minLength: 8)

            Text(command.shortcut)
                .font(.system(size: 11))
                .foregroundStyle(selected ? Color(theme.onAccent).opacity(0.75) : Color(theme.secondaryText))
        }
        .padding(.horizontal, Self.rowInset)
        .frame(height: Self.rowHeight)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
            .fill(selected ? Color(theme.accent) : Color.clear))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
