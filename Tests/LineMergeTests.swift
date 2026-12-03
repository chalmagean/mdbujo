import Foundation

let lineMergeTests: [TestCase] = [
    TestCase(name: "merge: edits to different lines are both kept") {
        expectEqual(LineMerge.merge(base: "# Day\n\n• A\n• B\n",
                                    mine: "# Day\n\n× A\n• B\n",
                                    theirs: "# Day\n\n• A\n• B\n• C\n"),
                    "# Day\n\n× A\n• B\n• C\n")
    },
    TestCase(name: "merge: lines added in the same place are both kept") {
        expectEqual(LineMerge.merge(base: "# Day\n\n", mine: "# Day\n\n• Mine\n", theirs: "# Day\n\n• Theirs\n"),
                    "# Day\n\n• Mine\n• Theirs\n")
    },
    TestCase(name: "merge: neighbouring edits don't bring back the old line") {
        expectEqual(LineMerge.merge(base: "• A\n", mine: "• A edited\n", theirs: "• A\n• B\n"), "• A edited\n• B\n")
    },
    TestCase(name: "merge: a line deleted on one side and edited on the other keeps the edit") {
        expectEqual(LineMerge.merge(base: "• A\n• B\n", mine: "• B\n", theirs: "• A edited\n• B\n"), "• A edited\n• B\n")
    },
    TestCase(name: "merge: a line deleted on one side stays deleted") {
        expectEqual(LineMerge.merge(base: "• A\n• B\n", mine: "• B\n", theirs: "• A\n• B\n• C\n"), "• B\n• C\n")
    },
    TestCase(name: "merge: the same line edited differently keeps both edits") {
        expectEqual(LineMerge.merge(base: "• A\n", mine: "• A one\n", theirs: "• A two\n"), "• A one\n• A two\n")
    },
    TestCase(name: "union: entries on both sides aren't repeated, and a closed task stays closed") {
        expectEqual(LineMerge.union("# Day\n\n• A\n• Mine\n", "# Day\n\n× A\n• Theirs\n"),
                    "# Day\n\n× A\n• Mine\n• Theirs\n")
    },
    TestCase(name: "union: code blocks added on both sides stay whole") {
        expectEqual(LineMerge.merge(base: "", mine: "```\na\n```", theirs: "```\nb\n```"), "```\na\n```\n```\nb\n```")
    },
    TestCase(name: "the caret stays with its line when lines are added above it") {
        let old = "# Day\n\n• Call\n"
        let new = "# Day\n\n• Added\n• Call\n"
        let caret = (old as NSString).range(of: "Call").location
        expectEqual(LineMerge.position(caret, from: old, to: new), (new as NSString).range(of: "Call").location)
    },
    TestCase(name: "the caret stays on the page when its line is gone") {
        let position = LineMerge.position(11, from: "# Day\n\n• Call\n", to: "# Day")
        expect((0...5).contains(position), "\(position)")
    },
]
