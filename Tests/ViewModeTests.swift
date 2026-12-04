import Foundation

/// The hidden parts of `line`, as the strings they cover.
private func hidden(_ line: String) -> [String] {
    Markup.hiddenRanges(in: line).map { (line as NSString).substring(with: $0) }
}

let viewModeTests: [TestCase] = [
    TestCase(name: "hybrid and rendered hide Markdown markers, not what they mark up") {
        expectEqual(hidden("## Plans"), ["## "])
        expectEqual(hidden("Some **bold** and *italic*"), ["**", "**", "*", "*"])
        expectEqual(hidden("• ~~Dropped~~"), ["~~", "~~"])
        expectEqual(hidden("Run `brew upgrade` now"), ["`", "`"])
        expectEqual(hidden("See [the docs](https://example.com)."), ["[", "](https://example.com)"])
        expectEqual(hidden("![a cat](cat.png)"), ["![", "](cat.png)"])
        expectEqual(hidden("• Call @Mike about #tax"), [])
    },
    TestCase(name: "markers inside inline code stay") {
        expectEqual(hidden("`**not bold**`"), ["`", "`"])
    },
    TestCase(name: "the shortcut goes Hybrid, Rendered, Raw and back") {
        expectEqual(ViewMode.hybrid.next, .rendered)
        expectEqual(ViewMode.rendered.next, .raw)
        expectEqual(ViewMode.raw.next, .hybrid)
    },
    TestCase(name: "each journal keeps its own view mode, Hybrid by default") {
        let defaults = UserDefaults(suiteName: "mdbujo-tests-\(UUID().uuidString)")!
        let session = JournalSession(defaults: defaults)
        expectEqual(session.viewMode(for: "/a"), .hybrid)
        session.setViewMode(.raw, for: "/a")
        expectEqual(session.viewMode(for: "/a"), .raw)
        expectEqual(session.viewMode(for: "/b"), .hybrid)
    },
]
