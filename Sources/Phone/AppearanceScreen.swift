import SwiftUI

/// Themes and text sizes. The page stays visible above it, so changes show as they're made.
struct AppearanceScreen: View {
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id
    @AppStorage(TextSize.key) private var textSize = TextSize.standard
    @AppStorage(Paper.styleKey) private var paperStyle = PaperStyle.plain.rawValue
    @AppStorage(LineSpacing.key) private var lineSpacing = LineSpacing.standard
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 92), spacing: 14)]

    var body: some View {
        NavigationStack {
            Form {
                Section("Theme") {
                    LazyVGrid(columns: columns, spacing: 16) {
                        ForEach(Theme.all) { theme in
                            ThemeSwatch(theme: theme, isSelected: themeID == theme.id)
                                .onTapGesture { themeID = theme.id }
                        }
                    }
                    .padding(.vertical, 8)
                }
                Section("Paper") { PaperControls() }
                Section {
                    Slider(value: $textSize, in: TextSize.range, step: 1) {
                        Text("Text size")
                    } minimumValueLabel: {
                        Text("A").font(.system(size: 13))
                    } maximumValueLabel: {
                        Text("A").font(.system(size: 24))
                    }
                } header: {
                    HStack {
                        Text("Text Size")
                        Spacer()
                        Text("\(Int(textSize)) pt").monospacedDigit()
                    }
                }
                Section {
                    Slider(value: $lineSpacing, in: LineSpacing.range, step: 1) {
                        Text("Line spacing")
                    } minimumValueLabel: {
                        Text("Tight").font(.caption)
                    } maximumValueLabel: {
                        Text("Loose").font(.caption)
                    }
                } header: {
                    HStack {
                        Text("Line Spacing")
                        Spacer()
                        Text("\(Int(lineSpacing)) pt").monospacedDigit()
                    }
                } footer: {
                    if paperStyle != PaperStyle.plain.rawValue { Text("The paper's grid size sets the spacing.") }
                }
                .disabled(paperStyle != PaperStyle.plain.rawValue)
                ForEach(HeadingSettings.levels, id: \.self) { HeadingLevelRow(level: $0) }
                Section {
                    Button("Restore Default Sizes and Spacing") {
                        HeadingSettings.reset()
                        textSize = TextSize.standard
                        lineSpacing = LineSpacing.standard
                        announceChange()
                    }
                }
            }
            .navigationTitle("Appearance")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .themed(Theme.named(themeID))
        .presentationDetents([.medium, .large])
        .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        .onChange(of: themeID) { announceChange() }
        .onChange(of: textSize) { announceChange() }
        .onChange(of: lineSpacing) { announceChange() }
    }
}

extension View {
    /// The theme's tint, and light or dark to match it; System leaves both to iOS.
    func themed(_ theme: Theme) -> some View {
        let tint: Color? = theme.isSystem ? nil : Color(theme.accent)
        let scheme: ColorScheme? = theme.isDark.map { $0 ? .dark : .light }
        return self.tint(tint).preferredColorScheme(scheme)
    }
}
