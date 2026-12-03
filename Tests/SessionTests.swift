import Foundation

/// A session backed by throwaway defaults, so tests never touch the app's own.
private func makeSession() -> JournalSession {
    JournalSession(defaults: UserDefaults(suiteName: "mdbujo-tests-\(UUID().uuidString)")!)
}

let sessionTests: [TestCase] = [
    TestCase(name: "reopens every journal that was open, in the same order") {
        let session = makeSession()
        let a = makeTempDir().path, b = makeTempDir().path
        session.save(openPaths: [a, b])
        expectEqual(session.pathsToReopen(mostRecent: b), [a, b])
    },
    TestCase(name: "a journal folder that's gone isn't reopened") {
        let session = makeSession()
        let a = makeTempDir().path
        session.save(openPaths: [a, "/nonexistent/journal"])
        expectEqual(session.pathsToReopen(mostRecent: nil), [a])
    },
    TestCase(name: "a journal open twice is reopened once") {
        let session = makeSession()
        let a = makeTempDir().path
        session.save(openPaths: [a, a])
        expectEqual(session.pathsToReopen(mostRecent: nil), [a])
    },
    TestCase(name: "with no journals left open, the most recent one opens") {
        let session = makeSession()
        let recent = makeTempDir().path
        expectEqual(session.pathsToReopen(mostRecent: recent), [recent])
        session.save(openPaths: [])
        expectEqual(session.pathsToReopen(mostRecent: recent), [recent])
        expectEqual(session.pathsToReopen(mostRecent: nil), [])
    },
    TestCase(name: "remembers where each journal's window was") {
        let session = makeSession()
        let frame = CGRect(x: 120, y: 80, width: 1000, height: 700)
        session.saveFrame(frame, for: "/journals/acme")
        expectEqual(session.frame(for: "/journals/acme"), frame)
        expectEqual(session.frame(for: "/journals/other"), nil)
    },
]
