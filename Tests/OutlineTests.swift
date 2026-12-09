import Foundation

let outlineTests: [TestCase] = [
    TestCase(name: "childCount counts the lines nested under an item") {
        let lines = ["• Project", "  – note", "  • step", "    – detail", "• Other"]
        expectEqual(Outline.childCount(of: 0, in: lines), 3)
        expectEqual(Outline.childCount(of: 2, in: lines), 1)
        expectEqual(Outline.childCount(of: 1, in: lines), 0)
        expectEqual(Outline.childCount(of: 4, in: lines), 0)
    },
    TestCase(name: "childCount includes children after blank lines") {
        expectEqual(Outline.childCount(of: 0, in: ["• a", "  – x", "", "  – y"]), 3)
        expectEqual(Outline.childCount(of: 0, in: ["• a", "", "  ", "  – x"]), 3)
    },
    TestCase(name: "childCount leaves out blank lines after the last child") {
        expectEqual(Outline.childCount(of: 0, in: ["• a", "  – x", "", "• b"]), 1)
        expectEqual(Outline.childCount(of: 0, in: ["• a", "  – x", "    ", ""]), 1)
        expectEqual(Outline.childCount(of: 0, in: ["• a", "", "• b", "  – y"]), 0)
    },
    TestCase(name: "childCount treats a tab as two columns") {
        expectEqual(Outline.childCount(of: 0, in: ["  • a", "\t\t– deeper", "\t– same level"]), 1)
    },
    TestCase(name: "childCount nests whatever starts with more whitespace, as the file has it") {
        expectEqual(Outline.childCount(of: 0, in: ["~ a", " × b", " • c", "• d"]), 2)
        expectEqual(Outline.childCount(of: 1, in: ["• a", " – x", "  – one more space", " – same"]), 1)
    },
    TestCase(name: "childCount stops at a heading, however far it's indented") {
        expectEqual(Outline.childCount(of: 0, in: ["• a", "  – x", "  ## Later", "  – y"]), 1)
    },
]
