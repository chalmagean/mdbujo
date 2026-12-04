import SwiftUI

/// Tells open editors to pick up a changed look setting.
func announceChange() {
    NotificationCenter.default.post(name: .appearanceSettingsChanged, object: nil)
}

/// A small page in the theme's colours: a heading and a few BuJo entries.
struct ThemeSwatch: View {
    let theme: Theme
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Aa").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color(theme.heading))
                entry("□", Color(theme.text), "Task")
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

    func entry(_ symbol: String, _ color: Color, _ text: String, faded: Bool = false) -> some View {
        HStack(spacing: 6) {
            Text(symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(color).frame(width: 10)
            Text(text).font(.system(size: 12))
                .foregroundStyle(Color(faded ? theme.secondaryText : theme.text))
        }
    }
}

/// Size and weight for one heading level, with a preview in the chosen font.
struct HeadingLevelRow: View {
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

/// The page background and the height of its rows.
struct PaperControls: View {
    @AppStorage(Paper.styleKey) private var style = PaperStyle.plain.rawValue
    @AppStorage(Paper.sizeKey) private var size = Paper.defaultSize

    private var isPlain: Bool { style == PaperStyle.plain.rawValue }

    /// Plain paper has no grid, but on the Mac the size still spaces its lines. The iPhone has a slider for that.
    private var sizeTitle: String {
        #if os(macOS)
        return isPlain ? "Line height" : "Grid size"
        #else
        return "Grid size"
        #endif
    }

    var body: some View {
        Picker("Background", selection: $style) {
            ForEach(PaperStyle.allCases) { Text($0.title).tag($0.rawValue) }
        }
        .onChange(of: style) { announceChange() }
        Picker(sizeTitle, selection: $size) {
            Text("Small").tag(20.0)
            Text("Medium").tag(24.0)
            Text("Large").tag(28.0)
        }
        #if !os(macOS)
        .disabled(isPlain)
        #endif
        .onChange(of: size) { announceChange() }
        Text("With a grid, every line and column snaps to it, like writing in a dotted notebook.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
