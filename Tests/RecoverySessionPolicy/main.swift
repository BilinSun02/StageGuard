import Foundation

let instance = UUID()
var now: TimeInterval = 100
let policy = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
    generation: 12, modes: ["preserve"], clock: { now })
func request(_ generation: UInt64, mode: String = "preserve", instance id: UUID = instance) -> RecoverySessionPolicy.Request {
    .init(instance: id, pid: 42, revision: "test", generation: generation, mode: mode, id: UUID())
}
let first = request(12)
precondition(policy.activate(first, lifetime: 10) == .refused)
precondition(policy.approve(first, lifetime: 5))
policy.pause()
precondition(policy.activate(first, lifetime: 10) == .refused)
let second = request(13)
precondition(policy.approve(second, lifetime: 5))
precondition(policy.activate(second, lifetime: 10) == .committed(14))
precondition(policy.activate(second, lifetime: 10) == .historical(14))
let token = policy.admit(generation: 14, requiresCleanup: true)!
precondition(policy.beginPress(token, generation: 14))
policy.pause()
precondition(policy.snapshot().draining)
precondition(policy.admit(generation: 14) == nil)
precondition(policy.complete(token, cleanupSubmitted: true))
precondition(!policy.snapshot().draining)
let third = request(15)
precondition(policy.approve(third, lifetime: 5))
now += 5
precondition(policy.activate(third, lifetime: 10) == .refused)
let fourth = request(15)
precondition(policy.approve(fourth, lifetime: 5))
precondition(policy.activate(fourth, lifetime: 10) == .committed(16))
now += 10
precondition(policy.admit(generation: 16) == nil)
precondition(!policy.snapshot().active)
precondition(!policy.approve(request(17, instance: UUID()), lifetime: 5))
precondition(!policy.approve(request(17, mode: "unknown"), lifetime: 5))
print("PASS: recovery session policy sequential regression")

let expiry = DispatchSemaphore(value: 0)
let concurrent = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
    generation: 20, modes: ["preserve"], onExpiry: { notice in
        precondition(notice.expiredGeneration == 21 && notice.cancelledGeneration == 22)
        expiry.signal()
    })
let candidate = request(20)
precondition(concurrent.approve(candidate, lifetime: 5))
let resultLock = NSLock()
var commits = 0
var historical = 0
DispatchQueue.concurrentPerform(iterations: 32) { _ in
    let result = concurrent.activate(candidate, lifetime: 1)
    resultLock.lock()
    if result == .committed(21) { commits += 1 }
    if result == .historical(21) { historical += 1 }
    resultLock.unlock()
}
precondition(commits == 1 && historical == 31)
let ack = concurrent.acknowledgment(for: candidate.id)!
precondition(ack.request == candidate && ack.committedGeneration == 21)
precondition(expiry.wait(timeout: .now() + 5) == .success)
precondition(!concurrent.permits(21))
precondition(concurrent.acknowledgment(for: candidate.id) == ack)
print("PASS: concurrent duplicate activation and autonomous expiry")

for _ in 0..<100 {
    let gate = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
        generation: 30, modes: ["preserve"])
    let r = request(30)
    precondition(gate.approve(r, lifetime: 5))
    precondition(gate.activate(r, lifetime: 5) == .committed(31))
    DispatchQueue.concurrentPerform(iterations: 2) { i in
        if i == 0 { gate.pause() }
        else if let t = gate.admit(generation: 31, requiresCleanup: true) {
            if gate.beginPress(t, generation: 31) {
                precondition(gate.complete(t, cleanupSubmitted: true))
            } else {
                precondition(gate.complete(t))
            }
        }
    }
    precondition(gate.admit(generation: 31) == nil)
    precondition(!gate.snapshot().active && !gate.snapshot().draining)
}
let conflict = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
    generation: 40, modes: ["preserve", "other"])
let approved = request(40)
let conflicting = RecoverySessionPolicy.Request(instance: instance, pid: 42,
    revision: "test", generation: 40, mode: "other", id: approved.id)
precondition(conflict.approve(approved, lifetime: 5))
DispatchQueue.concurrentPerform(iterations: 2) { i in
    let result = conflict.activate(i == 0 ? approved : conflicting, lifetime: 5)
    if i == 1 { precondition(result == .refused) }
}
precondition(conflict.activate(conflicting, lifetime: 5) == .refused)
print("PASS: pause/admission races and conflicting activation")

// Deterministic cancellation between admission and press.
let ordered = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
    generation: 50, modes: ["preserve"])
let orderedRequest = request(50)
precondition(ordered.approve(orderedRequest, lifetime: 5))
precondition(ordered.activate(orderedRequest, lifetime: 5) == .committed(51))
let admitted = ordered.admit(generation: 51, requiresCleanup: true)!
ordered.pause()
precondition(!ordered.beginPress(admitted, generation: 51))
precondition(ordered.complete(admitted))
precondition(!ordered.snapshot().draining)
print("PASS: deterministic pause before press")

// Query expiry with a fake clock; callback delivery may lag a new session.
let delivered = DispatchSemaphore(value: 0)
let releaseNotice = DispatchSemaphore(value: 0)
let entered = DispatchSemaphore(value: 0)
var fake: TimeInterval = 100
let query = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
    generation: 60, modes: ["preserve"], clock: { fake }, onExpiry: { notice in
        precondition(notice.expiredGeneration == 61 && notice.cancelledGeneration == 62)
        entered.signal()
        releaseNotice.wait()
        delivered.signal()
    })
let qr = request(60)
precondition(query.approve(qr, lifetime: 30))
precondition(query.activate(qr, lifetime: 300) == .committed(61))
fake = 400
precondition(!query.permits(61))
precondition(entered.wait(timeout: .now() + 5) == .success)
let newer = request(62)
precondition(query.approve(newer, lifetime: 30))
precondition(query.activate(newer, lifetime: 300) == .committed(63))
releaseNotice.signal()
precondition(delivered.wait(timeout: .now() + 5) == .success)
precondition(query.permits(63))
precondition(query.cancel() == 64)
precondition(!query.permits(63) && !query.snapshot().active)
for validFirst in [true, false] {
    let g = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
        generation: 70, modes: ["preserve", "other"])
    let good = request(70)
    let bad = RecoverySessionPolicy.Request(instance: instance, pid: 42,
        revision: "test", generation: 70, mode: "other", id: good.id)
    precondition(g.approve(good, lifetime: 5))
    if validFirst {
        precondition(g.activate(good, lifetime: 5) == .committed(71))
        precondition(g.activate(bad, lifetime: 5) == .refused)
    } else {
        precondition(g.activate(bad, lifetime: 5) == .refused)
        precondition(g.activate(good, lifetime: 5) == .refused)
    }
}
print("PASS: query expiry, delayed notice, shared cancellation and ordered conflicts")
let legacy = RecoverySessionPolicy(pid: 42, revision: "test", generation: 80, modes: [])
let ordinary = legacy.admitLegacy(generation: 80)!
precondition(legacy.admitLegacy(generation: 80) == nil)
precondition(legacy.cancel() == 81)
precondition(legacy.admitLegacy(generation: 80) == nil)
precondition(legacy.complete(ordinary))
let press = legacy.admitLegacy(generation: 81, requiresCleanup: true)!
precondition(legacy.beginPress(press, generation: 81))
precondition(legacy.permitsGestureProgress(press, generation: 81))
precondition(legacy.cancel() == 82)
precondition(!legacy.permitsGestureProgress(press, generation: 81))
precondition(legacy.admitLegacy(generation: 82) == nil)
precondition(!legacy.complete(press))
precondition(legacy.snapshot().draining)
precondition(legacy.complete(press, cleanupSubmitted: true))
precondition(!legacy.snapshot().draining)
let cleanedGeneration = legacy.snapshot().generation
precondition(!legacy.permits(cleanedGeneration))
precondition(legacy.admitLegacy(generation: cleanedGeneration) == nil)
precondition(legacy.admit(generation: cleanedGeneration) == nil)
precondition(!legacy.complete(press, cleanupSubmitted: true))
print("PASS: legacy native admission and mandatory release accounting")
let faultGeneration = legacy.cancel()
precondition(!legacy.permits(faultGeneration))
precondition(legacy.admitLegacy(generation: faultGeneration) == nil)
precondition(legacy.admit(generation: faultGeneration) == nil)
print("PASS: accounting fault survives cleanup and rearm")

 
// A valid approval request cannot rearm a faulted policy even after cleanup.
let faulted = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
    generation: 90, modes: ["preserve"])
let faultToken = faulted.admitLegacy(generation: 90, requiresCleanup: true)!
precondition(faulted.beginPress(faultToken, generation: 90))
let beforeFault = faulted.controlState()
precondition(beforeFault.generation == 90 && !beforeFault.accountingFault && beforeFault.operationInFlight)
precondition(!faulted.complete(faultToken))
let duringFault = faulted.controlState()
precondition(duringFault.generation == 91 && duringFault.accountingFault && duringFault.operationInFlight)
precondition(!faulted.permits(duringFault.generation))
precondition(faulted.complete(faultToken, cleanupSubmitted: true))
let afterCleanup = faulted.controlState()
precondition(afterCleanup.generation == 91 && afterCleanup.accountingFault && !afterCleanup.operationInFlight)
let pauseGeneration = faulted.cancel()
precondition(pauseGeneration == 92)
let afterPause = faulted.controlState()
precondition(afterPause.generation == pauseGeneration && afterPause.accountingFault && !afterPause.operationInFlight)
precondition(!faulted.permits(pauseGeneration))
precondition(faulted.admit(generation: pauseGeneration) == nil)
print("PASS: control state remains observable through fault, cleanup and pause")
let rearmRequest = request(faulted.snapshot().generation)
precondition(!faulted.approve(rearmRequest, lifetime: 5))
precondition(faulted.activate(rearmRequest, lifetime: 10) == .refused)
print("PASS: faulted policy refuses valid approval after cleanup")

// Authentication challenge lifecycle: these booleans are mock OS outcomes,
// not evidence of successful native biometric authentication.
var challengeNow: TimeInterval = 500
let challengePolicy = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
    generation: 100, modes: ["preserve"], clock: { challengeNow })
precondition(challengePolicy.beginApprovalChallenge(mode: "unknown", generation: challengePolicy.snapshot().generation) == nil)
let deniedChallenge = challengePolicy.beginApprovalChallenge(mode: "preserve", generation: challengePolicy.snapshot().generation)!
precondition(challengePolicy.beginApprovalChallenge(mode: "preserve", generation: challengePolicy.snapshot().generation) == nil)
precondition(challengePolicy.activate(deniedChallenge, lifetime: 10) == .refused)
precondition(!challengePolicy.completeApprovalChallenge(deniedChallenge, authenticated: false))
precondition(!challengePolicy.completeApprovalChallenge(deniedChallenge, authenticated: true))
let cancelledChallenge = challengePolicy.beginApprovalChallenge(mode: "preserve", generation: challengePolicy.snapshot().generation)!
precondition(challengePolicy.cancel() == 101)
precondition(challengePolicy.beginApprovalChallenge(mode: "preserve", generation: 100) == nil)
precondition(!challengePolicy.completeApprovalChallenge(cancelledChallenge, authenticated: true))
let expiredChallenge = challengePolicy.beginApprovalChallenge(mode: "preserve", generation: challengePolicy.snapshot().generation)!
challengeNow += 30
precondition(!challengePolicy.completeApprovalChallenge(expiredChallenge, authenticated: true))
let approvedChallenge = challengePolicy.beginApprovalChallenge(mode: "preserve", generation: challengePolicy.snapshot().generation)!
precondition(!challengePolicy.completeApprovalChallenge(request(101), authenticated: true))
precondition(challengePolicy.completeApprovalChallenge(approvedChallenge, authenticated: true))
precondition(!challengePolicy.completeApprovalChallenge(approvedChallenge, authenticated: true))
precondition(challengePolicy.activate(approvedChallenge, lifetime: 10) == .committed(102))
let liveChallengeSession = challengePolicy.controlState()
precondition(liveChallengeSession.activeSession?.request == approvedChallenge)
precondition(liveChallengeSession.activeSession?.committedGeneration == 102)
precondition(!liveChallengeSession.approvalPending)
precondition(challengePolicy.activate(approvedChallenge, lifetime: 10) == .historical(102))
challengePolicy.pause()
precondition(challengePolicy.controlState().activeSession == nil)
precondition(challengePolicy.acknowledgment(for: approvedChallenge.id) == liveChallengeSession.activeSession)
let nearExpiry = challengePolicy.beginApprovalChallenge(mode: "preserve", generation: challengePolicy.snapshot().generation)!
challengeNow += 29
precondition(challengePolicy.completeApprovalChallenge(nearExpiry, authenticated: true))
challengeNow += 1
precondition(challengePolicy.activate(nearExpiry, lifetime: 10) == .refused)
let pausedChallenge = challengePolicy.beginApprovalChallenge(mode: "preserve", generation: challengePolicy.snapshot().generation)!
challengePolicy.pause()
precondition(!challengePolicy.completeApprovalChallenge(pausedChallenge, authenticated: true))
print("PASS: bound authentication challenges reject cancellation, expiry, denial and replay")
