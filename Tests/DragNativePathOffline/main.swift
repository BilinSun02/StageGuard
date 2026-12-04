import Foundation
import CoreGraphics

// Offline native object contrast only. No event posting, event taps,
// application activation, AX calls, permission requests or window changes.
// Callback/source identity and clock values below are synthetic test inputs.
func require(_ condition: @autoclosure () -> Bool, _ label: String) {
    guard condition() else { fatalError("RG05 FAIL: \(label)") }
    print("RG05 PASS: \(label)")
}
guard let source = CGEventSource(stateID: .privateState) else {
    fatalError("RG05 BLOCKED: private event source unavailable")
}
let types: [CGEventType] = [.leftMouseDown] + Array(repeating: .leftMouseDragged, count: 12) + [.leftMouseUp]
let start = CGPoint(x: 100.25, y: 120.75)
let end = CGPoint(x: 180.25, y: 146.75)
let points = (0...12).map { index -> CGPoint in
    let f = CGFloat(index) / 12
    return CGPoint(x: start.x + (end.x - start.x) * f, y: start.y + (end.y - start.y) * f)
} + [end]
let tag: Int64 = 123456789
let pid = Int64(ProcessInfo.processInfo.processIdentifier)
let events: [CGEvent] = zip(types, points).map { kind, point in
    guard let event = CGEvent(mouseEventSource: source, mouseType: kind,
                              mouseCursorPosition: point, mouseButton: .left) else {
        fatalError("RG05 BLOCKED: native event construction")
    }
    event.flags = []
    event.setIntegerValueField(.mouseEventClickState, value: 1)
    event.setIntegerValueField(.eventSourceUserData, value: tag)
    return event
}
require(events.count == 14, "14 native events allocated")
var allocator = DragEventNumberAllocator(startingAt: 42)
guard let assignment = allocator.assign(to: events,
    read: { $0.getIntegerValueField(.mouseEventNumber) },
    write: { $0.setIntegerValueField(.mouseEventNumber, value: $1) }) else {
    fatalError("RG05 BLOCKED: native number assignment")
}
require(assignment.isConsistent, "event number readback")
require(events.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == tag }, "tag readback")
for i in events.indices {
    let e = events[i]
    let p = e.location
    print("RG05 LOCAL index=\(i) type=\(e.type.rawValue) intended=(\(points[i].x),\(points[i].y)) actual=(\(p.x),\(p.y))")
    require(e.type == types[i] && abs(p.x - points[i].x) <= 2 && abs(p.y - points[i].y) <= 2,
            "native type and location index \(i)")
}
// Mirror the production pre-post payload field reads on real objects.
// No actual post call; explicitly synthetic monotonically increasing clock.
let payload: (CGEvent) -> DragSubmissionTrace.Payload = { event in
    let point = event.location
    return .init(type: event.type.rawValue, x: Double(point.x), y: Double(point.y))
}
let planned = zip(types, points).map { kind, point in
    DragSubmissionTrace.Payload(type: kind.rawValue, x: Double(point.x), y: Double(point.y))
}
require(PreparedDragPathPolicy.admits(planned: planned, actual: events.map(payload)),
        "RG06 native prepared path admissible")
require(events.allSatisfy { $0.flags.isEmpty && $0.getIntegerValueField(.mouseEventClickState) == 1 },
        "RG06 native prepared flags and click state")
var submission = DragSubmissionTrace()
var simulatedCalls = 0
for (i, event) in events.enumerated() {
    submission.submit(event, now: { 10 + Double(i) * 0.012 },
                      timestamp: { $0.timestamp }, payload: payload,
                      post: { _ in simulatedCalls += 1 })
}
require(simulatedCalls == 14 && submission.samples.count == 14, "14 simulated submission calls")
func receipt(indices: [Int]) -> DragReceiptTrace {
    var result = DragReceiptTrace(tag: tag, ownPID: pid)
    for (ordinal, index) in indices.enumerated() {
        let e = events[index]
        let p = e.location
        // Deliberately synthetic source PID and receipt time, not OS callback evidence.
        result.observe(tag: e.getIntegerValueField(.eventSourceUserData), sourcePID: pid) {
            .init(type: e.type.rawValue, timestamp: e.timestamp,
                  receivedAt: 10 + Double(ordinal) * 0.012,
                  number: e.getIntegerValueField(.mouseEventNumber),
                  x: Double(p.x), y: Double(p.y), flags: e.flags.rawValue,
                  clickState: e.getIntegerValueField(.mouseEventClickState),
                  sourcePID: pid, targetPID: 0)
        }
    }
    return result
}
let exact = receipt(indices: Array(events.indices))
let drainEnd = submission.samples.last!.afterUptime + 0.25
require(exact.authenticatedCompleteSequence, "synthetic exact sequence")
require(exact.temporallyConsistent(with: submission, drainDuration: 0.25, closedAt: drainEnd),
        "synthetic exact timing")
require(exact.spatiallyConsistent(with: submission, tolerance: 2), "native-object exact path")
var duplicate = Array(events.indices)
duplicate[6] = duplicate[5]
let repeated = receipt(indices: duplicate)
require(repeated.authenticatedCompleteSequence &&
        repeated.temporallyConsistent(with: submission, drainDuration: 0.25, closedAt: drainEnd) &&
        !repeated.spatiallyConsistent(with: submission, tolerance: 2),
        "native-object duplicate replacing a point rejected")
var swapped = Array(events.indices)
swapped.swapAt(5, 6)
require(!receipt(indices: swapped).spatiallyConsistent(with: submission, tolerance: 2),
        "native-object swapped points rejected")
print("RG05 OFFLINE COMPLETE: native objects, simulated receipts, no event posting")
