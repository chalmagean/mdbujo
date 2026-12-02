import Foundation

// A tiny test harness: SwiftPM/XCTest can't run in every environment, so the
// test runner is a plain executable compiled together with the Core sources.

struct TestCase {
    let name: String
    let body: () throws -> Void
}

final class TestContext {
    static var failures: [String] = []
    static var current = ""
}

func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "",
                               file: StaticString = #fileID, line: UInt = #line) {
    if actual != expected {
        TestContext.failures.append("""
        ✗ \(TestContext.current) (\(file):\(line)) \(message)
            expected: \(String(reflecting: expected))
              actual: \(String(reflecting: actual))
        """)
    }
}

func expect(_ condition: Bool, _ message: String = "",
            file: StaticString = #fileID, line: UInt = #line) {
    if !condition {
        TestContext.failures.append("✗ \(TestContext.current) (\(file):\(line)) \(message)")
    }
}

/// Creates a fresh, empty temporary directory for file-system tests.
func makeTempDir() -> URL {
    let base = URL(fileURLWithPath: ProcessInfo.processInfo.environment["TMPDIR"] ?? NSTemporaryDirectory())
    let dir = base.appendingPathComponent("mdbujo-tests-\(UUID().uuidString)")
    try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}
