import Foundation

let migrationTests: [TestCase] = [
    TestCase(name: "extract carries open tasks and marks them migrated") {
        let source = """
        # Tuesday

        • Call accountant
        × Ship fix
        – Note stays
        ○ Event stays
        • ~~Cancelled stays~~
        * • Priority task

        """
        let result = Migration.extractOpenTasks(from: source)
        expectEqual(result.carried, ["• Call accountant", "* • Priority task"])
        expectEqual(result.updated, """
        # Tuesday

        > Call accountant
        × Ship fix
        – Note stays
        ○ Event stays
        • ~~Cancelled stays~~
        * > Priority task

        """)
    },
    TestCase(name: "extract carries a task's subtree, minus closed children") {
        let source = """
        • Project
          – context note
          × finished step
          • open step
            – detail
        • Other
        """
        let result = Migration.extractOpenTasks(from: source)
        expectEqual(result.carried, [
            "• Project",
            "  – context note",
            "  • open step",
            "    – detail",
            "• Other",
        ])
        expectEqual(result.updated, """
        > Project
          – context note
          × finished step
          > open step
            – detail
        > Other
        """)
    },
    TestCase(name: "extract keeps children after a blank line with their task") {
        let source = """
        • Project
          × finished step

            – detail of the finished step

          • open step
        """
        let result = Migration.extractOpenTasks(from: source)
        expectEqual(result.carried, ["• Project", "  • open step"])
        expectEqual(result.updated, """
        > Project
          × finished step

            – detail of the finished step

          > open step
        """)
    },
    TestCase(name: "extract handles an open task nested under a note") {
        let source = """
        – Client X
          • Send invoice
        """
        let result = Migration.extractOpenTasks(from: source)
        expectEqual(result.carried, ["• Send invoice"])
        expectEqual(result.updated, "– Client X\n  > Send invoice")
    },
    TestCase(name: "extract with nothing open changes nothing") {
        let source = "# Day\n\n× done\n– note\n"
        let result = Migration.extractOpenTasks(from: source)
        expectEqual(result.carried, [])
        expectEqual(result.updated, source)
    },
    TestCase(name: "counts open tasks at any depth, ignoring closed and cancelled ones") {
        let source = """
        # Day

        – Staging Checks
          – #795:
            × uploaded HEIC
            • upload a JPEG
            • generate PDFs
        * • priority
        > moved
        < scheduled → 2026-12-10
        • ~~dropped~~
        ○ event
        """
        expectEqual(Migration.openTaskCount(in: source), 3)
        expectEqual(Migration.openTaskCount(in: "# Day\n\n× done\n"), 0)
    },
    TestCase(name: "open tasks can be counted in one section only") {
        let monthly = "# December 2026\n\n## Calendar\n\n• not a task list\n\n## Tasks\n\n• a\n  • nested\n× done\n~ theirs\n\n## Notes\n\n• elsewhere\n"
        expectEqual(Migration.openTaskCount(in: monthly, underHeading: "## Tasks"), 2)
        expectEqual(Migration.openTaskCount(in: "# December 2026\n\n• loose\n", underHeading: "## Tasks"), 0)
    },
    TestCase(name: "insert places lines right after the title heading") {
        let today = "# Wednesday\n\n– existing\n"
        expectEqual(Migration.insert(["• a", "• b"], into: today),
                    "# Wednesday\n\n• a\n• b\n– existing\n")
        expectEqual(Migration.insert(["• a"], into: "# Wednesday\n\n"),
                    "# Wednesday\n\n• a\n")
    },
    TestCase(name: "insert without a title puts lines at the top") {
        expectEqual(Migration.insert(["• a"], into: "– existing\n"), "• a\n– existing\n")
        expectEqual(Migration.insert(["• a"], into: ""), "• a\n")
    },
    TestCase(name: "insert under a named heading") {
        let monthly = "# December 2026\n\n## Calendar\n\n01 Tue\n\n## Tasks\n\n"
        expectEqual(Migration.insert(["• a"], into: monthly, underHeading: "## Tasks"),
                    "# December 2026\n\n## Calendar\n\n01 Tue\n\n## Tasks\n\n• a\n")
        expectEqual(Migration.insert(["• a"], into: "# X\n", underHeading: "## Tasks"),
                    "# X\n\n## Tasks\n\n• a\n")
    },
    TestCase(name: "append adds lines to the end of a document") {
        expectEqual(Migration.append(["• a"], to: "# Day\n\n– x\n"), "# Day\n\n– x\n• a\n")
        expectEqual(Migration.append(["• a"], to: "# Day\n\n– x"), "# Day\n\n– x\n• a\n")
        expectEqual(Migration.append(["• a"], to: "# Day\n\n"), "# Day\n\n• a\n")
    },
]
