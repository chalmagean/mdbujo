import Foundation

let lineEditingTests: [TestCase] = [
    TestCase(name: "toggleDone flips task and done, leaves others alone") {
        expectEqual(LineEditing.toggleDone("  • Call"), "  × Call")
        expectEqual(LineEditing.toggleDone("× Call"), "• Call")
        expectEqual(LineEditing.toggleDone("* • Call"), "* × Call")
        expectEqual(LineEditing.toggleDone("○ Event"), "○ Event")
        expectEqual(LineEditing.toggleDone("plain"), "plain")
    },
    TestCase(name: "toggleMigrated flips an open task and migrated, leaves others alone") {
        expectEqual(LineEditing.toggleMigrated("  • Upload a JPEG"), "  > Upload a JPEG")
        expectEqual(LineEditing.toggleMigrated("> Upload a JPEG"), "• Upload a JPEG")
        expectEqual(LineEditing.toggleMigrated("* • Call"), "* > Call")
        expectEqual(LineEditing.toggleMigrated("× Done"), "× Done")
        expectEqual(LineEditing.toggleMigrated("• ~~Dropped~~"), "• ~~Dropped~~")
        expectEqual(LineEditing.toggleMigrated("– Staging Checks"), "– Staging Checks")
        expectEqual(LineEditing.toggleMigrated("plain"), "plain")
    },
    TestCase(name: "setBullet adds, changes, and toggles off a bullet") {
        expectEqual(LineEditing.setBullet("  plain text", to: .task), "  • plain text")
        expectEqual(LineEditing.setBullet("• Call", to: .event), "○ Call")
        expectEqual(LineEditing.setBullet("○ Call", to: .event), "Call")
        expectEqual(LineEditing.setBullet("", to: .note), "– ")
    },
    TestCase(name: "toggleCancelled wraps and unwraps a task") {
        expectEqual(LineEditing.toggleCancelled("• Old idea"), "• ~~Old idea~~")
        expectEqual(LineEditing.toggleCancelled("• ~~Old idea~~"), "• Old idea")
        expectEqual(LineEditing.toggleCancelled("– note"), "– note")
    },
    TestCase(name: "toggleSignifier adds, switches, and removes") {
        expectEqual(LineEditing.toggleSignifier("• Call", .priority), "* • Call")
        expectEqual(LineEditing.toggleSignifier("* • Call", .priority), "• Call")
        expectEqual(LineEditing.toggleSignifier("* • Call", .inspiration), "! • Call")
        expectEqual(LineEditing.toggleSignifier("plain", .priority), "plain")
    },
    TestCase(name: "continuation keeps the bullet type, resets closed tasks") {
        expectEqual(LineEditing.continuation(after: "  • Call"), .prefix("  • "))
        expectEqual(LineEditing.continuation(after: "* × Done"), .prefix("• "))
        expectEqual(LineEditing.continuation(after: "○ Event"), .prefix("○ "))
        expectEqual(LineEditing.continuation(after: "– note"), .prefix("– "))
        expectEqual(LineEditing.continuation(after: "  plain"), .prefix("  "))
        expectEqual(LineEditing.continuation(after: "  • "), .endList)
    },
    TestCase(name: "continuation after a calendar day indents under the day") {
        expectEqual(LineEditing.continuation(after: "01 Tue Invoice Acme"), .prefix("  "))
        expectEqual(LineEditing.continuation(after: "7 Mon"), .prefix("  "))
        expectEqual(LineEditing.continuation(after: "  ○ Dentist"), .prefix("  ○ "))
    },
    TestCase(name: "recognizes monthly calendar lines") {
        expect(LineEditing.isCalendarLine("01 Tue"))
        expect(LineEditing.isCalendarLine("12 Sat Party"))
        expect(LineEditing.isCalendarLine("3 Wed x"))
        expect(!LineEditing.isCalendarLine("01 Tuesday"))
        expect(!LineEditing.isCalendarLine("2026 was good"))
        expect(!LineEditing.isCalendarLine("• 01 Tue"))
    },
    TestCase(name: "substitution turns typed shortcuts into BuJo symbols") {
        expectEqual(LineEditing.substitution(forTypedLine: "."), "• ")
        expectEqual(LineEditing.substitution(forTypedLine: "  -"), "  – ")
        expectEqual(LineEditing.substitution(forTypedLine: "o"), "○ ")
        expectEqual(LineEditing.substitution(forTypedLine: "x"), "× ")
        expectEqual(LineEditing.substitution(forTypedLine: "* ."), "* • ")
        expect(LineEditing.substitution(forTypedLine: "hello") == nil)
    },
    TestCase(name: "substitution turns a typed Markdown checkbox into a task") {
        expectEqual(LineEditing.substitution(forTypedLine: "[ ]"), "• ")
        expectEqual(LineEditing.substitution(forTypedLine: "  [x]"), "  × ")
        // "- " has already become a note by the time the checkbox is typed
        expectEqual(LineEditing.substitution(forTypedLine: "  – [ ]"), "  • ")
        expectEqual(LineEditing.substitution(forTypedLine: "* [ ]"), "• ")
        expect(LineEditing.substitution(forTypedLine: "[") == nil)
        expect(LineEditing.substitution(forTypedLine: "[-]") == nil)
        expect(LineEditing.substitution(forTypedLine: "– Text [ ]") == nil)
        expect(LineEditing.substitution(forTypedLine: "– [ ] Text") == nil)
    },
    TestCase(name: "converts pasted checkboxes without a list marker") {
        expectEqual(LineEditing.convertingMarkdownTasks("[ ] Call\n  [x] Sent\n[x](https://a.b)"), "• Call\n  × Sent\n[x](https://a.b)")
    },
    TestCase(name: "converts pasted Markdown checkboxes and list items to BuJo bullets") {
        let pasted = """
        - [ ] foo bar baz.
        * [x] shipped
          + [X] nested done
        - [-] dropped
        - [ ]
        - plain list item
        * starred item
          + nested plus item
        * • priority task stays
        ---
        -not a list
        Some prose with [ ] brackets
        """
        expectEqual(LineEditing.convertingMarkdownTasks(pasted), [
            "• foo bar baz.",
            "× shipped",
            "  × nested done",
            "• ~~dropped~~",
            "• ",
            "– plain list item",
            "– starred item",
            "  – nested plus item",
            "* • priority task stays",
            "---",
            "-not a list",
            "Some prose with [ ] brackets",
        ].joined(separator: "\n"))
    },
    TestCase(name: "indent and outdent by two spaces") {
        expectEqual(LineEditing.indent("• Call"), "  • Call")
        expectEqual(LineEditing.outdent("    • Call"), "  • Call")
        expectEqual(LineEditing.outdent("\t• Call"), "• Call")
        expectEqual(LineEditing.outdent("• Call"), "• Call")
    },
    TestCase(name: "markScheduled turns a task into a scheduled pointer") {
        expectEqual(LineEditing.markScheduled("  • Renew domain", target: "2027-01-15"),
                    "  < Renew domain → 2027-01-15")
        expectEqual(LineEditing.markScheduled("– note", target: "2027-01"), "– note")
    },
]
