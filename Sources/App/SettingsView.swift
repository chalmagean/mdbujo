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

// MARK: - Paper

private struct PaperSettings: View {
    var body: some View {
        Form { PaperControls() }
            .formStyle(.grouped)
    }
}
