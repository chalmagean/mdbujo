#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// A colour theme for the page, chosen in Settings. "System" follows macOS light/dark;
/// every other theme has fixed colours and sets the app's appearance to match its background.
struct Theme: Identifiable {
    let id: String
    let name: String
    /// Whether this theme is dark (nil: follow the system).
    let isDark: Bool?

    let background: NSColor
    let text: NSColor
    /// Notes, closed tasks, weekdays: quieter than the text.
    let secondaryText: NSColor
    /// Markdown markers (`#`, `**`), cancelled entries: barely there.
    let faintText: NSColor
    let heading: NSColor
    let link: NSColor
    let selection: NSColor

    let done: NSColor
    let migrated: NSColor
    let event: NSColor
    let priority: NSColor
    let inspiration: NSColor
    let tag: NSColor
    let weekend: NSColor

    /// The sidebar and other chrome around the page.
    let sidebar: NSColor
    /// Selection, today, buttons: the app's tint.
    let accent: NSColor
    /// Text drawn on top of the accent (the selected day in the calendar).
    let onAccent: NSColor

    static let storageKey = "theme"

    /// System leaves the chrome to macOS (materials, vibrancy); other themes paint it.
    var isSystem: Bool { id == Theme.system.id }

    /// The theme chosen in Settings, or System when none (or an unknown one) is stored.
    static var current: Theme {
        named(UserDefaults.standard.string(forKey: storageKey))
    }

    static func named(_ id: String?) -> Theme {
        all.first { $0.id == id } ?? system
    }

    #if os(macOS)
    /// Puts the current theme's appearance on the whole app, so the sidebar matches the page.
    static func applyAppearance() {
        NSApp.appearance = current.isDark.flatMap { NSAppearance(named: $0 ? .darkAqua : .aqua) }
    }
    #endif

    // MARK: - The themes

    static let all: [Theme] = [system, paper, linen, graphite, midnight, solarizedLight, solarizedDark, nord]

    #if os(macOS)
    static let system = Theme(
        id: "system", name: "System", isDark: nil,
        background: .textBackgroundColor, text: .labelColor,
        secondaryText: .secondaryLabelColor, faintText: .tertiaryLabelColor,
        heading: .labelColor, link: .linkColor, selection: .selectedTextBackgroundColor,
        done: .systemGreen, migrated: .systemBlue, event: .systemOrange,
        priority: .systemRed, inspiration: .systemYellow, tag: .systemPurple, weekend: .systemOrange,
        sidebar: .windowBackgroundColor, accent: .controlAccentColor, onAccent: .white)
    #else
    static let system = Theme(
        id: "system", name: "System", isDark: nil,
        background: .systemBackground, text: .label,
        secondaryText: .secondaryLabel, faintText: .tertiaryLabel,
        heading: .label, link: .link, selection: .tintColor.withAlphaComponent(0.3),
        done: .systemGreen, migrated: .systemBlue, event: .systemOrange,
        priority: .systemRed, inspiration: .systemYellow, tag: .systemPurple, weekend: .systemOrange,
        sidebar: .secondarySystemBackground, accent: .tintColor, onAccent: .white)
    #endif

    static let paper = fixed(
        id: "paper", name: "Paper", dark: false,
        background: 0xFBF8F1, text: 0x3B3631, heading: 0x2A2622, link: 0x2F6FAD, selection: 0xE9DFC8,
        done: 0x5E8C4A, migrated: 0x3F72A6, event: 0xC4782A,
        priority: 0xC0463A, inspiration: 0xC99A1E, tag: 0x8A5AA6)

    static let linen = fixed(
        id: "linen", name: "Linen", dark: false,
        background: 0xF4EFE6, text: 0x4A4038, heading: 0x9A4B2F, link: 0x9A4B2F, selection: 0xE6D8C2,
        done: 0x6B8A3E, migrated: 0x55789A, event: 0xB86B2E,
        priority: 0xB23A2E, inspiration: 0xB8901F, tag: 0x8F5B7A)

    static let graphite = fixed(
        id: "graphite", name: "Graphite", dark: true,
        background: 0x232427, text: 0xD9D9DC, heading: 0xF2F2F4, link: 0x7FB2F0, selection: 0x3A3D44,
        done: 0x8CC07A, migrated: 0x7FA8E0, event: 0xE6A05A,
        priority: 0xF07067, inspiration: 0xE8C657, tag: 0xC09BE0)

    static let midnight = fixed(
        id: "midnight", name: "Midnight", dark: true,
        background: 0x18202E, text: 0xCAD3E2, heading: 0xE9EEF6, link: 0x6FB7E8, selection: 0x2C3A52,
        done: 0x7CC4A0, migrated: 0x7AA7F0, event: 0xF0A868,
        priority: 0xEF6F7A, inspiration: 0xEBCB6B, tag: 0xB49CF0)

    // Solarized by Ethan Schoonover (MIT): https://ethanschoonover.com/solarized/
    static let solarizedLight = fixed(
        id: "solarized-light", name: "Solarized Light", dark: false,
        background: 0xFDF6E3, text: 0x586E75, heading: 0x073642, link: 0x268BD2, selection: 0xEEE8D5,
        done: 0x859900, migrated: 0x268BD2, event: 0xCB4B16,
        priority: 0xDC322F, inspiration: 0xB58900, tag: 0x6C71C4)

    static let solarizedDark = fixed(
        id: "solarized-dark", name: "Solarized Dark", dark: true,
        background: 0x002B36, text: 0x93A1A1, heading: 0xEEE8D5, link: 0x268BD2, selection: 0x0A4555,
        done: 0x859900, migrated: 0x268BD2, event: 0xCB4B16,
        priority: 0xDC322F, inspiration: 0xB58900, tag: 0x6C71C4)

    // Nord by Arctic Ice Studio (MIT): https://www.nordtheme.com
    static let nord = fixed(
        id: "nord", name: "Nord", dark: true,
        background: 0x2E3440, text: 0xD8DEE9, heading: 0xECEFF4, link: 0x88C0D0, selection: 0x434C5E,
        done: 0xA3BE8C, migrated: 0x81A1C1, event: 0xD08770,
        priority: 0xBF616A, inspiration: 0xEBCB8B, tag: 0xB48EAD)

    /// A theme with fixed colours; the quieter text shades are the text colour faded.
    private static func fixed(id: String, name: String, dark: Bool,
                              background: Int, text: Int, heading: Int, link: Int, selection: Int,
                              done: Int, migrated: Int, event: Int,
                              priority: Int, inspiration: Int, tag: Int) -> Theme {
        let textColor = NSColor(hex: text)
        let backgroundColor = NSColor(hex: background)
        // The sidebar sits a shade apart from the page: darker on dark themes, a touch inkier on light ones
        let sidebarColor = dark
            ? backgroundColor.blended(withFraction: 0.22, of: .black)!
            : backgroundColor.blended(withFraction: 0.05, of: textColor)!
        return Theme(
            id: id, name: name, isDark: dark,
            background: NSColor(hex: background), text: textColor,
            secondaryText: textColor.withAlphaComponent(0.65), faintText: textColor.withAlphaComponent(0.38),
            heading: NSColor(hex: heading), link: NSColor(hex: link), selection: NSColor(hex: selection),
            done: NSColor(hex: done), migrated: NSColor(hex: migrated), event: NSColor(hex: event),
            priority: NSColor(hex: priority), inspiration: NSColor(hex: inspiration),
            tag: NSColor(hex: tag), weekend: NSColor(hex: event),
            sidebar: sidebarColor, accent: NSColor(hex: link),
            // Dark themes have light accents: dark text reads better on them than white
            onAccent: dark ? backgroundColor : .white)
    }
}

extension NSColor {
    /// A colour from a 0xRRGGBB literal.
    convenience init(hex: Int) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

// MARK: - Text size

/// The size of ordinary text; headings without a size of their own follow it.
enum TextSize {
    static let key = "text.size"
    static let range: ClosedRange<Double> = 13...26
    #if os(macOS)
    static let standard: Double = 15
    #else
    static let standard: Double = 17
    #endif

    static var current: Double {
        let stored = UserDefaults.standard.double(forKey: key)
        return stored > 0 ? min(max(stored, range.lowerBound), range.upperBound) : standard
    }
}

/// The gap between lines, in points at the standard text size; it grows with the text.
enum LineSpacing {
    // The iPhone's slider
    static let key = "text.lineSpacing"
    static let range: ClosedRange<Double> = 0...14
    static let standard: Double = 6

    static var current: Double {
        #if os(macOS)
        // 15 pt text is 18 pt tall; what's left of the row is shared by the gaps within and after a paragraph
        return (Paper.size - 18) / 2
        #else
        let stored = UserDefaults.standard.object(forKey: key) as? Double ?? standard
        return min(max(stored, range.lowerBound), range.upperBound)
        #endif
    }
}

// MARK: - Headings

/// How heavy a heading's font is, as offered in Settings.
enum HeadingWeight: String, CaseIterable, Identifiable {
    case regular, medium, semibold, bold

    var id: String { rawValue }
    var title: String { rawValue.capitalized }

    var fontWeight: NSFont.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }
}

/// Heading sizes and weights, chosen in Settings. Level 3 covers `###` and deeper.
enum HeadingSettings {
    static let levels = [1, 2, 3]
    static let sizeRange: ClosedRange<Double> = 12...32

    static func sizeKey(_ level: Int) -> String { "headings.h\(level).size" }
    static func weightKey(_ level: Int) -> String { "headings.h\(level).weight" }

    static func defaultSize(_ level: Int) -> Double {
        // In proportion to the text: 20, 17 and 15 on the Mac
        [5, 2, 0][min(level, 3) - 1] + Double(Styler.bodySize)
    }

    static func defaultWeight(_ level: Int) -> HeadingWeight {
        level <= 2 ? .semibold : .medium
    }

    static func title(_ level: Int) -> String {
        ["Title  #", "Section  ##", "Subsection  ###"][min(level, 3) - 1]
    }

    /// The font for a heading of any level (1–6), from the stored settings.
    static func font(level: Int) -> NSFont {
        let level = min(level, 3)
        let stored = UserDefaults.standard.double(forKey: sizeKey(level))
        let size = stored > 0 ? min(max(stored, sizeRange.lowerBound), sizeRange.upperBound) : defaultSize(level)
        let weight = HeadingWeight(rawValue: UserDefaults.standard.string(forKey: weightKey(level)) ?? "")
            ?? defaultWeight(level)
        return NSFont.systemFont(ofSize: CGFloat(size), weight: weight.fontWeight)
    }

    static func reset() {
        for level in levels {
            UserDefaults.standard.removeObject(forKey: sizeKey(level))
            UserDefaults.standard.removeObject(forKey: weightKey(level))
        }
    }
}

extension Notification.Name {
    /// Posted when a look setting changes (paper, theme, headings), so editors restyle and redraw.
    static let appearanceSettingsChanged = Notification.Name("MDBujoAppearanceSettingsChanged")
}
