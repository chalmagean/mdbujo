import Foundation

let allTests: [TestCase] =
    bulletLineTests + lineEditingTests + outlineTests + migrationTests + calendarTests + futureLogTests + storeTests + captureTargetsTests + scheduleTargetTests + mentionTests + waitingTests + sessionTests + inlineCodeTests + codeBlockTests + syntaxTests + lineMergeTests + syncTests + pageEditingTests + emphasisTests + slashCommandTests + markdownBlockTests + viewModeTests

var ran = 0
for test in allTests {
    TestContext.current = test.name
    let before = TestContext.failures.count
    do {
        try test.body()
    } catch {
        TestContext.failures.append("✗ \(test.name) threw: \(error)")
    }
    ran += 1
    print(TestContext.failures.count == before ? "✓ \(test.name)" : "✗ \(test.name)")
}

print("")
if TestContext.failures.isEmpty {
    print("All \(ran) tests passed.")
    exit(0)
} else {
    TestContext.failures.forEach { print($0) }
    print("\n\(TestContext.failures.count) failure(s) in \(ran) tests.")
    exit(1)
}
