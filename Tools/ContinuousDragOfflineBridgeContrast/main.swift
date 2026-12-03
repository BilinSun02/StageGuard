import AppKit
import CoreGraphics
import Darwin

// Offline API conversion contrast. No NSApplication, event tap, window,
// dispatch, post, cursor movement or permission request. All inputs here are
// constructed synthetic objects, never delivered input.
struct Fields: Equatable {
    let tag: Int64
    let source: Int64
    let target: Int64
    init(_ event: CGEvent) {
        tag = event.getIntegerValueField(.eventSourceUserData)
        source = event.getIntegerValueField(.eventSourceUnixProcessID)
        target = event.getIntegerValueField(.eventTargetUnixProcessID)
    }
}
let selfPID = Int64(getpid())
let types: [(String, CGEventType, NSEvent.EventType)] = [
    ("down", .leftMouseDown, .leftMouseDown),
    ("drag", .leftMouseDragged, .leftMouseDragged),
    ("up", .leftMouseUp, .leftMouseUp)
]
let tags: [(String, Int64)] = [
    ("small", 0x12345678),
    ("wide", 0x1234567812345678)
]
var cases = 0
var converted = 0
var snapshots = 0
var unavailable = 0
var tagDifferences = 0
var sourceDifferences = 0
var targetDifferences = 0
var originalDifferences = 0
func compare(_ current: Fields?, baseline: Fields, label: String, stage: String) {
    guard let current else {
        unavailable += 1
        print("15AZ SAMPLE case=\(label) stage=\(stage) cgAvailable=false")
        return
    }
    snapshots += 1
    if current.tag != baseline.tag { tagDifferences += 1 }
    if current.source != baseline.source { sourceDifferences += 1 }
    if current.target != baseline.target { targetDifferences += 1 }
    print("15AZ SAMPLE case=\(label) stage=\(stage) cgAvailable=true tagSame=\(current.tag == baseline.tag) tagZero=\(current.tag == 0) sourceSame=\(current.source == baseline.source) sourceSelf=\(current.source == selfPID) sourceZero=\(current.source == 0) targetSame=\(current.target == baseline.target)")
}
guard let eventSource = CGEventSource(stateID: .privateState) else {
    print("15AZ BLOCKED private event source unavailable")
    exit(2)
}
for (name, type, nsType) in types {
    for (tagName, tag) in tags {
        autoreleasepool {
            cases += 1
            let label = "\(name)-\(tagName)"
            guard let cg = CGEvent(mouseEventSource: eventSource, mouseType: type,
                mouseCursorPosition: CGPoint(x: 100, y: 100), mouseButton: .left) else {
                print("15AZ CONSTRUCTION case=\(label) available=false")
                return
            }
            cg.flags = []
            cg.setIntegerValueField(.eventSourceUserData, value: tag)
            cg.setIntegerValueField(.mouseEventClickState, value: 1)
            let baseline = Fields(cg)
            print("15AZ ORIGINAL case=\(label) tagExact=\(baseline.tag == tag) sourceSelf=\(baseline.source == selfPID) sourceZero=\(baseline.source == 0) targetZero=\(baseline.target == 0)")
            guard baseline.tag == tag else {
                originalDifferences += 1
                return
            }
            guard let ns = NSEvent(cgEvent: cg) else {
                print("15AZ CONVERSION case=\(label) available=false")
                return
            }
            converted += 1
            print("15AZ CONVERSION case=\(label) available=true typeExact=\(ns.type == nsType)")
            // Separate accessor results, a retained first result, and a second
            // bridge from the original CGEvent. No calls into NSWindow/NSView.
            let first = ns.cgEvent
            compare(first.map(Fields.init), baseline: baseline, label: label, stage: "first")
            let second = ns.cgEvent
            compare(second.map(Fields.init), baseline: baseline, label: label, stage: "second")
            compare(first.map(Fields.init), baseline: baseline, label: label, stage: "retainedFirst")
            let another = NSEvent(cgEvent: cg)
            compare(another?.cgEvent.map(Fields.init), baseline: baseline, label: label, stage: "freshBridge")
            if Fields(cg) != baseline { originalDifferences += 1 }
        }
    }
}
print("15AZ COMPLETE cases=\(cases) converted=\(converted) snapshots=\(snapshots) unavailable=\(unavailable) tagDifferences=\(tagDifferences) sourceDifferences=\(sourceDifferences) targetDifferences=\(targetDifferences) originalDifferences=\(originalDifferences) noPosting=true noDispatch=true")
exit(cases == 6 && converted == 6 && snapshots + unavailable == 24 && originalDifferences == 0 ? 0 : 2)
