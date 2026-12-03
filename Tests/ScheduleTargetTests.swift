import Foundation

let scheduleTargetTests: [TestCase] = [
    TestCase(name: "a target is read back from its label") {
        expectEqual(ScheduleTarget(label: "2027-01-15"), .day(Day(year: 2027, month: 1, day: 15)))
        expectEqual(ScheduleTarget(label: "January 2027"), .month(YearMonth(year: 2027, month: 1)))
        expectEqual(ScheduleTarget(label: "2027-02-30"), nil)
        expectEqual(ScheduleTarget(label: "someday"), nil)
    },
    TestCase(name: "finds where a scheduled line points, and where the label sits") {
        let line = "< Renew the acme.dev domain → 2027-01-15"
        let found = ScheduleTarget.pointed(in: line)
        expectEqual(found?.target, .day(Day(year: 2027, month: 1, day: 15)))
        expectEqual(found.map { (line as NSString).substring(with: $0.range) }, "2027-01-15")
    },
    TestCase(name: "finds a month target, even indented and with a signifier") {
        let line = "  * < File taxes → February 2027"
        let found = ScheduleTarget.pointed(in: line)
        expectEqual(found?.target, .month(YearMonth(year: 2027, month: 2)))
        expectEqual(found.map { (line as NSString).substring(with: $0.range) }, "February 2027")
    },
    TestCase(name: "a line without a readable target points nowhere") {
        expect(ScheduleTarget.pointed(in: "< Renew → someday") == nil)
        expect(ScheduleTarget.pointed(in: "• Renew the domain") == nil)
        expect(ScheduleTarget.pointed(in: "plain text → 2027-01-15") == nil)
    },
]
