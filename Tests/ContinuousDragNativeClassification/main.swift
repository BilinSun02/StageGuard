import Foundation
import CoreGraphics

typealias B = ContinuousDragNativeIngress
typealias P = ContinuousDragObservationPolicy
typealias I = ContinuousDragIngress
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS" : "FAIL") + " 15s classification " + name)
    if !ok { failures += 1 }
}
let fixturePID = Int64(ProcessInfo.processInfo.processIdentifier)
let tag: Int64 = 42
// These CGEvent objects remain in memory. No tap, post, pointer movement,
// permission request, or real window/drag operation occurs.
func fixture(_ type: CGEventType, tag: Int64 = 42, pid: Int64 = fixturePID) -> CGEvent? {
    guard let event = CGEvent(source: nil) else { return nil }
    event.type = type
    event.setIntegerValueField(.eventSourceUserData, value: tag)
    event.setIntegerValueField(.eventSourceUnixProcessID, value: pid)
    return event
}
func classify(_ type: CGEventType, tag: Int64 = 42, pid: Int64 = fixturePID) -> P.Event? {
    guard let event = fixture(type, tag: tag, pid: pid),
          event.getIntegerValueField(.eventSourceUserData) == tag,
          event.getIntegerValueField(.eventSourceUnixProcessID) == pid else { return nil }
    return B.classify(type, event: event)
}
func receipt(_ e: P.Event?, _ kind: P.Mouse, _ tag: Int64, _ pid: Int64) -> Bool {
    guard let e, case .receipt(let k, let t, let p) = e else { return false }
    return k == kind && t == tag && p == pid
}
func unmatched(_ type: CGEventType) -> Bool {
    guard let e = classify(type), case .unmatchedInput = e else { return false }
    return true
}
func disabled(_ type: CGEventType) -> Bool {
    guard let e = classify(type), case .disabled = e else { return false }
    return true
}
check("native fixture fields round trip", fixture(.leftMouseDown).map {
    $0.getIntegerValueField(.eventSourceUserData) == tag &&
    $0.getIntegerValueField(.eventSourceUnixProcessID) == fixturePID
} ?? false)
check("down mapping", receipt(classify(.leftMouseDown), .down, tag, fixturePID))
check("drag mapping", receipt(classify(.leftMouseDragged), .drag, tag, fixturePID))
check("up mapping", receipt(classify(.leftMouseUp), .up, tag, fixturePID))
check("wrong tag preserved", receipt(classify(.leftMouseUp, tag: 43), .up, 43, fixturePID))
check("wrong PID preserved", receipt(classify(.leftMouseUp, pid: fixturePID+1), .up, tag, fixturePID+1))
check("keyboard categories veto", [.keyDown, .keyUp, .flagsChanged].allSatisfy(unmatched))
check("other pointer categories veto", [.rightMouseDown, .rightMouseUp, .rightMouseDragged,
    .otherMouseDown, .otherMouseUp, .otherMouseDragged, .mouseMoved, .tabletPointer,
    .tabletProximity].allSatisfy(unmatched))
check("scroll veto", unmatched(.scrollWheel))
check("disabled categories", disabled(.tapDisabledByTimeout) && disabled(.tapDisabledByUserInput))
let sample = I.Sample(lifetime: UUID(), observation: P.Observation(
    id: 1, generation: 1, effectiveMask: P.requiredMask, enabled: true),
    portValid: true, sourceAttached: true)
func fresh() -> I {
    I(sample: sample, tag: tag, pid: fixturePID, start: 0, deadline: 10, drainDuration: 1)
}
func send(_ event: P.Event, to i: inout I, n: inout UInt64, at time: Double) {
    i.ingest(event, ordinal: n, sample: sample, at: time)
    n += 1
}
func kindType(_ kind: P.Mouse) -> CGEventType {
    switch kind { case .down: return .leftMouseDown; case .drag: return .leftMouseDragged; case .up: return .leftMouseUp }
}
var positive = fresh()
var n: UInt64 = 1
send(.beginSubmission, to: &positive, n: &n, at: 1)
for kind in P.sequence {
    send(.post(kind), to: &positive, n: &n, at: 2)
    send(classify(kindType(kind)) ?? .gap, to: &positive, n: &n, at: 2)
}
send(.finishSubmission, to: &positive, n: &n, at: 3)
send(.closeDrain, to: &positive, n: &n, at: 4)
check("14 unposted classifications reach verifying", positive.policy.phase == .verifying &&
    positive.policy.posted == 14 && positive.policy.received == 14 && positive.policy.failure == nil)
check("no evidence complete from classifications", !positive.evidenceComplete)
func rejected(_ e: P.Event?, expected: P.Failure) -> Bool {
    guard let e else { return false }
    var i = fresh()
    var n: UInt64 = 1
    send(.beginSubmission, to: &i, n: &n, at: 1)
    send(.post(.down), to: &i, n: &n, at: 2)
    send(e, to: &i, n: &n, at: 2)
    return i.policy.failure == expected && !i.evidenceComplete
}
check("wrong tag rejected", rejected(classify(.leftMouseDown, tag: 43), expected: .input))
check("wrong PID rejected", rejected(classify(.leftMouseDown, pid: fixturePID+1), expected: .input))
check("wrong kind rejected", rejected(classify(.leftMouseUp), expected: .receipt))
check("keyboard rejected", rejected(classify(.keyDown), expected: .input))
check("disable rejected", rejected(classify(.tapDisabledByTimeout), expected: .disabled))
exit(failures == 0 ? 0 : 1)
