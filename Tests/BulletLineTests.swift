import Foundation

let bulletLineTests: [TestCase] = [
    TestCase(name: "parses each BuJo bullet symbol") {
        expectEqual(BulletLine.parse("• Call accountant")?.bullet, .task)
        expectEqual(BulletLine.parse("× Ship fix")?.bullet, .done)
        expectEqual(BulletLine.parse("> Write post")?.bullet, .migrated)
        expectEqual(BulletLine.parse("< Renew domain")?.bullet, .scheduled)
        expectEqual(BulletLine.parse("○ 14:00 Dentist")?.bullet, .event)
        expectEqual(BulletLine.parse("– Meeting moved")?.bullet, .note)
        expectEqual(BulletLine.parse("• Call accountant")?.text, "Call accountant")
    },
    TestCase(name: "accepts a plain hyphen as a note") {
        expectEqual(BulletLine.parse("- just a note")?.bullet, .note)
        expectEqual(BulletLine.parse("- just a note")?.text, "just a note")
    },
    TestCase(name: "parses signifiers before the bullet") {
        let priority = BulletLine.parse("* • Important")
        expectEqual(priority?.signifier, .priority)
        expectEqual(priority?.bullet, .task)
        expectEqual(priority?.text, "Important")
        expectEqual(BulletLine.parse("! – Big idea")?.signifier, .inspiration)
    },
    TestCase(name: "parses indentation") {
        let line = BulletLine.parse("    • nested")
        expectEqual(line?.indent, "    ")
        expectEqual(line?.level, 2)
        expectEqual(BulletLine.parse("\t• tabbed")?.level, 1)
    },
    TestCase(name: "accepts a bullet with no text yet") {
        expectEqual(BulletLine.parse("• ")?.text, "")
        expectEqual(BulletLine.parse("•")?.bullet, .task)
    },
    TestCase(name: "does not treat headings and prose as bullets") {
        expect(BulletLine.parse("# Wednesday") == nil)
        expect(BulletLine.parse("Some prose") == nil)
        expect(BulletLine.parse("") == nil)
        expect(BulletLine.parse("•no space") == nil)
        expect(BulletLine.parse("<tag>") == nil)
    },
    TestCase(name: "detects cancelled tasks written with strikethrough") {
        expect(BulletLine.parse("• ~~Old idea~~")!.isCancelled)
        expect(!BulletLine.parse("• Old ~~idea~~ here")!.isCancelled)
        expect(!BulletLine.parse("× ~~done~~")!.isCancelled)
    },
    TestCase(name: "renders back to the same text") {
        for source in ["• Call", "  * • Important", "× Done", "○ Event", "– Note", "• "] {
            expectEqual(BulletLine.parse(source)!.rendered, source)
        }
        expectEqual(BulletLine.parse("- hyphen note")!.rendered, "– hyphen note")
    },
]
