import AppKit
import SwiftUI

/// Which surface a view sits on, so it gets the right background.
enum ThemeSurface {
    case page, sidebar
}

private struct Themed: ViewModifier {
    let surface: ThemeSurface
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    func body(content: Content) -> some View {
        let theme = Theme.named(themeID)
        // System keeps the native look (sidebar material, system text colours);
        // the modifiers stay in place either way so views keep their state across a theme change
        let background = theme.isSystem ? Color.clear : Color(surface == .sidebar ? theme.sidebar : theme.background)
        content
            .foregroundStyle(theme.isSystem ? AnyShapeStyle(.primary) : AnyShapeStyle(Color(theme.text)))
            .tint(Color(theme.accent))
            .scrollContentBackground(theme.isSystem ? .automatic : .hidden)
            // Fill up under the toolbar too: the sidebar panel runs the full window height and rounds
            // its own corners, so a colour that stops at the safe area reads as a cut-off block
            .background { background.ignoresSafeArea() }
    }
}

/// Paints the hosting window itself: its background and title bar (where the toolbar sits).
/// SwiftUI has no handle on the title bar's own backdrop, so this reaches the NSWindow.
private struct WindowThemer: NSViewRepresentable {
    let theme: Theme

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        // On first update the view isn't in a window yet: wait a run loop pass
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.titlebarAppearsTransparent = !theme.isSystem
            window.backgroundColor = theme.isSystem ? .windowBackgroundColor : theme.background
        }
    }
}

private struct ThemedWindow: ViewModifier {
    @AppStorage(Theme.storageKey) private var themeID = Theme.system.id

    func body(content: Content) -> some View {
        let theme = Theme.named(themeID)
        // No toolbar background of its own: one would span the full width and cover the top of the
        // floating sidebar panel, squaring off its rounded corners. The transparent title bar over
        // the window's colour is enough.
        content
            .background(WindowThemer(theme: theme))
    }
}

extension View {
    /// Paints the window this view lives in (background, title bar and toolbar) with the chosen theme.
    func themedWindow() -> some View {
        modifier(ThemedWindow())
    }

    /// Colours this view's text, tint and background from the chosen theme.
    func themed(_ surface: ThemeSurface = .page) -> some View {
        modifier(Themed(surface: surface))
    }
}
