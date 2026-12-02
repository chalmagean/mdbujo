import Foundation

let outlineTests: [TestCase] = [
    TestCase(name: "childCount counts the lines nested under an item") {
        let lines = ["• Project", "  – note", "  • step", "    – detail", "• Other"]
        expectEqual(Outline.childCount(of: 0, in: lines), 3)
        expectEqual(Outline.childCount(of: 2, in: lines), 1)
        expectEqual(Outline.childCount(of: 1, in: lines), 0)
        expectEqual(Outline.childCount(of: 4, in: lines), 0)
    },
    TestCase(name: "childCount stops at a blank line") {
        expectEqual(Outline.childCount(of: 0, in: ["• a", "  – x", "", "  – y"]), 1)
    },
    TestCase(name: "childCount treats a tab as two columns") {
        expectEqual(Outline.childCount(of: 0, in: ["  • a", "\t\t– deeper", "\t– same level"]), 1)
    },
]
