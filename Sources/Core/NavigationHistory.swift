import Foundation

/// The places a window has been, for Back and Forward, like a browser's history.
/// Whoever navigates calls `leave` with the place it's leaving; Back and Forward are told
/// where the window is now, so they can bring it back again.
struct NavigationHistory<Place: Equatable> {
    private var backStack: [Place] = []
    private var forwardStack: [Place] = []
    private let limit: Int

    init(limit: Int = 100) {
        self.limit = limit
    }

    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    /// Records the place being left for somewhere new; the way forward is forgotten.
    mutating func leave(_ place: Place) {
        forwardStack.removeAll()
        guard backStack.last != place else { return }
        backStack.append(place)
        if backStack.count > limit { backStack.removeFirst(backStack.count - limit) }
    }

    /// The place before `current`, if any; `current` becomes the way forward.
    mutating func back(from current: Place) -> Place? {
        step(from: current, taking: &backStack, keeping: &forwardStack)
    }

    /// The place `back` came from, if any; `current` becomes the way back.
    mutating func forward(from current: Place) -> Place? {
        step(from: current, taking: &forwardStack, keeping: &backStack)
    }

    /// Changes places throughout the history, e.g. when a page is renamed.
    mutating func update(_ transform: (Place) -> Place) {
        backStack = backStack.map(transform)
        forwardStack = forwardStack.map(transform)
    }

    /// Forgets places throughout the history, e.g. when a page is deleted.
    mutating func removeAll(where shouldRemove: (Place) -> Bool) {
        backStack.removeAll(where: shouldRemove)
        forwardStack.removeAll(where: shouldRemove)
    }

    private func step(from current: Place, taking source: inout [Place], keeping other: inout [Place]) -> Place? {
        // A place that's the one already shown would be a step that goes nowhere
        while let place = source.popLast() {
            guard place != current else { continue }
            if other.last != current { other.append(current) }
            return place
        }
        return nil
    }
}
