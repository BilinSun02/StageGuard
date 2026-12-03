import Foundation

typealias I = ContinuousDragIngress
typealias P = ContinuousDragObservationPolicy
let token = UUID()
let obs = P.Observation(id: 19, generation: 20, effectiveMask: P.requiredMask, enabled: true)
let good = I.Sample(lifetime: token, observation: obs, portValid: true, sourceAttached: true)
let foreign = I.Sample(lifetime: UUID(), observation: obs, portValid: true, sourceAttached: true)
let detached = I.Sample(lifetime: token, observation: obs, portValid: true, sourceAttached: false)
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS" : "FAIL") + " 15p ingress " + name)
    if !ok { failures += 1 }
}
func fresh(_ sample: I.Sample = good) -> I {
    I(sample: sample, tag: 42, pid: 9273, start: 0, deadline: 10, drainDuration: 1)
}
func close() -> (I, UInt64) {
    var i = fresh()
    var n: UInt64 = 1
    func send(_ event: P.Event, _ time: Double) {
        i.ingest(event, ordinal: n, sample: good, at: time)
        n += 1
    }
    send(.beginSubmission, 1)
    for kind in P.sequence {
        send(.post(kind), 2)
        send(.receipt(kind, tag: 42, pid: 9273), 2)
    }
    send(.finishSubmission, 3)
    send(.closeDrain, 4)
    send(.membershipVerified(true), 5)
    send(.restorationVerified(true), 6)
    return (i, n)
}
func retire(_ i: inout I, _ n: UInt64, _ sample: I.Sample = good,
            _ invalid: Bool = true, _ removed: Bool = true, _ absent: Bool = true) {
    i.retire(ordinal: n, before: sample, at: 7, portInvalidated: invalid,
             sourceRemoved: removed, registrationAbsent: absent)
}
var (ok, n) = close()
check("closing not complete", ok.policy.phase == .closing && !ok.evidenceComplete)
retire(&ok, n)
check("ordered evidence and owner cleanup", ok.evidenceComplete && ok.policy.received == 14)
ok.ingest(.beginSubmission, ordinal: n+1, sample: good, at: 8)
check("terminal cannot rearm", ok.evidenceComplete && ok.policy.posted == 14)
var gap = fresh()
gap.ingest(.checkpoint, ordinal: 2, sample: good, at: 1)
check("missing ingress ordinal", gap.policy.failure == .gap)
retire(&gap, 3)
check("gap cleanup never rehabilitates", gap.policy.cleanupConfirmed && !gap.evidenceComplete)
var dup = fresh()
dup.ingest(.checkpoint, ordinal: 1, sample: good, at: 1)
dup.ingest(.checkpoint, ordinal: 1, sample: good, at: 2)
check("duplicate ingress ordinal", dup.policy.failure == .gap)
var changed = fresh()
changed.ingest(.checkpoint, ordinal: 1, sample: foreign, at: 1)
check("same registration different local lifetime", changed.policy.failure == .gap)
var lost = fresh()
lost.ingest(.checkpoint, ordinal: 1, sample: detached, at: 1)
check("detached source", lost.policy.failure == .gap)
check("initial detached source", fresh(detached).policy.failure == .gap)
var forged = fresh()
forged.ingest(.cleanup(retired: true), ordinal: 1, sample: good, at: 1)
check("queued cleanup refused", forged.policy.failure == .gap && !forged.policy.cleanupConfirmed)
var (wrong, w) = close()
retire(&wrong, w, foreign)
check("foreign lifetime cannot confirm cleanup", !wrong.policy.cleanupConfirmed && !wrong.evidenceComplete)
retire(&wrong, w+1)
check("owner cleanup after foreign attempt stays rejected", wrong.policy.cleanupConfirmed && !wrong.evidenceComplete)
var (partial, p) = close()
retire(&partial, p, good, true, true, false)
check("registration absence required", partial.policy.failure == .cleanup && !partial.policy.cleanupConfirmed)
retire(&partial, p+1)
check("late complete cleanup stays rejected", partial.policy.cleanupConfirmed && !partial.evidenceComplete)
var (miss, m) = close()
retire(&miss, m+1)
check("gap at closing rejects but retires", miss.policy.failure == .gap && miss.policy.cleanupConfirmed && !miss.evidenceComplete)
var external = fresh()
external.ingest(.unmatchedInput, ordinal: 1, sample: good, at: 1)
check("unmatched input veto", external.policy.failure == .input)
exit(failures == 0 ? 0 : 1)
