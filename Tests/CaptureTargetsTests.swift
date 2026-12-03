import Foundation

let captureTargetsTests: [TestCase] = [
    TestCase(name: "capture targets: open journals come first, most recently used first") {
        let targets = CaptureTargets.ordered(recent: ["/a", "/b", "/c"], open: ["/c", "/b"])
        expectEqual(targets, ["/b", "/c", "/a"])
    },
    TestCase(name: "capture targets: with no journal open, the recent list is used as is") {
        expectEqual(CaptureTargets.ordered(recent: ["/a", "/b"], open: []), ["/a", "/b"])
    },
    TestCase(name: "capture targets: an open journal missing from the recent list is still offered") {
        let targets = CaptureTargets.ordered(recent: ["/a"], open: ["/z"])
        expectEqual(targets, ["/z", "/a"])
    },
    TestCase(name: "capture targets: nothing recent and nothing open gives no targets") {
        expectEqual(CaptureTargets.ordered(recent: [], open: []), [])
    },
]
