import Foundation

/// The part of `text` a range covers.
private func slice(_ range: NSRange, of text: String) -> String {
    (text as NSString).substring(with: range)
}

let codeBlockTests: [TestCase] = [
    // MARK: - Finding blocks

    TestCase(name: "a code block runs from fence to fence and knows its language") {
        let text = "Before\n```rust\nfn main() {}\n```\nAfter"
        let blocks = CodeBlocks.find(in: text)
        expectEqual(blocks.count, 1)
        expectEqual(blocks.first?.language, "rust")
        expectEqual(blocks.first.map { slice($0.range, of: text) }, "```rust\nfn main() {}\n```")
        expectEqual(blocks.first.map { slice($0.code, of: text) }, "fn main() {}\n")
    },
    TestCase(name: "a fence needs no language, and only the first word of its info counts") {
        expectEqual(CodeBlocks.find(in: "```\nx\n```").first?.language, "")
        expectEqual(CodeBlocks.find(in: "```Rust,ignore\nx\n```").first?.language, "rust")
        expectEqual(CodeBlocks.find(in: "``` js title=a\nx\n```").first?.language, "js")
    },
    TestCase(name: "an empty block has no code") {
        expectEqual(CodeBlocks.find(in: "```\n```").first?.code.length, 0)
    },
    TestCase(name: "an unclosed fence is not a block, so it never swallows the rest of the page") {
        expectEqual(CodeBlocks.find(in: "```rust\n• Call Ana").count, 0)
    },
    TestCase(name: "a longer fence can hold a shorter one") {
        let text = "````md\n```\nx\n```\n````"
        expectEqual(CodeBlocks.find(in: text).map { slice($0.range, of: text) }, [text])
    },
    TestCase(name: "ranges count UTF-16, like the editor") {
        let text = "🦀\n```\n🦀🦀\n```"
        expectEqual(CodeBlocks.find(in: text).first.map { slice($0.code, of: text) }, "🦀🦀\n")
    },

    // MARK: - Closing a fence automatically

    TestCase(name: "Return closes a newly typed fence") {
        expect(CodeBlocks.needsClosingFence(line: 0, in: ["```rust"]))
        expect(CodeBlocks.needsClosingFence(line: 0, in: ["```", "", "```", "old", "```"]))
    },
    TestCase(name: "Return leaves fences that are already paired alone") {
        let lines = ["```", "x", "```"]
        expect(!CodeBlocks.needsClosingFence(line: 0, in: lines))
        expect(!CodeBlocks.needsClosingFence(line: 1, in: lines))
        expect(!CodeBlocks.needsClosingFence(line: 2, in: lines))
        expect(!CodeBlocks.needsClosingFence(line: 1, in: ["````", "```js", "````"]))
    },

    // MARK: - Code is not journal content

    TestCase(name: "tasks in code aren't counted, and # comments don't end a section") {
        let text = "## Tasks\n```sh\n# a comment\n• not a task\n```\n• Real task"
        expectEqual(Migration.openTaskCount(in: text), 1)
        expectEqual(Migration.openTaskCount(in: text, underHeading: "## Tasks"), 1)
    },
    TestCase(name: "migration never rewrites code") {
        let text = "```\n• x\n~ y\n```"
        let result = Migration.extractOpenTasks(from: text)
        expectEqual(result.updated, text)
        expectEqual(result.carried, [])
    },
    TestCase(name: "a task's code block moves with it whole, blank lines and all") {
        let text = "• Fix it\n  ```\n  > a\n\n  × b\n  ```\n• Next"
        let result = Migration.extractOpenTasks(from: text)
        expectEqual(result.carried, ["• Fix it", "  ```", "  > a", "", "  × b", "  ```", "• Next"])
        expectEqual(result.updated, "> Fix it\n  ```\n  > a\n\n  × b\n  ```\n> Next")
    },
    TestCase(name: "annotations and bullets in code aren't people or waiting entries") {
        let store = JournalStore(root: makeTempDir())
        try store.write("Ask @Ana\n```swift\n@State var x\n~ y\n```\n", to: .collection("Ideas"))
        expectEqual(store.people().map(\.name), ["Ana"])
        expectEqual(store.search("@State").count, 0)
        expectEqual(store.search("var x").count, 1)
        expectEqual(store.waitingCount(), 0)
    },
    TestCase(name: "pasted code keeps its dashes and asterisks") {
        expectEqual(LineEditing.convertingMarkdownTasks("- a\n```yaml\n- b\n* c\n```"), "– a\n```yaml\n- b\n* c\n```")
    },
]
