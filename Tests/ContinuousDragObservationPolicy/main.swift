import Foundation

typealias P = ContinuousDragObservationPolicy
let good = P.Observation(id: 1, generation: 20, effectiveMask: P.requiredMask, enabled: true)
let replacement = P.Observation(id: 2, generation: 20, effectiveMask: P.requiredMask, enabled: true)
let generation = P.Observation(id: 1, generation: 21, effectiveMask: P.requiredMask, enabled: true)
let masked = P.Observation(id: 1, generation: 20, effectiveMask: P.requiredMask & ~(UInt64(1) << 10), enabled: true)
let disabled = P.Observation(id: 1, generation: 20, effectiveMask: P.requiredMask, enabled: false)
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS" : "FAIL") + " 15l continuous drag " + name)
    if !ok { failures += 1 }
}
func fresh(_ observation: P.Observation = good, deadline: Double = 10) -> P {
    P(observation: observation, tag: 42, pid: 9273, start: 0, deadline: deadline, drainDuration: 1)
}
func step(_ p: inout P, _ event: P.Event, _ time: Double, _ observation: P.Observation = good) {
    p.step(event, at: time, observation: observation)
}
func submitted(delayed: Bool = false) -> P {
    var p = fresh()
    step(&p, .beginSubmission, 1)
    for kind in P.sequence {
        step(&p, .post(kind), 2)
        if !delayed { step(&p, .receipt(kind, tag: 42, pid: 9273), 2) }
    }
    step(&p, .finishSubmission, 3)
    return p
}
func verifying() -> P {
    var p = submitted()
    step(&p, .closeDrain, 4)
    return p
}
func restoring() -> P {
    var p = verifying()
    step(&p, .membershipVerified(true), 5)
    return p
}
func closing() -> P {
    var p = restoring()
    step(&p, .restorationVerified(true), 6)
    return p
}
func negative(_ name: String, _ start: P, _ event: P.Event, _ time: Double,
              _ failure: P.Failure, _ observation: P.Observation = good) {
    var p = start
    step(&p, event, time, observation)
    let refused = p.failure == failure && p.phase == .closing && !p.evidenceComplete
    step(&p, .checkpoint, 8)
    step(&p, .cleanup(retired: true), 11, disabled)
    check(name, refused && p.failure == failure && p.phase == .terminal && p.cleanupConfirmed && !p.evidenceComplete)
}
var success = closing()
check("not complete before cleanup", !success.evidenceComplete && success.phase == .closing)
step(&success, .cleanup(retired: true), 7)
check("exact synchronous receipt lifecycle", success.evidenceComplete && success.posted == 14 && success.received == 14)
step(&success, .beginSubmission, 8)
check("terminal cannot rearm", success.phase == .terminal && success.posted == 14)
var delayed = submitted(delayed: true)
for kind in P.sequence { step(&delayed, .receipt(kind, tag: 42, pid: 9273), 3.5) }
step(&delayed, .closeDrain, 4)
step(&delayed, .membershipVerified(true), 5)
step(&delayed, .restorationVerified(true), 6)
step(&delayed, .cleanup(retired: true), 7)
check("delayed receipts within drain", delayed.evidenceComplete)
check("initial mask incomplete", fresh(masked).failure == .maskIncomplete)
check("initial disabled", fresh(disabled).failure == .disabled)
check("invalid configuration", fresh(deadline: 0).failure == .configuration)
negative("observer replacement", submitted(), .checkpoint, 3.5, .observerChanged, replacement)
negative("generation change", restoring(), .checkpoint, 5.5, .generationChanged, generation)
negative("mask loses keyboard", restoring(), .checkpoint, 5.5, .maskIncomplete, masked)
negative("disabled sample", submitted(), .checkpoint, 3.5, .disabled, disabled)
negative("tap disabled notification", submitted(), .disabled, 3.5, .disabled)
negative("pending observation gap", fresh(), .gap, 0.5, .gap)
negative("drain observation gap", submitted(), .gap, 3.5, .gap)
negative("restoration observation gap", restoring(), .gap, 5.5, .gap)
negative("unmatched input during restoration", restoring(), .unmatchedInput, 5.5, .input)
negative("unmatched input before retirement", closing(), .unmatchedInput, 6.5, .input)
negative("cancel pending", fresh(), .cancel, 0.5, .cancelled)
negative("cancel during drain", submitted(), .cancel, 3.5, .cancelled)
negative("cancel before retirement", closing(), .cancel, 6.5, .cancelled)
negative("overflow", submitted(), .overflow, 3.5, .overflow)
negative("duplicate mouse up", submitted(), .receipt(.up, tag: 42, pid: 9273), 3.5, .receipt)
negative("missing receipt", submitted(delayed: true), .closeDrain, 4, .drain)
negative("receipt at cutoff", submitted(delayed: true), .receipt(.down, tag: 42, pid: 9273), 4, .drain)
negative("late receipt after drain", verifying(), .receipt(.up, tag: 42, pid: 9273), 4.5, .receipt)
negative("wrong receipt tag", submitted(delayed: true), .receipt(.down, tag: 43, pid: 9273), 3.5, .input)
negative("wrong receipt pid", submitted(delayed: true), .receipt(.down, tag: 42, pid: 100), 3.5, .input)
negative("wrong receipt order", submitted(delayed: true), .receipt(.up, tag: 42, pid: 9273), 3.5, .receipt)
negative("early drain closure", submitted(), .closeDrain, 3.5, .drain)
var scheduled = submitted()
step(&scheduled, .closeDrain, 4.5)
check("scheduled closure after drain cutoff", scheduled.phase == .verifying && scheduled.failure == nil)
negative("late receipt before scheduled closure", submitted(delayed: true), .receipt(.down, tag: 42, pid: 9273), 4.5, .drain)
negative("deadline exclusive", restoring(), .checkpoint, 10, .deadline)
negative("backward clock", restoring(), .checkpoint, 4.5, .clock)
negative("nonfinite clock", restoring(), .checkpoint, .nan, .clock)
negative("membership refused", verifying(), .membershipVerified(false), 5, .verification)
negative("restoration refused", restoring(), .restorationVerified(false), 6, .verification)
negative("second submission forbidden", verifying(), .beginSubmission, 4.5, .order)
var posting = fresh()
step(&posting, .beginSubmission, 1)
negative("receipt before post", posting, .receipt(.down, tag: 42, pid: 9273), 1.5, .receipt)
negative("wrong post order", posting, .post(.up), 1.5, .order)
negative("incomplete submission", posting, .finishSubmission, 1.5, .order)
negative("cancel while submitting", posting, .cancel, 1.5, .cancelled)
var cleanup = closing()
step(&cleanup, .cleanup(retired: false), 7)
check("cleanup failure is sticky", cleanup.failure == .cleanup && cleanup.phase == .closing && !cleanup.cleanupConfirmed)
step(&cleanup, .cleanup(retired: true), 11, disabled)
check("cleanup retry does not rehabilitate evidence", cleanup.phase == .terminal && cleanup.cleanupConfirmed && !cleanup.evidenceComplete && cleanup.failure == .cleanup)
var premature = fresh()
step(&premature, .cleanup(retired: true), 1)
check("premature cleanup fails", premature.phase == .terminal && premature.failure == .order && !premature.evidenceComplete)
var expired = closing()
step(&expired, .cleanup(retired: true), 10)
check("deadline during cleanup", expired.phase == .terminal && expired.failure == .deadline && !expired.evidenceComplete)
var lost = closing()
step(&lost, .cleanup(retired: true), 7, replacement)
check("replacement at cleanup", lost.phase == .terminal && lost.failure == .observerChanged && !lost.evidenceComplete)
exit(failures == 0 ? 0 : 1)
