import Foundation

let navigationHistoryTests: [TestCase] = [
    TestCase(name: "a new history can't go back or forward") {
        var history = NavigationHistory<String>()
        expect(!history.canGoBack)
        expect(!history.canGoForward)
        expectEqual(history.back(from: "today"), nil)
        expectEqual(history.forward(from: "today"), nil)
    },
    TestCase(name: "back returns to the place left, and forward returns again") {
        var history = NavigationHistory<String>()
        history.leave("today")
        expect(history.canGoBack)

        expectEqual(history.back(from: "@Ana"), "today")
        expect(!history.canGoBack)
        expect(history.canGoForward)

        expectEqual(history.forward(from: "today"), "@Ana")
        expect(history.canGoBack)
        expect(!history.canGoForward)
    },
    TestCase(name: "back steps through places most recent first") {
        var history = NavigationHistory<String>()
        history.leave("today")
        history.leave("@Ana")
        expectEqual(history.back(from: "Projects"), "@Ana")
        expectEqual(history.back(from: "@Ana"), "today")
        expectEqual(history.back(from: "today"), nil)
    },
    TestCase(name: "going somewhere new forgets the way forward") {
        var history = NavigationHistory<String>()
        history.leave("today")
        _ = history.back(from: "@Ana")
        history.leave("today")
        expect(!history.canGoForward)
        expectEqual(history.back(from: "Projects"), "today")
    },
    TestCase(name: "leaving the same place twice in a row records it once") {
        var history = NavigationHistory<String>()
        history.leave("today")
        history.leave("today")
        expectEqual(history.back(from: "@Ana"), "today")
        expect(!history.canGoBack)
    },
    TestCase(name: "back skips places that are the one you're on") {
        var history = NavigationHistory<String>()
        history.leave("today")
        history.leave("@Ana")
        expectEqual(history.back(from: "@Ana"), "today")
    },
    TestCase(name: "history keeps only the most recent places") {
        var history = NavigationHistory<Int>(limit: 3)
        (1...5).forEach { history.leave($0) }
        expectEqual(history.back(from: 6), 5)
        expectEqual(history.back(from: 5), 4)
        expectEqual(history.back(from: 4), 3)
        expectEqual(history.back(from: 3), nil)
    },
    TestCase(name: "places can be renamed or dropped everywhere in the history") {
        var history = NavigationHistory<String>()
        history.leave("Ideas")
        history.leave("today")
        history.leave("Old")
        _ = history.back(from: "@Ana")

        history.update { $0 == "Ideas" ? "Plans" : $0 }
        history.removeAll { $0 == "Old" }

        expect(history.canGoForward, "the forward entry @Ana is kept")
        expectEqual(history.back(from: "Old"), "today")
        expectEqual(history.back(from: "today"), "Plans")
    },
]
