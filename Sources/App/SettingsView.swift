import AppKit
import SwiftUI

/// The Settings window: a tab each for the theme, the headings and the paper.
struct SettingsView: View {
    var body: some View {
        TabView {
            ThemeSettings()
                .tabItem { Label("Theme", systemImage: "paintpalette") }
            HeadingSettingsView()
                .tabItem { Label("Headings", systemImage: "textformat.size") }
            PaperSettings()
                .tabItem { Label("Paper", systemImage: "squareshape.split.3x3") }
        }
        .frame(width: 520)
        .themed()
    }
}

/// Tells open editors to pick up a changed look setting.
private func announceChange() {
    NotificationCenter.default.post(name: .appearanceSettingsChanged, object: nil)
}

// MARK: - Theme

private struct ThemeSettings: View {
    @AppStorage(Theme.storageKey) private var selected = Theme.system.id

    private let columns = [GridItem(.adaptive(minimum: 140), spacing: 16)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 18) {
            ForEach(Theme.all) { theme in
                ThemeSwatch(theme: theme, isSelected: selected == theme.id)
                    .onTapGesture { selected = theme.id }
            }
        }
        .padding(20)
        .onChange(of: selected) {
            Theme.applyAppearance()
            announceChange()
        }
    }
}

/// A small page in the theme's colours: a heading and a few BuJo entries.
private struct ThemeSwatch: View {
    let theme: Theme
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Aa").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(theme.heading))
                entry("•", Color(theme.text), "Task")
                entry("×", Color(theme.done), "Done", faded: true)
                entry("○", Color(theme.event), "Event")
                HStack(spacing: 4) {
                    Circle().fill(Color(theme.priority)).frame(width: 6, height: 6)
                    Circle().fill(Color(theme.migrated)).frame(width: 6, height: 6)
                    Circle().fill(Color(theme.tag)).frame(width: 6, height: 6)
                    Circle().fill(Color(theme.inspiration)).frame(width: 6, height: 6)
                }
                .padding(.top, 2)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(theme.background)))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor, lineWidth: isSelected ? 2.5 : 0)
                .padding(-4))

            Text(theme.name)
                .font(.callout)
                .foregroundStyle(isSelected ? .primary : .secondary)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(theme.name)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func entry(_ symbol: String, _ color: Color, _ text: String, faded: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(color).frame(width: 10)
            Text(text).font(.system(size: 12))
                .foregroundStyle(Color(faded ? theme.secondaryText : theme.text))
        }
    }
}

// MARK: - Headings

private struct HeadingSettingsView: View {
    var body: some View {
        Form {
            ForEach(HeadingSettings.levels, id: \.self) { level in
                HeadingLevelRow(level: level)
            }
            Section {
                Button("Restore Defaults") {
                    HeadingSettings.reset()
                    announceChange()
                }
            } footer: {
                Text("Subsection settings also apply to deeper headings (#### and below).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

/// Size and weight for one heading level, with a preview in the chosen font.
private struct HeadingLevelRow: View {
    let level: Int
    @AppStorage private var size: Double
    @AppStorage private var weight: String

    init(level: Int) {
        self.level = level
        _size = AppStorage(wrappedValue: HeadingSettings.defaultSize(level), HeadingSettings.sizeKey(level))
        _weight = AppStorage(wrappedValue: HeadingSettings.defaultWeight(level).rawValue, HeadingSettings.weightKey(level))
    }

    var body: some View {
        Section {
            Stepper(value: $size, in: HeadingSettings.sizeRange, step: 1) {
                HStack {
                    Text("Size")
                    Spacer()
                    Text("\(Int(size)) pt").monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Picker("Weight", selection: $weight) {
                ForEach(HeadingWeight.allCases) { Text($0.title).tag($0.rawValue) }
            }
        } header: {
            HStack(alignment: .firstTextBaseline) {
                Text(HeadingSettings.title(level))
                Spacer()
                Text("Preview")
                    .font(Font(HeadingSettings.font(level: level)))
                    .foregroundStyle(.primary)
                    .id("\(size)-\(weight)")   // re-read the stored font when either setting changes
            }
        }
        .onChange(of: size) { announceChange() }
        .onChange(of: weight) { announceChange() }
    }
}

// MARK: - Paper

private struct PaperSettings: View {
    @AppStorage(Paper.styleKey) private var style = PaperStyle.plain.rawValue
    @AppStorage(Paper.sizeKey) private var size = Paper.defaultSize

    var body: some View {
        Form {
            Picker("Background", selection: $style) {
                ForEach(PaperStyle.allCases) { Text($0.title).tag($0.rawValue) }
            }
            Picker("Grid size", selection: $size) {
                Text("Small").tag(20.0)
                Text("Medium").tag(24.0)
                Text("Large").tag(28.0)
            }
            .disabled(style == PaperStyle.plain.rawValue)
            Text("With a grid, every line and column snaps to it, like writing in a dotted notebook.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .formStyle(.grouped)
        .onChange(of: style) { announceChange() }
        .onChange(of: size) { announceChange() }
    }
}
