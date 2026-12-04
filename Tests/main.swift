import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

func s(_ visible: Set<WindowID>, _ groups: Set<Set<WindowID>> = [], space: UInt64 = 1) -> Snapshot {
    Snapshot(space: space, visible: visible, groups: groups)
}
func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    guard condition() else { fatalError("FAIL: \(name)") }
    print("PASS: \(name)")
}
check(RecoveryStrategy.accessibilityFirst.usesAXAddToStage &&
      RecoveryStrategy.accessibilityFirst.allowsStripRevealRetry &&
      !RecoveryStrategy.accessibilityFirst.isOneShot,
      "ordinary recovery remains AX-first with its bounded reveal retry")
check(!RecoveryStrategy.dragDiagnostic.usesAXAddToStage &&
      !RecoveryStrategy.dragDiagnostic.allowsStripRevealRetry &&
      RecoveryStrategy.dragDiagnostic.isOneShot,
      "drag diagnostic bypasses AXAddToStage and permits exactly one gesture without reveal retry")
var diagnosticAttempt = ShiftFallback(now: 20)
check(diagnosticAttempt.take(now: 22, deadline: 28) == .initial,
      "drag diagnostic becomes eligible after its bounded settle delay")
check(!diagnosticAttempt.isPending &&
      diagnosticAttempt.take(now: 23, deadline: 28) == nil,
      "drag diagnostic cannot retry unless a reveal retry is explicitly scheduled")


// Session authorization is separate from the existing per-gesture retry gate.
var session = DragDiagnosticSession()
check(!session.isActive && !session.consume(generation: 1),
      "inactive session never authorizes a drag")
session.select(generation: 10)
check(session.phase == .awaitingBaseline && !session.consume(generation: 10) &&
      !session.establishBaseline(generation: 9),
      "explicit selection requires a baseline from the selected generation")
check(session.establishBaseline(generation: 10) && session.phase == .armed &&
      !session.establishBaseline(generation: 10),
      "a session establishes its baseline only once")
check(!session.consume(generation: 9) && session.consume(generation: 10) &&
      !session.consume(generation: 10) && session.phase == .consumed,
      "ordinary and empty-strip handoffs share one consumed allowance")
check(session.terminate() && session.phase == .terminal &&
      !session.isActive && !session.terminate() &&
      !session.establishBaseline(generation: 10) && !session.consume(generation: 10),
      "terminal completion or refusal cannot rearm on later ticks or resets")
session.select(generation: 11)
check(session.establishBaseline(generation: 11) && !session.consume(generation: 10) &&
      session.consume(generation: 11),
      "only explicit reselection grants a new generation-scoped attempt")
session.select(generation: 12)
check(session.terminate() && !session.establishBaseline(generation: 12) &&
      !session.consume(generation: 12),
      "invalidation before baseline is terminal")
session.select(generation: 13)
check(session.establishBaseline(generation: 13) && session.terminate() &&
      !session.consume(generation: 13),
      "invalidation after baseline but before request is terminal")
session.select(generation: nil)
check(session.phase == .inactive && session.generation == nil &&
      !session.isActive && !session.consume(generation: 13),
      "Pause or another mode removes the diagnostic session")

// The testbench transport cannot name a mutating recovery mode.
check(TestControlInvocation.parse([]) == .normalLaunch &&
      TestControlInvocation.parse(["-psn_0_123"]) == .normalLaunch,
      "ordinary launch and legacy process serial argument remain normal")
check(TestControlInvocation.parse(["--test-controls"]) == .testLaunch,
      "test control receiver requires explicit launch opt-in")
check(TestControlInvocation.parse(["--control", "status"]) == .command(.status) &&
      TestControlInvocation.parse(["--control", "observe"]) == .command(.observe) &&
      TestControlInvocation.parse(["--control", "pause"]) == .command(.pause),
      "only status, observe and pause are exposed")
check(["preserve", "dragDiagnostic", "stageEvidenceDiagnostic", "quit", "paused", ""].allSatisfy {
          TestControlInvocation.parse(["--control", $0]) == .invalid
      }, "unknown and recovery-mode commands cannot launch or arm a recovery")
check(TestControlInvocation.parse(["--control"]) == .invalid &&
      TestControlInvocation.parse(["--test-controls", "--control", "observe"]) == .invalid &&
      TestControlInvocation.parse(["--control", "pause", "extra"]) == .invalid,
      "malformed invocations fail rather than launch another application")
let controlID = UUID()
check(TestControlRequest.parse(id: controlID.uuidString, command: "observe",
                               deadline: 104, now: 100)?.id == controlID,
      "fresh bounded request carries its exact identifier")
check(TestControlRequest.parse(id: controlID.uuidString, command: "preserve",
                               deadline: 104, now: 100) == nil &&
      TestControlRequest.parse(id: "not-a-uuid", command: "pause",
                               deadline: 104, now: 100) == nil,
      "receiver independently rejects invalid commands and identifiers")
check([99.0, 100.0, 105.1, .infinity, .nan].allSatisfy {
          TestControlRequest.parse(id: controlID.uuidString, command: "pause",
                                   deadline: $0, now: 100) == nil
      }, "expired, unbounded and nonfinite requests fail closed")

// Use actual filesystem identities, not a lowercased path comparison that
// might accidentally conflate distinct bundles on a case-sensitive volume.
do {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let bundle = root.appendingPathComponent("StageGuard.app")
    let contents = bundle.appendingPathComponent("Contents")
    let macOS = contents.appendingPathComponent("MacOS")
    let exe = macOS.appendingPathComponent("StageGuard")
    let plistURL = contents.appendingPathComponent("Info.plist")
    try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
    try Data([1, 2, 3]).write(to: exe)
    func writeMetadata(_ id: String, executable: String = "StageGuard") throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": id, "CFBundleExecutable": executable,
            "CFBundlePackageType": "APPL"
        ], format: .xml, options: 0)
        try data.write(to: plistURL)
    }
    try writeMetadata("local.stageguard")
    let identity = TestControlBundleIdentity.resolve(executableURL: exe)
    check(identity?.matches(bundle: bundle, executable: exe) == true,
          "explicit enclosing bundle metadata and executable identity resolve")
    let alias = root.appendingPathComponent("alias")
    try fm.createSymbolicLink(at: alias, withDestinationURL: bundle)
    let aliasExe = alias.appendingPathComponent("Contents/MacOS/StageGuard")
    check(TestControlBundleIdentity.resolve(executableURL: aliasExe)?.matches(bundle: bundle, executable: exe) == true,
          "symlinked paths resolve to the same actual bundle and executable")
    let copy = root.appendingPathComponent("Copy.app")
    try fm.copyItem(at: bundle, to: copy)
    let copyExe = copy.appendingPathComponent("Contents/MacOS/StageGuard")
    check(identity?.matches(bundle: copy, executable: copyExe) == false &&
          identity?.matches(bundle: bundle, executable: copyExe) == false &&
          identity?.matches(bundle: nil, executable: exe) == false,
          "identical copied bytes and missing target metadata do not establish file identity")
    let loose = root.appendingPathComponent("StageGuard")
    try Data([1, 2, 3]).write(to: loose)
    check(TestControlBundleIdentity.resolve(executableURL: loose) == nil,
          "unbundled executable is rejected")
    try writeMetadata("other.application")
    check(TestControlBundleIdentity.resolve(executableURL: exe) == nil,
          "wrong bundle identifier is rejected")
    try writeMetadata("local.stageguard", executable: "OtherExecutable")
    check(TestControlBundleIdentity.resolve(executableURL: exe) == nil,
          "wrong declared executable is rejected")
    try Data("not a plist".utf8).write(to: plistURL)
    check(TestControlBundleIdentity.resolve(executableURL: exe) == nil,
          "malformed metadata is rejected")
} catch {
    fatalError("FAIL: test-control bundle fixture: \(error)")
}

let cancellationTest = CancellationGeneration()
check(cancellationTest.permits(0), "initial generation is permitted")
let cancelledGeneration = cancellationTest.cancel()
check(!cancellationTest.permits(0) && cancellationTest.permits(cancelledGeneration),
      "cancellation immediately invalidates old work")
let newerGeneration = cancellationTest.cancel()
check(!cancellationTest.permits(cancelledGeneration) && cancellationTest.permits(newerGeneration),
      "later invalidation cannot rearm a stale operation")
let inputVetoTest = InputActivityVeto()
check(inputVetoTest.isClean, "new input observer begins clean")
inputVetoTest.interrupt()
check(!inputVetoTest.isClean, "input veto is sticky")
inputVetoTest.interrupt()
check(!inputVetoTest.isClean, "additional input cannot clear veto")


// Hold an engine-like queue busy while another thread cancels its generation.
// The cancelled work must see the veto before the queue can apply a new mode.
let independentCancel = CancellationGeneration()
let busyQueue = DispatchQueue(label: "test.cancel.busy")
let entered = DispatchSemaphore(value: 0)
let resume = DispatchSemaphore(value: 0)
let finished = DispatchSemaphore(value: 0)
let observedCancellation = InputActivityVeto()
busyQueue.async {
    entered.signal()
    resume.wait()
    if !independentCancel.permits(0) { observedCancellation.interrupt() }
    finished.signal()
}
check(entered.wait(timeout: .now() + 2) == .success, "engine-like queue is occupied")
_ = independentCancel.cancel()
resume.signal()
check(finished.wait(timeout: .now() + 2) == .success && !observedCancellation.isClean,
      "independent cancellation reaches occupied engine before its queued mode change")


let identityFrame = WindowFrame(CGRect(x: 137, y: 105, width: 664, height: 379))
let wrongNumber = AXWindowIdentityEvidence(number: 999, frame: identityFrame, validOwnerAndRole: true)
let unnamed = AXWindowIdentityEvidence(number: nil, frame: identityFrame, validOwnerAndRole: true)
let exact = AXWindowIdentityEvidence(number: 161, frame: identityFrame, validOwnerAndRole: true)
let wrongOwner = AXWindowIdentityEvidence(number: 161, frame: identityFrame, validOwnerAndRole: false)
let wrongFrame = AXWindowIdentityEvidence(number: 161,
    frame: WindowFrame(CGRect(x: 412, y: 288, width: 664, height: 379)), validOwnerAndRole: true)
check(AXWindowIdentityPolicy.uniqueIndex(id: 161, frame: identityFrame, candidates: [wrongNumber]) == nil,
      "contradictory window number never falls back to geometry")
check(AXWindowIdentityPolicy.uniqueIndex(id: 161, frame: identityFrame, candidates: [wrongNumber, unnamed]) == 1,
      "unique unnumbered window can match geometry")
check(AXWindowIdentityPolicy.uniqueIndex(id: 161, frame: identityFrame, candidates: [unnamed, unnamed]) == nil,
      "ambiguous geometry refuses window identity")
check(AXWindowIdentityPolicy.uniqueIndex(id: 161, frame: identityFrame, candidates: [unnamed, exact]) == 1,
      "exact number takes precedence over geometry")
check(AXWindowIdentityPolicy.uniqueIndex(id: 161, frame: identityFrame, candidates: [exact, exact]) == nil,
      "duplicate exact numbers refuse window identity")
check(AXWindowIdentityPolicy.uniqueIndex(id: 161, frame: identityFrame, candidates: [wrongOwner, unnamed]) == nil,
      "wrong owner or role on numbered window cannot fall back")
check(AXWindowIdentityPolicy.uniqueIndex(id: 161, frame: identityFrame, candidates: [wrongFrame, unnamed]) == nil,
      "numbered window with contradictory frame cannot fall back")


let r2Terminal = WindowGeometry(id: 161, pid: 1505, frame: WindowFrame(CGRect(x: 137, y: 105, width: 664, height: 379)))
let r2TextEdit = WindowGeometry(id: 452, pid: 4243, frame: WindowFrame(CGRect(x: 161, y: 56, width: 586, height: 488)))
let r2Finder = WindowGeometry(id: 494, pid: 1392, frame: WindowFrame(CGRect(x: 161, y: 94, width: 863, height: 436)))
let r2Plan = DragRestorationPlan(space: 1, group: [161, 452], expectedVisible: [161, 452, 494],
    originalWindows: [161: r2Terminal, 452: r2TextEdit], destination: r2Finder)
let r2Started = s([494], [[161, 452], [139]])
let r2Partial = s([161, 494], [[452], [139]])
func r2Scope(_ snapshot: Snapshot) -> RecoveryRestorationScope? {
    RecoveryRestorationScope.select(original: r2Plan, started: r2Started, current: snapshot)
}
let r2Selected = r2Scope(r2Partial)
check(r2Selected?.plan.group == [161] && r2Selected?.missing == [452] && r2Selected?.isPartial == true,
      "R2 split thumbnail scopes repair to returned Terminal only")
check(r2Selected?.plan.expectedVisible == [161, 494] && r2Selected?.plan.originalWindows == [161: r2Terminal] &&
      r2Selected?.plan.destination == r2Finder, "scoped repair retains exact captured target and anchor")
check(r2Plan.expectedVisible == [161, 452, 494] &&
      MergeOutcome(expected: r2Plan.expectedVisible, current: r2Partial).missing == [452] &&
      !MergeOutcome(expected: r2Plan.expectedVisible, current: r2Partial).verified,
      "original membership expectation cannot be masked by a narrower repair scope")
check(r2Scope(s([161, 452, 494], [[139]]))?.isPartial == false, "full recovery retains full scope")
check(r2Scope(r2Started) == nil, "no returned window means no repair")
check(r2Scope(s([161, 494], [[139]])) == nil, "missing window must be accounted for in strip")
check(r2Scope(s([161, 494], [[452, 139]])) == nil, "mixed residual group refuses repair")
check(r2Scope(s([161, 494], [[452], [452, 139]])) == nil, "overlapping strip refuses repair")
check(r2Scope(s([161, 494], [[161, 452]])) == nil, "visible and strip overlap refuses repair")
check(r2Scope(s([161, 494, 999], [[452]])) == nil, "unexpected visible window refuses repair")
check(r2Scope(s([161], [[452], [494]])) == nil, "lost destination refuses repair")
check(r2Scope(s([161, 494], [[452]], space: 2)) == nil, "different Space refuses repair")
check(RecoveryRestorationScope.select(original: r2Plan, started: s([494], [[161], [452]]), current: r2Partial) == nil,
      "original exact group must be present in start snapshot")
if let scope = r2Selected {
    check(DragRestorationPolicy.canRestore(scope.plan, current: r2Partial, foregroundPID: 1505,
          now: 20.9, postedAt: 20, inputIdle: true), "returned member foreground permits scoped restoration")
    check(!DragRestorationPolicy.canRestore(scope.plan, current: r2Partial, foregroundPID: 4243,
          now: 20.9, postedAt: 20, inputIdle: true), "missing member foreground does not authorize scoped restoration")
    check(!DragRestorationPolicy.canRestore(scope.plan, current: r2Partial, foregroundPID: 1505,
          now: 20.9, postedAt: 20, inputIdle: false), "scoped restoration preserves input veto")
    check(!DragRestorationPolicy.canRestore(scope.plan, current: r2Partial, foregroundPID: 1505,
          now: 23.1, postedAt: 20, inputIdle: true), "scoped restoration preserves mutation deadline")
    check(!DragRestorationPolicy.canRestore(scope.plan, current: s([161, 452, 494]), foregroundPID: 1505,
          now: 20.9, postedAt: 20, inputIdle: true), "late membership change invalidates repair scope")
} else { fatalError("missing R2 scope") }


func axWait(initial: Int32? = 1505) -> AXDestinationWait {
    AXDestinationWait(owners: [1392], previousOwners: [1505], initialPID: initial, deadline: 12)
}
var axLag = axWait()
axLag.observe(now: 10, safe: true, snapshotMatches: true, readingPID: 1505, livePID: 1505)
check(axLag.status == .waiting, "R1b stale known source foreground waits")
axLag.observe(now: 10.1, safe: true, snapshotMatches: true, readingPID: 1505, livePID: 1392)
check(axLag.status == .waiting, "mixed reading/live PID cannot establish stable destination")
axLag.observe(now: 10.2, safe: true, snapshotMatches: true, readingPID: 1392, livePID: 1392)
check(axLag.status == .waiting, "one fresh destination observation is insufficient")
axLag.observe(now: 10.3, safe: true, snapshotMatches: true, readingPID: 1392, livePID: 1392)
check(axLag.status == .ready(1392), "two fresh destination observations pin before AX capture")
var axOther = axWait(initial: 999)
check(axOther.status == .cancelled, "unrelated initial foreground is refused")
axOther = axWait()
axOther.observe(now: 10, safe: true, snapshotMatches: true, readingPID: 999, livePID: 1392)
check(axOther.status == .cancelled, "unrelated foreground observed while waiting is refused")
var axReverts = axWait()
axReverts.observe(now: 10, safe: true, snapshotMatches: true, readingPID: 1392, livePID: 1392)
axReverts.observe(now: 10.1, safe: true, snapshotMatches: true, readingPID: 1505, livePID: 1392)
check(axReverts.status == .cancelled, "pinned foreground cannot revert to source")
var axInterrupted = axWait()
axInterrupted.observe(now: 10, safe: false, snapshotMatches: true, readingPID: 1392, livePID: 1392)
check(axInterrupted.status == .cancelled, "input or cancellation vetoes foreground wait")
axInterrupted.observe(now: 10.1, safe: true, snapshotMatches: true, readingPID: 1392, livePID: 1392)
check(axInterrupted.status == .cancelled, "interrupted wait cannot rearm")
var axChanged = axWait()
axChanged.observe(now: 10, safe: true, snapshotMatches: false, readingPID: 1392, livePID: 1392)
check(axChanged.status == .cancelled, "stage changes veto foreground wait")
var axLate = axWait()
axLate.observe(now: 12, safe: true, snapshotMatches: true, readingPID: 1392, livePID: 1392)
check(axLate.status == .expired, "foreground wait deadline is fixed")
var axAlready = axWait(initial: 1392)
axAlready.observe(now: 10, safe: true, snapshotMatches: true, readingPID: 1392, livePID: 1392)
check(axAlready.status == .waiting, "already foreground still needs fresh readings")
axAlready.observe(now: 10.1, safe: true, snapshotMatches: true, readingPID: 1392, livePID: 1392)
check(axAlready.status == .ready(1392), "already foreground becomes ready after two samples")


check(DiagnosticDragTiming.standard.delay == 2 && DiagnosticDragTiming.standard.deadline == 8,
      "ordinary diagnostic delay and deadline remain unchanged")
let interruptionTiming = DiagnosticDragTiming.interruptionTest
check(interruptionTiming.delay == 8 && interruptionTiming.deadline == 14,
      "explicit interruption test extends only its pending interval")
var longPending = ShiftFallback(now: 100, initialDelay: interruptionTiming.delay)
check(longPending.take(now: 102, deadline: 114) == nil &&
      longPending.take(now: 107.999, deadline: 114) == nil,
      "long diagnostic cannot invoke at normal two-second deadline or before eight seconds")
check(longPending.take(now: 108, deadline: 114) == .initial &&
      longPending.take(now: 109, deadline: 114) == nil,
      "long diagnostic can consume exactly one initial attempt")
var interruptedPending = ShiftFallback(now: 100, initialDelay: interruptionTiming.delay)
interruptedPending.cancel()
check(interruptedPending.take(now: 108, deadline: 114) == nil &&
      !interruptedPending.isPending, "cancelled long pending attempt never becomes eligible")
var latePending = ShiftFallback(now: 100, initialDelay: interruptionTiming.delay)
check(latePending.take(now: 114, deadline: 114) == nil &&
      !latePending.isPending, "long diagnostic expires at fixed deadline")
var ordinaryFallbackTiming = ShiftFallback(now: 100)
check(ordinaryFallbackTiming.take(now: 101.999, deadline: 104) == nil &&
      ordinaryFallbackTiming.take(now: 102, deadline: 104) == .initial,
      "default AX fallback delay remains two seconds")


let residualTerminal = WindowGeometry(id: 161, pid: 1505, frame: WindowFrame(CGRect(x: 384, y: 120, width: 664, height: 379)))
let residualText = WindowGeometry(id: 452, pid: 4243, frame: WindowFrame(CGRect(x: 161, y: 56, width: 586, height: 488)))
let residualFinder = WindowGeometry(id: 674, pid: 1392, frame: WindowFrame(CGRect(x: 161, y: 94, width: 863, height: 436)))
let residualPlan = DragRestorationPlan(space: 1, group: [161,452], expectedVisible: [161,452,674],
    originalWindows: [161: residualTerminal, 452: residualText], destination: residualFinder)
let residualStarted = s([674], [[161,452], [99]])
let residualPartial = s([452,674], [[161], [99]])
func residualNext(_ current: Snapshot = residualPartial, verified: Set<WindowID> = [452],
                  attempts: Set<Set<WindowID>> = [[161,452]], now: TimeInterval = 103,
                  safe: Bool = true) -> Set<WindowID>? {
    ResidualAXPolicy.next(original: residualPlan, started: residualStarted, current: current,
                          verified: verified, attempted: attempts, now: now, inputBoundary: 100, safe: safe)
}
check(residualNext() == [161], "AX split selects exact unreturned singleton")
check(residualNext(s([161,674], [[452],[99]]), verified: [161]) == [452],
      "opposite split selects the opposite residual")
check(residualNext(s([161,452,674], [[99]]), verified: [161,452]) == nil,
      "complete original group never requests more")
check(ResidualAXPolicy.consistent(original: residualPlan, started: residualStarted,
      current: s([161,452,674], [[99]]), verified: [161,452]), "original group complete with unchanged unrelated strip")
check(residualNext(s([452,674], [[161,99]])) == nil, "mixed residual group refused")
check(residualNext(s([452,674], [[161]])) == nil, "unrelated strip change refused")
check(residualNext(s([452,674], [[161],[99],[161,777]])) == nil, "overlapping residual refused")
check(residualNext(s([452,674,777], [[161],[99]])) == nil, "unexpected visible member refused")
check(residualNext(s([674], [[161,452],[99]])) == nil, "lost verified member refused")
check(residualNext(s([452], [[161],[99],[674]])) == nil, "lost destination refused")
check(residualNext(s([452,674], [[161],[99]], space: 2)) == nil, "different Space refused")
check(residualNext(verified: []) == nil, "no verified progress never continues")
check(residualNext(attempts: [[161,452],[161]]) == nil, "attempted group never repeats")
check(residualNext(attempts: [[161,452],[2],[3],[4]]) == nil, "four requests including original is hard cap")
check(residualNext(attempts: []) == nil, "must descend from original attempted group")
check(residualNext(now: 106) == nil && residualNext(now: 99) == nil, "original input boundary bounds new requests")
check(residualNext(safe: false) == nil, "input cancellation or failed scope vetoes continuation")
check(!ResidualAXPolicy.consistent(original: residualPlan, started: residualStarted,
      current: residualPartial, verified: [161,452]), "cumulative verification cannot mask missing membership")


    
// Model the 15g observed membership; unrelated strip sets are hypothetical,
// not a reconstruction of the missing native final strip record.
let drag15gTerminal = WindowGeometry(id: 136, pid: 400, frame: WindowFrame(CGRect(x: 204, y: 108, width: 580, height: 385)))
let drag15gMonitor = WindowGeometry(id: 64, pid: 401, frame: WindowFrame(CGRect(x: 161, y: 83, width: 863, height: 640)))
let drag15gSettings = WindowGeometry(id: 31, pid: 398, frame: WindowFrame(CGRect(x: 161, y: 95, width: 723, height: 625)))
let drag15gPlan = DragRestorationPlan(space: 1, group: [64,136], expectedVisible: [31,64,136],
    originalWindows: [64: drag15gMonitor, 136: drag15gTerminal], destination: drag15gSettings)
let drag15gStarted = s([31], [[64,136],[175],[124],[125]])
check(ResidualAXPolicy.consistency(original: drag15gPlan, started: drag15gStarted,
      current: s([31,136], [[64],[175],[124],[125]]), verified: [136]) == .exact,
      "15g modeled partial drag has exact exposed scope when unrelated groups persist")
check(ResidualAXPolicy.consistency(original: drag15gPlan, started: drag15gStarted,
      current: s([31,136], [[64],[175],[124]]), verified: [136]) == .unrelatedStripChanged,
      "15g modeled partial drag has changed exposed scope when unrelated group disappears")
check(ResidualAXPolicy.consistency(original: drag15gPlan, started: drag15gStarted,
      current: s([31,136], [[64,175],[124],[125]]), verified: [136]) == .mixedResidual,
      "15g modeled partial drag cannot isolate a mixed residual")

let settingsDestination = WindowGeometry(id: 139, pid: 1451,
    frame: WindowFrame(CGRect(x: 150, y: 60, width: 723, height: 625)))
let settingsPlan = DragRestorationPlan(space: 1, group: [161,452], expectedVisible: [139,161,452],
    originalWindows: [161: residualTerminal, 452: residualText], destination: settingsDestination)
let settingsStarted = s([139], [[161,452],[674],[711,728]])
func finalProgress(_ current: Snapshot, returned: Set<WindowID> = [161],
                   pending: Set<WindowID> = [161]) -> ResidualAXPolicy.Progress {
    ResidualAXPolicy.progress(original: settingsPlan, started: settingsStarted, current: current,
                              verified: [452], returned: returned, pending: pending)
}
check(finalProgress(s([139,161,452], [[674],[711,728]])) == .strict,
      "R12 full returned membership with unchanged strip permits final repair")
let stripDelta = s([139,161,452], [[674],[999]])
check(finalProgress(stripDelta) == .terminalUnrelatedStripDelta && finalProgress(stripDelta).permitsRepair,
      "whole-group unrelated strip delta permits terminal repair only")
check(!ResidualAXPolicy.consistent(original: settingsPlan, started: settingsStarted,
      current: stripDelta, verified: [161,452]), "terminal repair cannot certify original strip continuity")
check(ResidualAXPolicy.next(original: settingsPlan, started: settingsStarted,
      current: stripDelta, verified: [161,452], attempted: [[161,452],[161]],
      now: 103, inputBoundary: 100, safe: true) == nil, "terminal strip delta never authorizes another request")
check(finalProgress(s([139,161,452], [])) == .terminalUnrelatedStripDelta,
      "unrelated whole groups absent on full membership remain terminal only")
check(finalProgress(s([139,161,452], [[674],[711],[728]])) == .unrelatedStripChanged,
      "regrouped known unrelated IDs veto even terminal repair")
check(finalProgress(s([139,161,452], [[674,999],[711,728]])) == .unrelatedStripChanged,
      "mixed old and new unrelated IDs veto repair")
check(finalProgress(s([139,161,452], [[161],[674]])) == .ambiguousStrip,
      "returned source still in strip vetoes repair")
check(finalProgress(s([139,161,452], [[674],[674,999]])) == .ambiguousStrip,
      "ambiguous unrelated strip vetoes repair")
check(finalProgress(s([139,161,452,999], [[674]])) == .changedVisible,
      "unexpected visible window vetoes repair")
check(finalProgress(s([139,161], [[452],[674]])) == .changedVisible,
      "lost previously verified window vetoes repair")
check(finalProgress(s([161,452], [[139],[674]])) == .changedVisible,
      "lost destination vetoes repair")
check(finalProgress(s([139,161,452], [[674]], space: 2)) == .changedSpace,
      "Space change vetoes repair")
check(finalProgress(s([139,161,452]), returned: [452]) == .invalidReturnedMembers,
      "already verified member cannot masquerade as new progress")
check(finalProgress(s([139,161,452]), pending: [161,999]) == .invalidReturnedMembers,
      "pending group outside original capture vetoes repair")
let third = WindowGeometry(id: 777, pid: 4243, frame: residualText.frame)
let threePlan = DragRestorationPlan(space: 1, group: [161,452,777], expectedVisible: [139,161,452,777],
    originalWindows: [161: residualTerminal,452: residualText,777: third], destination: settingsDestination)
let threeStarted = s([139], [[161,452,777],[674]])
func threeProgress(_ current: Snapshot) -> ResidualAXPolicy.Progress {
    ResidualAXPolicy.progress(original: threePlan, started: threeStarted, current: current,
                              verified: [452], returned: [161], pending: [161,777])
}
check(threeProgress(s([139,161,452], [[777],[674]])) == .strict,
      "partial residual progress with exact strip remains eligible")
check(threeProgress(s([139,161,452], [[777],[999]])) == .unrelatedStripChanged,
      "strip delta with outstanding original members vetoes repair")
check(threeProgress(s([139,161,452], [[777,674]])) == .mixedResidual,
      "residual mixed with unrelated group vetoes repair")
check(threeProgress(s([139,161,452], [[674]])) == .unaccountedMissing,
      "unaccounted missing member vetoes repair")

let settingsResidualStep = DragRestorationPlan(space: 1, group: [161], expectedVisible: [139,161,452],
    originalWindows: [161: residualTerminal], destination: settingsDestination)
let settingsResidualStarted = s([139,452], [[161],[674],[711,728]])
let settingsRepair = RecoveryRestorationScope.select(original: settingsResidualStep,
    started: settingsResidualStarted, current: stripDelta)
check(settingsRepair?.plan == settingsResidualStep && settingsRepair?.isPartial == false,
      "terminal strip delta still selects only the last returned original member")
check(DragRestorationPolicy.canRestore(settingsResidualStep, current: stripDelta,
      foregroundPID: 1505, now: 103, postedAt: 102, inputIdle: true),
      "returned Terminal foreground permits restoring captured Settings focus")
check(!DragRestorationPolicy.canRestore(settingsResidualStep, current: stripDelta,
      foregroundPID: 4243, now: 103, postedAt: 102, inputIdle: true),
      "previously repaired TextEdit foreground is not authorized for last-step repair")
check(!DragRestorationPolicy.canRestore(settingsResidualStep, current: stripDelta,
      foregroundPID: 1505, now: 103, postedAt: 102, inputIdle: false),
      "terminal strip delta does not override input veto")
check(!DragRestorationPolicy.canRestore(settingsResidualStep, current: stripDelta,
      foregroundPID: 1505, now: 105.01, postedAt: 102, inputIdle: true),
      "terminal strip delta does not override per-action mutation deadline")


let r15Text = WindowGeometry(id: 872, pid: residualText.pid, frame: residualText.frame)
let r15Settings = WindowGeometry(id: 879, pid: settingsDestination.pid, frame: settingsDestination.frame)
let r15Finder = WindowGeometry(id: 886, pid: residualFinder.pid, frame: residualFinder.frame)
let r15Plan = DragRestorationPlan(space: 1, group: [161,872,879], expectedVisible: [161,872,879,886],
    originalWindows: [161: residualTerminal,872: r15Text,879: r15Settings], destination: r15Finder)
let r15Start = s([886], [[161,872,879],[99]])
let r15Partial = s([872,886], [[161],[879],[99]])
func r15Decision(_ current: Snapshot = r15Partial, verified: Set<WindowID> = [872],
                 attempted: Set<Set<WindowID>> = [[161,872,879]], now: TimeInterval = 103,
                 safe: Bool = true) -> ResidualAXPolicy.Decision {
    ResidualAXPolicy.decision(original: r15Plan, started: r15Start, current: current,
        verified: verified, attempted: attempted, now: now, inputBoundary: 100, safe: safe)
}
let r15Selected = r15Decision()
check(r15Selected.group == [161] && r15Selected.reasons.isEmpty &&
      r15Selected.eligible == [[161],[879]], "R15 separate exact residuals allow deterministic selection")
let r15Delta = r15Decision(s([872,886], [[161],[879],[99],[1000]]))
check(r15Delta.group == nil && r15Delta.scope == .unrelatedStripChanged &&
      r15Delta.reasons == ["unrelatedStripChanged"], "R15 unrelated strip addition alone prevents continuation")
check(r15Decision(now: 106).reasons == ["requestAgeExceeded"], "R15 exact age limit reported")
check(r15Decision(now: 99).reasons == ["invalidClock"], "invalid input clock diagnosed")
check(r15Decision(now: .nan).group == nil, "nonfinite request time refused")
check(r15Decision(safe: false).reasons == ["authorizationUnsafe"], "authorization veto diagnosed")
let r15Multi = r15Decision(s([872,886], [[161],[879],[1000]]), now: 107, safe: false)
check(r15Multi.group == nil && Set(r15Multi.reasons) ==
      ["authorizationUnsafe","requestAgeExceeded","unrelatedStripChanged"],
      "concurrent vetoes diagnosed without granting continuation")
check(r15Decision(attempted: [[161,872,879],[161]]).group == [879],
      "already attempted singleton cannot be selected")
check(r15Decision(attempted: [[161,872,879],[161],[879]]).reasons == ["allResidualGroupsAttempted"],
      "exhausted exact residual candidates diagnosed")
check(r15Decision(attempted: [[161,872,879],[1],[2],[3]]).reasons.contains("requestLimit"),
      "request limit diagnosed independently")
check(r15Decision(s([872,886], [[161],[99]])).scope == .unaccountedMissing,
      "missing residual not present in strip diagnosed")
check(r15Decision(s([872,886], [[161,99],[879]])).scope == .mixedResidual,
      "mixed residual diagnosed")
check(r15Decision(s([872,886], [[161],[161,879],[99]])).scope == .ambiguousStrip,
      "overlap diagnosed")
check(r15Decision(s([872,886,1000], [[161],[879],[99]])).scope == .changedVisible,
      "unexpected visible member diagnosed")
check(r15Decision(s([872,886], [[161],[879],[99]], space: 2)).scope == .changedSpace,
      "Space change diagnosed")


let sparseSource = s([161,879,940], [[969]])
let sparseEmpty = s([969])
let sparseRecovered = s([969], [[161,879,940]])
check(EmptyStripTransitionHold.needed(previous: sparseSource, current: sparseEmpty),
      "R15c holds baseline even when every old strip ID is now visible")
check(EmptyStripTransitionHold.needed(previous: s([161]), current: s([969])),
      "empty old strip still holds genuine replacement")
check(!EmptyStripTransitionHold.needed(previous: sparseSource, current: s([161,879,940,969])),
      "all previous windows still visible needs no replacement hold")
check(!EmptyStripTransitionHold.needed(previous: sparseSource, current: s([969], space: 2)),
      "different Space never starts a replacement hold")
check(!EmptyStripTransitionHold.needed(previous: sparseSource, current: s([161,879])),
      "closure without new destination is not a replacement")
func sparseHold() -> EmptyStripTransitionHold {
    EmptyStripTransitionHold(previous: sparseSource, anchor: sparseEmpty,
        owners: [1392], initialPID: 6351, deadline: 103)
}
var sparse = sparseHold()
check(sparse.observe(current: sparseEmpty, now: 100, safe: true, identitiesMatch: true,
      readingPID: 6351, livePID: 6351) == .waiting, "old foreground lag and empty strip remain pending")
check(sparse.observe(current: sparseRecovered, now: 101, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .waiting, "first coherent sample cannot authorize recovery")
check(sparse.observe(current: sparseRecovered, now: 101.5, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .ready([161,879,940]), "R15c stable group resolves against original baseline")
var holdInput = sparseHold()
check(holdInput.observe(current: sparseRecovered, now: 101, safe: false, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .refused("inputOrCancellation"), "held transition refuses input or cancellation")
var holdExpiry = sparseHold()
check(holdExpiry.observe(current: sparseRecovered, now: 103, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .refused("deadline"), "late strip recovery cannot authorize")
var holdAnchor = sparseHold()
check(holdAnchor.observe(current: s([777], [[161,879,940]]), now: 101, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .refused("destinationChanged"), "anchor change refuses")
var holdIdentity = sparseHold()
check(holdIdentity.observe(current: sparseRecovered, now: 101, safe: true, identitiesMatch: false,
      readingPID: 1392, livePID: 1392) == .refused("destinationChanged"), "PID identity change refuses")
var holdSpace = sparseHold()
check(holdSpace.observe(current: s([969], [[161,879,940]], space: 2), now: 101, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .refused("destinationChanged"), "Space change during hold refuses")
var holdMixed = sparseHold()
check(holdMixed.observe(current: s([969], [[161,879,940,777]]), now: 101, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .refused("mixedSourceGroup"), "mixed source thumbnail refuses")
var holdOverlap = sparseHold()
check(holdOverlap.observe(current: s([969], [[161,879],[879,940]]), now: 101, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .refused("ambiguousStrip"), "overlap refuses")
var holdMissing = sparseHold()
check(holdMissing.observe(current: s([969], [[161,879]]), now: 101, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .waiting, "unaccounted displaced source cannot authorize")
var holdForeground = sparseHold()
check(holdForeground.observe(current: sparseRecovered, now: 101, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .waiting &&
      holdForeground.observe(current: sparseRecovered, now: 101.5, safe: true, identitiesMatch: true,
      readingPID: 6351, livePID: 6351) == .refused("foregroundChanged"), "pinned destination cannot revert to old owner")
var holdBounce = sparseHold()
check(holdBounce.observe(current: sparseRecovered, now: 101, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .waiting &&
      holdBounce.observe(current: sparseEmpty, now: 101.5, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .waiting &&
      holdBounce.observe(current: sparseRecovered, now: 102, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .waiting, "empty strip bounce resets stable candidate streak")


// Deadline evidence reports the last *evaluated* sample, not a late
// reading that the policy never evaluated.
var holdEvidence = sparseHold()
check(holdEvidence.lastEvaluatedAt == nil && holdEvidence.lastEvaluation == "notSampled",
      "hold evidence starts unevaluated")
check(holdEvidence.observe(current: sparseEmpty, now: 100, safe: true, identitiesMatch: true,
      readingPID: 6351, livePID: 6351) == .waiting &&
      holdEvidence.lastEvaluation == "sourceNotAccounted" &&
      holdEvidence.lastMissing == [161,879,940] && holdEvidence.stableSamples == 0,
      "empty strip evidence identifies missing source")
check(holdEvidence.observe(current: sparseRecovered, now: 102.8, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .waiting &&
      holdEvidence.lastEvaluation == "awaitingSecondCoherentSample" &&
      holdEvidence.lastAccounted == [161,879,940] && holdEvidence.lastMissing.isEmpty &&
      holdEvidence.pinnedPID == 1392 && holdEvidence.stableSamples == 1,
      "first in-budget coherent sample records streak and pinned foreground")
check(holdEvidence.observe(current: sparseRecovered, now: 103, safe: true, identitiesMatch: true,
      readingPID: 1392, livePID: 1392) == .refused("deadline") &&
      holdEvidence.lastEvaluatedAt == 102.8 &&
      holdEvidence.lastEvaluation == "awaitingSecondCoherentSample" &&
      holdEvidence.stableSamples == 1,
      "expiry does not advance eligibility or overwrite last evaluated evidence")
var evidenceLateStrip = sparseHold()
_ = evidenceLateStrip.observe(current: sparseEmpty, now: 102.8, safe: true,
      identitiesMatch: true, readingPID: 1392, livePID: 1392)
check(evidenceLateStrip.observe(current: sparseRecovered, now: 103.1, safe: true,
      identitiesMatch: true, readingPID: 1392, livePID: 1392) == .refused("deadline") &&
      evidenceLateStrip.lastEvaluation == "sourceNotAccounted" &&
      evidenceLateStrip.lastMissing == [161,879,940] && evidenceLateStrip.stableSamples == 0,
      "late populated strip is not reported as an evaluated candidate")
var evidenceForeground = sparseHold()
check(evidenceForeground.observe(current: sparseRecovered, now: 101, safe: true,
      identitiesMatch: true, readingPID: 6351, livePID: 6351) == .waiting &&
      evidenceForeground.lastEvaluation == "foregroundNotPinnedAndMatching" &&
      evidenceForeground.lastMissing.isEmpty && evidenceForeground.pinnedPID == nil,
      "complete strip can still be waiting for destination foreground")
var evidenceReady = sparseHold()
_ = evidenceReady.observe(current: sparseRecovered, now: 101, safe: true,
      identitiesMatch: true, readingPID: 1392, livePID: 1392)
check(evidenceReady.observe(current: sparseRecovered, now: 101.5, safe: true,
      identitiesMatch: true, readingPID: 1392, livePID: 1392) == .ready([161,879,940]) &&
      evidenceReady.lastEvaluation == "coherent" && evidenceReady.stableSamples == 2,
      "second coherent sample retains original ready decision")
var evidenceVeto = sparseHold()
check(evidenceVeto.observe(current: sparseRecovered, now: 101, safe: false,
      identitiesMatch: true, readingPID: 1392, livePID: 1392) == .refused("inputOrCancellation") &&
      evidenceVeto.lastEvaluatedAt == nil && evidenceVeto.stableSamples == 0,
      "input veto never evaluates eligibility")


func stripIdentity(_ before: Int? = 1, _ after: Int? = 1, owner: Bool? = true,
                   process: Bool? = true, ax: Bool? = true, numbered: Bool = true) -> StripEvidenceIdentity {
    StripEvidenceIdentity.classify(beforeCount: before, afterCount: after, ownerMatches: owner,
                                   processMatches: process, axMatches: ax, numberedBoth: numbered)
}
check(stripIdentity() == .sameNumberedAX, "strip evidence same numbered retained AX identity")
check(stripIdentity(numbered: false) == .sameGeometryMappedAX, "strip evidence geometry mapping distinguished")
check(stripIdentity(ax: nil) == .sameCGOwnerOnly, "CG owner alone cannot establish AX identity")
check(stripIdentity(nil, 1) == .cgUnavailable, "unavailable CG list is not absence")
check(stripIdentity(1, 0) == .cgMissing, "missing row separately classified")
check(stripIdentity(1, 2) == .cgAmbiguous, "duplicate CG rows ambiguous")
check(stripIdentity(owner: nil) == .cgUnavailable, "unknown owner cannot establish continuity")
check(stripIdentity(owner: false) == .ownerChanged, "PID change classified")
check(stripIdentity(process: false) == .processChanged, "process launch change overrides equal AX result")
check(stripIdentity(ax: false) == .axIdentityChanged, "different retained AX identity classified")

check(StripEvidenceNumber.resolve(attribute: 576, spi: 576) == .bothNumbers(576),
      "direct number sources agree")
check(StripEvidenceNumber.resolve(attribute: nil, spi: 576) == .privateNumber(576),
      "SPI works without AXWindowNumber")
check(StripEvidenceNumber.resolve(attribute: 576, spi: nil) == .publicNumber(576),
      "unavailable SPI preserves attribute evidence")
check(StripEvidenceNumber.resolve(attribute: 576, spi: 221) == .conflict,
      "contradictory direct IDs never select either")
check(StripEvidenceNumber.resolve(attribute: 576, spi: 221).id == nil,
      "conflict cannot supply a numeric mapping")
check(StripEvidenceNumber.resolve(attribute: 0, spi: 0) == .unavailable,
      "null window IDs cannot be identity evidence")
check(StripEvidenceNumber.resolve(attribute: nil, spi: nil) == .unavailable,
      "both unavailable stays unknown")
check(StripEvidenceNumber.resolve(attribute: nil, spi: 576).id == 576 &&
      StripEvidenceNumber.resolve(attribute: nil, spi: 576).label == "privateSPI",
      "private mapping reports its actual provenance")


// R19b: source 161 lingers in the first mixed visible sample.
let mixedBefore = s([161,879,940], [[221],[1281],[1099],[576]])
let mixedAnchor = s([161,1281])
let mixedSettled = s([1281], [[161,879,940],[576],[1099],[221]])
func mixedHold(initialPID: Int32? = 7007) -> EmptyStripTransitionHold {
    EmptyStripTransitionHold(previous: mixedBefore, anchor: mixedAnchor,
        owners: [7007], initialPID: initialPID, deadline: 103)
}
func mixedSample(_ hold: inout EmptyStripTransitionHold, _ current: Snapshot,
                 _ now: TimeInterval, safe: Bool = true, identities: Bool = true,
                 pid: Int32? = 7007) -> EmptyStripTransitionHold.Decision {
    hold.observe(current: current, now: now, safe: safe, identitiesMatch: identities,
                 readingPID: pid, livePID: pid)
}
var mixed = mixedHold()
check(mixed.destinationIDs == [1281] && mixed.lastVisible == [161,1281],
      "R19b freezes only newly visible destination IDs")
check(mixedSample(&mixed, mixedAnchor, 100) == .waiting,
      "mixed empty strip remains pending")
check(mixedSample(&mixed, mixedSettled, 100.45) == .waiting && mixed.lastVisible == [1281],
      "first monotonic contraction is accepted but cannot authorize")
check(mixedSample(&mixed, mixedSettled, 100.9) == .ready([161,879,940]),
      "second coherent sample recovers full original source group")
var mixedIncomplete = mixedHold()
let contractedEmpty = s([1281])
check(mixedSample(&mixedIncomplete, contractedEmpty, 100.45) == .waiting &&
      mixedSample(&mixedIncomplete, s([1281], [[879,940]]), 100.9) == .waiting &&
      mixedSample(&mixedIncomplete, mixedSettled, 101.35) == .waiting &&
      mixedSample(&mixedIncomplete, mixedSettled, 101.8) == .ready([161,879,940]),
      "contracted source must be completely accounted for before two stable samples")
var mixedStillVisible = mixedHold()
let coherentMixed = s([161,1281], [[879,940]])
check(mixedSample(&mixedStillVisible, coherentMixed, 100.45) == .waiting &&
      mixedSample(&mixedStillVisible, coherentMixed, 100.9) == .waiting,
      "mixed initial anchor cannot authorize a partial handoff while source remains visible")
check(mixedSample(&mixedStillVisible, coherentMixed, 103) == .refused("deadline"),
      "persistent mixed anchor expires without mutation")
var mixedLoss = mixedHold()
check(mixedSample(&mixedLoss, s([161], [[879,940],[1281]]), 100.45) == .refused("destinationChanged"),
      "actual destination loss refuses")
var mixedReplacement = mixedHold()
check(mixedSample(&mixedReplacement, s([161,777], [[879,940],[1281]]), 100.45) == .refused("destinationChanged"),
      "replacement destination refuses")
var mixedNew = mixedHold()
check(mixedSample(&mixedNew, s([1281,777], [[161,879,940]]), 100.45) == .refused("destinationChanged"),
      "new arrival refuses even when true destination remains")
var mixedReappear = mixedHold()
check(mixedSample(&mixedReappear, mixedSettled, 100.45) == .waiting &&
      mixedSample(&mixedReappear, mixedAnchor, 100.9) == .refused("destinationChanged"),
      "contracted source cannot reappear")
var mixedOldReturn = mixedHold()
check(mixedSample(&mixedOldReturn, s([879,1281], [[161,940]]), 100.45) == .refused("destinationChanged"),
      "originally absent source cannot appear")
var mixedInput = mixedHold()
check(mixedSample(&mixedInput, mixedSettled, 100.45, safe: false) == .refused("inputOrCancellation"),
      "contraction cannot bypass input or generation veto")
var mixedPID = mixedHold()
check(mixedSample(&mixedPID, mixedSettled, 100.45, identities: false) == .refused("destinationChanged"),
      "contraction cannot bypass destination PID check")
var mixedSpace = mixedHold()
check(mixedSample(&mixedSpace, s([1281], [[161,879,940]], space: 2), 100.45) == .refused("destinationChanged"),
      "contraction cannot cross Spaces")
var mixedBadGroup = mixedHold()
check(mixedSample(&mixedBadGroup, s([1281], [[161,879,940,221]]), 100.45) == .refused("mixedSourceGroup"),
      "contracted source cannot be grouped with unrelated IDs")
var mixedDuplicateGroup = mixedHold()
check(mixedSample(&mixedDuplicateGroup, s([1281], [[161,879],[161,940]]), 100.45) == .refused("ambiguousStrip"),
      "contracted source cannot belong to overlapping groups")
var mixedForeground = mixedHold()
check(mixedSample(&mixedForeground, mixedSettled, 100.45, pid: 1505) == .refused("foregroundChanged"),
      "old source PID is not a destination owner after pinning")
var mixedLag = mixedHold(initialPID: 1505)
check(mixedSample(&mixedLag, mixedAnchor, 100, pid: 1505) == .waiting &&
      mixedSample(&mixedLag, mixedSettled, 100.45, pid: 1505) == .waiting &&
      mixedSample(&mixedLag, mixedSettled, 100.9) == .waiting &&
      mixedSample(&mixedLag, mixedSettled, 101.35) == .ready([161,879,940]),
      "original source foreground lag is permitted but never authorizes")
let originalOwnerMap = EmptyStripTransitionHold.ownerMap(visible: mixedBefore.visible,
    windows: [(161,1505),(879,6351),(940,1506)])!
let mixedOwnerMap = EmptyStripTransitionHold.ownerMap(visible: mixedAnchor.visible,
    windows: [(161,1505),(1281,7007)])!
let settledOwnerMap = EmptyStripTransitionHold.ownerMap(visible: mixedSettled.visible,
    windows: [(1281,7007)])!
check(EmptyStripTransitionHold.initialOwnersMatch(previous: originalOwnerMap, anchor: mixedOwnerMap),
      "lingering source identity agrees with original capture")
check(!EmptyStripTransitionHold.initialOwnersMatch(previous: originalOwnerMap, anchor: [161:999,1281:7007]),
      "lingering source PID change refuses initial capture")
check(EmptyStripTransitionHold.remainingOwnersMatch(anchor: mixedOwnerMap, current: settledOwnerMap),
      "identity comparison accepts only retained rows after contraction")
check(!EmptyStripTransitionHold.remainingOwnersMatch(anchor: mixedOwnerMap, current: [1281:999]),
      "real destination PID replacement refuses")
check(!EmptyStripTransitionHold.remainingOwnersMatch(anchor: mixedOwnerMap, current: [161:999,1281:7007]),
      "still visible source PID replacement refuses")
check(!EmptyStripTransitionHold.remainingOwnersMatch(anchor: mixedOwnerMap, current: [1281:7007,777:7007]),
      "unrecognized ID refuses even under same destination PID")
check(EmptyStripTransitionHold.ownerMap(visible: [1281], windows: [(1281,7007),(1281,7007)]) == nil,
      "duplicate window rows refuse")
check(EmptyStripTransitionHold.ownerMap(visible: [161,1281], windows: [(1281,7007)]) == nil,
      "missing window row refuses")
check(EmptyStripTransitionHold.ownerMap(visible: [1281], windows: [(1281,0)]) == nil,
      "invalid PID refuses")
check(EmptyStripTransitionHold.ownerMap(visible: [1281], windows: [(1281,7007),(161,1505)]) == nil,
      "unexpected CG row refuses")


// Read-only Stage evidence never equates desktop Space membership with a stage.
let evidenceSource = s([161,940], [[221],[576]])
let evidenceDestination = s([1357], [[161,940],[221],[576]])
check(StageEvidencePolicy.trackedIDs(evidenceSource) == [161,221,576,940],
      "Stage evidence tracks visible and sidelined window IDs")
check(StageEvidencePolicy.trackedIDs(previous: evidenceSource, current: evidenceDestination) ==
      [161,221,576,940,1357],
      "Stage evidence compares the union of before and after IDs")
// SG-AUDIT-01: compare projections without inferring a native split/merge.
let projectionBefore = s([160], [[59],[115],[109],[337]])
let projectionAfter = s([59], [[115],[326],[109,160],[337]])
let projection = StageEvidenceProjectionDelta.compare(before: projectionBefore, after: projectionAfter)
check(projection?.visibleToStrip == [160] && projection?.stripToVisible == [59] &&
      projection?.becameUnrepresented == [] && projection?.becameRepresented == [326],
      "SG-DIAG-06c observed representation movement, not native regrouping")
check(projection?.removedExposedGroups == [[59],[109]] &&
      projection?.addedExposedGroups == [[326],[109,160]],
      "exposed group set changes retained independently of window movement")
check(projection?.diagnostic.contains("nativeGroupContinuity=unproven authorizationUse=none") == true,
      "projection delta explicitly cannot authorize recovery")
let projectionOmission = StageEvidenceProjectionDelta.compare(
    before: s([9], [[1,2],[3]]), after: s([9], [[3]]))
check(projectionOmission?.becameUnrepresented == [1,2] &&
      projectionOmission?.removedExposedGroups == [[1,2]],
      "omitted group members become unrepresented, not inferred singletons")
let projectionUnchanged = StageEvidenceProjectionDelta.compare(
    before: projectionBefore, after: projectionBefore)
check(projectionUnchanged?.visibleToStrip == [] && projectionUnchanged?.stripToVisible == [] &&
      projectionUnchanged?.becameUnrepresented == [] && projectionUnchanged?.becameRepresented == [] &&
      projectionUnchanged?.removedExposedGroups == [] && projectionUnchanged?.addedExposedGroups == [],
      "unchanged projection has no delta but does not prove continuity")
check(StageEvidenceProjectionDelta.compare(before: projectionBefore,
      after: Snapshot(space: projectionBefore.space + 1, visible: [59], groups: [[109,160]])) == nil,
      "desktop Space change not compared as a same-Space projection")
check(StageEvidenceProjectionDelta.compare(before: projectionBefore,
      after: s([59], [[59,109]])) == nil &&
      StageEvidenceProjectionDelta.compare(before: projectionBefore,
      after: s([59], [[109,160],[160]])) == nil &&
      StageEvidenceProjectionDelta.compare(before: projectionBefore,
      after: s([59], [[0,109]])) == nil &&
      StageEvidenceProjectionDelta.compare(before: projectionBefore,
      after: s([59], [[]])) == nil,
      "ambiguous canonical projections rejected")

let evidenceLarge = s(Set((1...24).map(UInt32.init)))
check(StageEvidencePolicy.allTrackedIDs(evidenceLarge).count == 24,
      "Stage evidence retains full requested inventory before sampling cap")
check(StageEvidencePolicy.trackedIDs(evidenceLarge).count == StageEvidencePolicy.maximumWindowIDs &&
      StageEvidencePolicy.trackedIDs(evidenceLarge) == Array(1...16).map(UInt32.init),
      "Stage evidence window inventory is deterministically bounded")
let desktopOne = WindowSpaceMembership.spaces([1])
let desktopOneAgain = WindowSpaceMembership.spaces([1])
let desktopTwo = WindowSpaceMembership.spaces([2])
check(StageEvidencePolicy.compare(desktopOne, desktopOneAgain) == .unchanged,
      "identical desktop Space sets are recognized as unchanged")
check(StageEvidencePolicy.compare(desktopOne, desktopTwo) == .changed,
      "different desktop Space sets are recognized as changed")
check(StageEvidencePolicy.compare(.empty, desktopOne) == .emptyAmbiguous,
      "empty private Space results remain ambiguous")
check(StageEvidencePolicy.compare(.spaces([]), desktopOne) == .emptyAmbiguous,
      "empty set payloads cannot masquerade as a known Space assignment")
check(StageEvidencePolicy.compare(.unavailable("symbolUnavailable"), desktopOne) == .unavailable,
      "unavailable private Space results remain unknown")
check(StageEvidencePolicy.relation(desktopOne, WindowSpaceMembership.spaces([1,2])) == .overlap,
      "overlapping desktop Space sets are reported as overlap")
check(StageEvidencePolicy.relation(desktopOne, desktopTwo) == .disjoint,
      "disjoint desktop Space sets are reported as disjoint")
check(StageEvidencePolicy.relation(.empty, desktopOne) == .emptyAmbiguous,
      "empty Space results cannot establish a pairwise relationship")
check(StageEvidencePolicy.relation(.spaces([]), desktopOne) == .emptyAmbiguous,
      "empty set payloads cannot establish pairwise Space overlap")
check(StageEvidencePolicy.stageGroupContinuity == "unproven",
      "desktop Space co-membership never establishes Stage Manager group continuity")

let stageLogLine = #"{"timestamp":"2026-11-29 20:00:00.000","processID":321,"category":"Stage","subsystem":"com.apple.windowmanagement","eventMessage":"Stage windows did change: <private> -> <private>"}"#
let stageLogEvent = StageManagerLogPolicy.parse(stageLogLine)
check(stageLogEvent?.timestamp == "2026-11-29 20:00:00.000" &&
      stageLogEvent?.processID == 321 && stageLogEvent?.category == "Stage" &&
      stageLogEvent?.payloadRedacted == true,
      "WindowManagement stage-change log marker is parsed without retaining private payload")
let wrongSubsystemLog = #"{"timestamp":"now","subsystem":"com.apple.WindowManager","eventMessage":"Stage windows did change"}"#
check(StageManagerLogPolicy.parse(wrongSubsystemLog) == nil,
      "stage-change log parser rejects unrelated subsystems")
let wrongMessageLog = #"{"timestamp":"now","subsystem":"com.apple.windowmanagement","eventMessage":"unrelated event"}"#
check(StageManagerLogPolicy.parse(wrongMessageLog) == nil,
      "stage-change log parser rejects unrelated WindowManagement events")

let inventory = StageEvidencePolicy.inventorySelection(
    candidates: Set([0, 3, 7, 9]), represented: Set([3, 9]))
check(inventory.total == 1 && inventory.selected == [7] && !inventory.truncated,
      "inventory excludes represented and zero IDs")
let largeInventory = StageEvidencePolicy.inventorySelection(
    candidates: Set((1...30).map(UInt32.init)), represented: Set([1, 2]))
check(largeInventory.total == 28 && largeInventory.selected == Array(3...18).map(UInt32.init) &&
      largeInventory.truncated, "unrepresented inventory has independent deterministic cap")

let settleSnapshot = s([9], [[1,2]])
let settleKey = StageEvidenceReadingKey(snapshot: settleSnapshot, orderedGroups: [[1,2]], frontToBack: [9], foregroundPID: 42, visibleOwners: [.init(id: 9, pid: 42)])
let reorderedKey = StageEvidenceReadingKey(snapshot: settleSnapshot, orderedGroups: [[2,1]], frontToBack: [9], foregroundPID: 42, visibleOwners: [.init(id: 9, pid: 42)])
var evidenceDwell = StageEvidenceSettleGate()
check(!evidenceDwell.ingest(settleKey, now: 10), "first diagnostic observation is not settled")
check(!evidenceDwell.ingest(settleKey, now: 10.3), "repeat before diagnostic dwell is not settled")
check(evidenceDwell.ingest(settleKey, now: 10.7), "repeated diagnostic key settles after dwell")
check(!evidenceDwell.ingest(reorderedKey, now: 11), "AX order change invalidates diagnostic dwell")
check(evidenceDwell.ingest(reorderedKey, now: 11.7), "new AX order can settle independently")
let foregroundChanged = StageEvidenceReadingKey(snapshot: settleSnapshot, orderedGroups: [[2,1]],
    frontToBack: [9], foregroundPID: 43, visibleOwners: [.init(id: 9, pid: 42)])
check(!evidenceDwell.ingest(foregroundChanged, now: 12), "foreground-only change invalidates diagnostic dwell")
check(evidenceDwell.ingest(foregroundChanged, now: 12.7), "foreground-only change can settle")
let ownerChanged = StageEvidenceReadingKey(snapshot: settleSnapshot, orderedGroups: [[2,1]],
    frontToBack: [9], foregroundPID: 43, visibleOwners: [.init(id: 9, pid: 43)])
check(!evidenceDwell.ingest(ownerChanged, now: 13), "owner change invalidates diagnostic dwell")
evidenceDwell.reset()
check(!evidenceDwell.ingest(reorderedKey, now: 14), "reset discards diagnostic dwell")

let exposedEvidenceGroups: Set<Set<WindowID>> = [[1,2],[3]]
check(StageEvidenceGroupRecord.classify([2,1], actionable: true, exposedGroups: exposedEvidenceGroups) == .actionable,
      "action-capable group matches exposed set regardless of raw order")
check(StageEvidenceGroupRecord.classify([5,6], actionable: true, exposedGroups: exposedEvidenceGroups) == .actionableOutsideExposedGroups,
      "alternate action-capable group is not assumed exposed")
check(StageEvidenceGroupRecord.classify([2,1], actionable: false, exposedGroups: exposedEvidenceGroups) == .nonActionableMatchesStrip,
      "non-actionable exact exposed membership is only corroboration")
check(StageEvidenceGroupRecord.classify([5,6], actionable: false, exposedGroups: exposedEvidenceGroups) == .nonActionableOutsideStrip,
      "non-actionable disjoint group is an observation lead")
check(StageEvidenceGroupRecord.classify([2,5], actionable: false, exposedGroups: exposedEvidenceGroups) == .nonActionablePartialOverlap,
      "partial overlap is not exact exposed membership")
check(StageEvidenceGroupRecord.classify([1,1], actionable: false, exposedGroups: exposedEvidenceGroups) == .malformed &&
      StageEvidenceGroupRecord.classify([0,1], actionable: true, exposedGroups: exposedEvidenceGroups) == .malformed,
      "duplicate and zero group IDs remain malformed")
check(StageEvidenceGroupRecord.classify([], actionable: false, exposedGroups: exposedEvidenceGroups) == .empty,
      "empty group record is not membership")

var logFramer = StageManagerLogFramer(limit: 4)
let firstLogFragment = logFramer.append(Data("ab".utf8))
check(firstLogFragment.lines.isEmpty && firstLogFragment.dropped == 0,
      "log framer retains incomplete record")
let completedLogRecords = logFramer.append(Data("cd\nx\n".utf8))
check(completedLogRecords.lines == [Data("abcd".utf8), Data("x".utf8)] &&
      completedLogRecords.dropped == 0,
      "log framer accepts exact limit and multiple complete records")
let oversizedLogFragment = logFramer.append(Data("abcde".utf8))
check(oversizedLogFragment.lines.isEmpty && oversizedLogFragment.dropped == 1,
      "log framer discards oversized record before newline")
let nextLogRecords = logFramer.append(Data("z\nok\n".utf8))
check(nextLogRecords.lines == [Data("ok".utf8)] && nextLogRecords.dropped == 0,
      "log framer discards oversized suffix and resumes at next record")
let oversizedLogBatch = logFramer.append(Data("12345\n67890\n".utf8))
check(oversizedLogBatch.lines.isEmpty && oversizedLogBatch.dropped == 2,
      "log framer counts each oversized record once")
_ = logFramer.append(Data("old".utf8))
logFramer = StageManagerLogFramer(limit: 4)
check(logFramer.append(Data("new\n".utf8)).lines == [Data("new".utf8)],
      "fresh log framing session cannot inherit partial record")

let old = s([1, 2], [[9]])
let withStrip = s([1, 2], [[8], [9]])
let overlay = s([1, 2, 8])
let afterOverlay = s([8], [[1, 2], [9]])
check(MergePolicy.stripTemporarilyUnavailable(previous: withStrip, current: overlay), "empty strip with some thumbnail IDs on-screen preserves the baseline")
check(!MergePolicy.stripTemporarilyUnavailable(previous: withStrip, current: s([1, 2, 8, 9])), "empty strip can represent all groups merged")
check(!MergePolicy.stripTemporarilyUnavailable(previous: withStrip, current: s([1, 2, 8], space: 2)), "empty strip on another desktop resets the baseline")
let frameOriginal = WindowFrame(CGRect(x: 232, y: 84, width: 664, height: 379))
let frameAfterDrag = WindowFrame(CGRect(x: 412, y: 288, width: 664, height: 379))
let sourceGeometry = WindowGeometry(id: 161, pid: 1505, frame: frameOriginal)
let destinationGeometry = WindowGeometry(id: 341, pid: 1392,
    frame: WindowFrame(CGRect(x: 161, y: 94, width: 863, height: 436)))
let restorationPlan = DragRestorationPlan(space: 1, group: [161], expectedVisible: [161, 341],
    originalWindows: [161: sourceGeometry], destination: destinationGeometry)
check(DragRestorationPolicy.isValid(restorationPlan), "drag restoration plan requires exact source and destination window identities")
check(!frameAfterDrag.approximatelyMatches(frameOriginal), "observed drag displacement is detected as geometry drift")
check(frameAfterDrag.approximatelyMatches(WindowFrame(CGRect(x: 412.5, y: 288, width: 664, height: 379))),
      "geometry verification tolerates only small AX/CG rounding differences")
check(DragRestorationPolicy.canRestore(restorationPlan, current: s([161, 341]), foregroundPID: 1505,
      now: 20.9, postedAt: 20, maxAge: 3, inputIdle: true),
      "restoration permits the drag-caused source app foreground within the short recovery window")
check(DragRestorationPolicy.canRestore(restorationPlan, current: s([161, 341]), foregroundPID: 1392,
      now: 20.9, postedAt: 20, maxAge: 3, inputIdle: true),
      "restoration permits the original destination app foreground")
check(!DragRestorationPolicy.canRestore(restorationPlan, current: s([161, 341]), foregroundPID: 999,
      now: 20.9, postedAt: 20, maxAge: 3, inputIdle: true),
      "restoration refuses an unrelated foreground app")
check(!DragRestorationPolicy.canRestore(restorationPlan, current: s([161, 341]), foregroundPID: 1505,
      now: 23.1, postedAt: 20, maxAge: 3, inputIdle: true),
      "restoration expires rather than moving windows after a delayed observation")
check(!DragRestorationPolicy.canRestore(restorationPlan, current: s([161, 341], space: 2), foregroundPID: 1505,
      now: 20.9, postedAt: 20, maxAge: 3, inputIdle: true),
      "restoration never crosses Spaces")
check(!DragRestorationPolicy.canRestore(restorationPlan, current: s([161, 341]), foregroundPID: 1505,
      now: 20.9, postedAt: 20, maxAge: 3, inputIdle: false),
      "restoration refuses while user input is active")
check(!DragRestorationPolicy.canRestore(restorationPlan, current: s([161, 341, 999]), foregroundPID: 1505,
      now: 20.9, postedAt: 20, maxAge: 3, inputIdle: true),
      "restoration refuses an unexpected additional visible window")

let vmTarget = WindowFrame(CGRect(x: 137, y: 105, width: 664, height: 379))
let vmSettled = WindowFrame(CGRect(x: 137, y: 104, width: 664, height: 380))
check(vmSettled.approximatelyMatches(vmTarget), "VM final geometry fits unchanged two-point tolerance")
check(!frameAfterDrag.approximatelyMatches(vmTarget), "VM initial displaced frame remains outside tolerance")
var settling = DragSettlingVerifier(expected: [161], deadline: 12)
settling.observe(now: 10, safe: true, matches: [], focusMatches: true)
check(settling.status == .waiting && settling.verifiedWindows.isEmpty, "first stale CG sample is not terminal")
settling.observe(now: 10.2, safe: true, matches: [161], focusMatches: true)
check(settling.status == .waiting && settling.verifiedWindows.isEmpty, "one matching sample is insufficient")
settling.observe(now: 10.4, safe: true, matches: [161], focusMatches: true)
check(settling.status == .verified && settling.verifiedWindows == [161] && settling.focusVerified,
      "two consecutive matching samples verify geometry and focus")
var bouncing = DragSettlingVerifier(expected: [161], deadline: 12)
bouncing.observe(now: 10, safe: true, matches: [161], focusMatches: true)
bouncing.observe(now: 10.2, safe: true, matches: [], focusMatches: false)
bouncing.observe(now: 10.4, safe: true, matches: [161], focusMatches: true)
check(bouncing.verifiedWindows.isEmpty && !bouncing.focusVerified, "mismatch resets geometry and focus streaks")
bouncing.observe(now: 10.5, safe: false, matches: [161], focusMatches: true)
check(bouncing.status == .cancelled && bouncing.verifiedWindows.isEmpty && !bouncing.focusVerified,
      "identity or input interruption cancels without verification")
bouncing.observe(now: 10.6, safe: true, matches: [161], focusMatches: true)
check(bouncing.status == .cancelled, "cancelled settling never rearms")
var late = DragSettlingVerifier(expected: [161], deadline: 12)
late.observe(now: 11.9, safe: true, matches: [161], focusMatches: true)
late.observe(now: 12.1, safe: true, matches: [161], focusMatches: true)
check(late.status == .expired && late.verifiedWindows.isEmpty, "late sample cannot establish success")
var capped = DragSettlingVerifier(expected: [161], deadline: 12, maxSamples: 2)
capped.observe(now: 10, safe: true, matches: [], focusMatches: true)
capped.observe(now: 10.1, safe: true, matches: [], focusMatches: true)
check(capped.status == .expired && capped.verifiedWindows.isEmpty && capped.focusVerified,
      "sample cap reports focus independently of geometry")

let incompletePlan = DragRestorationPlan(space: 1, group: [161, 162], expectedVisible: [161, 162, 341],
    originalWindows: [161: sourceGeometry], destination: destinationGeometry)
check(!DragRestorationPolicy.isValid(incompletePlan), "restoration refuses incomplete source geometry")
let replacementBefore = s([161], [[341], [221], [139]])
let replacementEmpty = s([341])
let replacementRestored = s([341], [[139], [161], [221]])
check(!replacementBefore.visible.isSubset(of: replacementEmpty.visible) &&
      MergePolicy.stripTemporarilyUnavailable(previous: replacementBefore, current: replacementEmpty),
      "empty strip during stage replacement preserves the old baseline even when its visible window disappears")
check(MergePolicy.candidates(previous: replacementBefore, current: replacementRestored) == [[161]],
      "restored strip recovers the displaced prior group candidate")
check(!MergePolicy.stripTemporarilyUnavailable(previous: replacementBefore,
      current: s([341, 221, 139])), "empty strip is coherent when every previously sidelined ID is visible")
var stripGuard = StripAvailabilityGuard(gracePeriod: 3)
check(stripGuard.evaluate(previous: replacementBefore, current: replacementEmpty, now: 10) == .holdStarted,
      "first ambiguous empty-strip snapshot starts a bounded grace period")
check(stripGuard.evaluate(previous: replacementBefore, current: replacementEmpty, now: 12.9) == .holding,
      "ambiguous strip remains held inside the grace period")
check(stripGuard.evaluate(previous: replacementBefore, current: replacementEmpty, now: 13) == .expired,
      "empty-strip grace expires at its fixed deadline")
check(stripGuard.evaluate(previous: replacementBefore, current: replacementEmpty, now: 13.1) == .available,
      "expired empty-strip episode does not rearm indefinitely")
check(stripGuard.evaluate(previous: replacementBefore, current: replacementRestored, now: 13.2) == .available,
      "restored AX strip clears the unavailable-strip episode")
stripGuard.reset()
check(stripGuard.evaluate(previous: replacementBefore, current: replacementEmpty, now: 14) == .holdStarted,
      "explicit reset permits a new bounded observation episode")
check(MergePolicy.candidates(previous: withStrip, current: afterOverlay) == [[1, 2]], "switch after an overlay uses the original stage")
check(MergePolicy.candidates(previous: old, current: s([3], [[1, 2], [9]])) == [[1, 2]], "new window replaces old group")
check(MergePolicy.candidates(previous: old, current: s([1, 2, 3], [[9]])).isEmpty, "already additive")
check(MergePolicy.candidates(previous: old, current: s([3], [[1, 2, 9]])).isEmpty, "reject unrelated group member")
check(MergePolicy.candidates(previous: old, current: s([3], [[1, 2]], space: 2)).isEmpty, "reject different desktop")
check(MergePolicy.candidates(previous: old, current: s([1], [[2]])).isEmpty, "window disappears without incoming window")
check(MergePolicy.candidates(previous: old, current: s([], [[1, 2]])).isEmpty, "show desktop")
check(MergePolicy.candidates(previous: old, current: s([3], [])).isEmpty, "no matching AX group")
check(MergePolicy.next(remaining: [1, 2], anchor: [3], space: 1, current: s([1, 3], [[2]])) == [2], "continue only with remaining known group")
check(MergePolicy.next(remaining: [1, 2], anchor: [3], space: 1, current: s([4], [[1, 2]])) == nil, "abort if new stage disappears")
check(MergePolicy.next(remaining: [1, 2, 4], anchor: [1, 3], space: 1, current: s([3], [[2, 4]])) == nil, "abort if a restored window disappears")
check(MergePolicy.next(remaining: [1, 2, 4], anchor: [1, 3], space: 1, current: s([1, 3], [[2, 4, 9]])) == nil, "reject an unrelated window after partial recovery")
let partial = MergeOutcome(expected: [1, 2, 3], current: s([1, 3], [[2, 9]]))
check(partial.missing == [2], "outcome identifies missing prior window")
check(partial.stillInStrip == [2], "outcome identifies missing window still in strip")
check(partial.blockedGroups == [[2, 9]], "outcome identifies mixed group")
check(!partial.verified, "partial membership is not verified")
let extra = MergeOutcome(expected: [1, 2, 3], current: s([1, 2, 3, 9]))
check(extra.unexpected == [9] && !extra.verified, "unexpected arrival prevents verification")
let absent = MergeOutcome(expected: [1, 2, 3], current: s([1, 3]))
check(absent.missing == [2] && absent.stillInStrip.isEmpty, "missing from both stage and strip is distinguishable")
check(MergeOutcome(expected: [1, 2, 3], current: s([1, 2, 3])).verified, "exact expected membership verified")
var lag = ForegroundGate(owners: [459], initialPID: 1854)
check(lag.state == .waiting && lag.pinnedPID == nil, "outgoing foreground PID cannot authorize gesture")
lag.observe(1854)
check(lag.state == .waiting, "initial lag does not cancel fallback")
lag.observe(459)
check(lag.pinnedPID == 459, "destination foreground settles and pins")
lag.observe(1854)
check(lag.state == .cancelled && lag.pinnedPID == nil, "foreground change after pin cancels")
lag.observe(459)
check(lag.state == .cancelled, "foreground cancellation cannot rearm")
var other = ForegroundGate(owners: [459], initialPID: 1854)
other.observe(999)
check(other.state == .cancelled, "unrelated foreground while waiting cancels")
var unknown = ForegroundGate(owners: [459], initialPID: nil)
unknown.observe(nil)
check(unknown.state == .waiting, "unknown initial foreground waits")
unknown.observe(459)
check(unknown.pinnedPID == 459, "known destination can settle from nil")
check(ForegroundGate(owners: [459], initialPID: 459).pinnedPID == 459, "already settled destination pins immediately")
check(ForegroundGate(owners: [], initialPID: 459).state == .cancelled, "no known owner fails closed")
var fallback = ShiftFallback(now: 10)
check(fallback.isPending, "initial fallback is pending")
check(fallback.take(now: 11.9, deadline: 14) == nil, "fallback waits for AX action")
check(fallback.take(now: 12, deadline: 14) == .initial, "one initial fallback")
check(!fallback.isPending, "consumed initial fallback is not pending")
check(fallback.take(now: 12.1, deadline: 14) == nil, "initial fallback is consumed")
fallback.scheduleAfterReveal(now: 12.2)
check(fallback.isPending, "scheduled reveal retry is pending")
check(fallback.take(now: 12.9, deadline: 15.2) == nil, "retry waits for reveal to settle")
check(fallback.take(now: 13.3, deadline: 15.2) == .afterReveal, "one retry after reveal")
fallback.scheduleAfterReveal(now: 13.4)
check(fallback.take(now: 14.5, deadline: 16) == nil, "no repeated reveal retries")
var cancelled = ShiftFallback(now: 10)
_ = cancelled.take(now: 12, deadline: 14)
cancelled.scheduleAfterReveal(now: 12.2)
cancelled.cancel()
check(cancelled.take(now: 13.3, deadline: 15.2) == nil, "stage change cancels reveal retry")
cancelled.scheduleAfterReveal(now: 13.4)
check(cancelled.take(now: 14.5, deadline: 16) == nil, "cancelled fallback cannot be rearmed")
var expired = ShiftFallback(now: 10)
_ = expired.take(now: 12, deadline: 14)
expired.scheduleAfterReveal(now: 12.2)
check(expired.take(now: 15.2, deadline: 15.2) == nil, "deadline prevents retry")
var stabilizer = Stabilizer()
check(!stabilizer.ingest(old), "first snapshot not stable")
check(stabilizer.ingest(old), "second snapshot stable")
check(!stabilizer.ingest(s([3])), "changed snapshot not stable")
stabilizer.reset()
check(!stabilizer.ingest(s([3])), "reset clears stability")

// The actual field assignment adapter is exercised with unequal initial
// numbers, a second gesture, and a failed readback (no event posting).
final class MockDragEvent {
    var number: Int64
    init(_ number: Int64) { self.number = number }
}
let mockEvents = [MockDragEvent(11)] + (0..<12).map { MockDragEvent(Int64(20 + $0)) } + [MockDragEvent(99)]
var numbers = DragEventNumberAllocator(startingAt: 42)
let firstNumbers = numbers.assign(to: mockEvents, read: { $0.number }, write: { $0.number = $1 })!
check(firstNumbers.originalNumbers == [11] + (20...31).map(Int64.init) + [99], "drag captures original event numbers")
check(firstNumbers.number == 42 && firstNumbers.isConsistent && mockEvents.allSatisfy { $0.number == 42 }, "down all dragged events and up share one number")
let secondNumbers = numbers.assign(to: mockEvents, read: { $0.number }, write: { $0.number = $1 })!
check(secondNumbers.number == 43 && secondNumbers.isConsistent, "next drag gets a different number")
let failedNumbers = numbers.assign(to: mockEvents, read: { $0.number }, write: { event, number in
    if event !== mockEvents.last! { event.number = number }
})!
check(!failedNumbers.isConsistent, "mismatched mouse-up readback refuses submission")
var wrappingNumbers = DragEventNumberAllocator(startingAt: Int64(Int32.max))
check(wrappingNumbers.assign(to: [MockDragEvent](), read: { $0.number }, write: { $0.number = $1 }) == nil, "empty event sequence rejected")
let lastNumber = wrappingNumbers.assign(to: mockEvents, read: { $0.number }, write: { $0.number = $1 })!
let wrappedNumber = wrappingNumbers.assign(to: mockEvents, read: { $0.number }, write: { $0.number = $1 })!
check(lastNumber.number == Int64(Int32.max) && wrappedNumber.number == 1 && wrappedNumber.isConsistent, "counter wraps to a valid positive number")
var postedDrag = ShiftFallback(now: 10)
check(postedDrag.take(now: 13, deadline: 14) == .initial, "drag can post near original AX deadline")
let dragDeadline = postedDrag.finishPostedDrag(now: 13.5)
check(dragDeadline == 17.5 && !postedDrag.isPending, "posted drag gets four fresh verification seconds")
postedDrag.scheduleAfterReveal(now: 14)
check(postedDrag.take(now: 16, deadline: dragDeadline) == nil, "fresh verification does not rearm a posted drag")
var revealedDrag = ShiftFallback(now: 10)
_ = revealedDrag.take(now: 12, deadline: 14)
revealedDrag.scheduleAfterReveal(now: 12.5)
check(revealedDrag.take(now: 13.6, deadline: 15.5) == .afterReveal, "existing reveal retry remains available")
let revealedDeadline = revealedDrag.finishPostedDrag(now: 14)
check(revealedDeadline == 18 && !revealedDrag.isPending && revealedDrag.take(now: 17, deadline: revealedDeadline) == nil, "posted reveal retry gets verification only")

#if canImport(CoreGraphics)
// macOS-only check: build real events and exercise the same adapter without
// posting anything. This proves field readback, not WindowServer delivery.
let nativeEvents: [CGEvent] = {
    guard let source = CGEventSource(stateID: .privateState) else { return [] }
    return [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp].compactMap {
        CGEvent(mouseEventSource: source, mouseType: $0,
                mouseCursorPosition: CGPoint(x: 100, y: 100), mouseButton: .left)
    }
}()
if nativeEvents.count == 3 {
    var nativeNumbers = DragEventNumberAllocator(startingAt: 120)
    let nativeAssignment = nativeNumbers.assign(to: nativeEvents,
        read: { $0.getIntegerValueField(.mouseEventNumber) },
        write: { $0.setIntegerValueField(.mouseEventNumber, value: $1) })!
    check(nativeAssignment.isConsistent && nativeAssignment.readBackNumbers == [120, 120, 120],
          "real CGEvent down drag and up retain shared number without posting")
} else {
    print("SKIP: native CGEvent number fixture unavailable (private source or event creation)")
}
#endif

// Simulate the posting boundary without posting real mouse input. Separate
// time spent in CGEventPost from time spent between calls; zero timestamps
// are recorded as observed and never interpreted as delivery confirmation.
final class TraceEvent {
    let id: Int
    var timestamp: UInt64
    init(_ id: Int, _ timestamp: UInt64) { self.id = id; self.timestamp = timestamp }
}
var trace = DragSubmissionTrace()
var clock: TimeInterval = 10
var submitted: [Int] = []
let traceEvents = (0..<14).map { TraceEvent($0, 0) }
for event in traceEvents {
    if event.id != 0 && event.id != 13 { clock += 0.012 }
    trace.submit(event, now: { clock }, timestamp: { $0.timestamp }, post: {
        submitted.append($0.id)
        clock += 0.027
        // Simulate an API that changes the local event object's timestamp.
        if $0.id == 13 { $0.timestamp = 100 }
    })
}
check(submitted == Array(0..<14) && trace.samples.count == 14, "trace submits each event exactly once in order including mouse-up")
check(trace.samples.allSatisfy { $0.beforeTimestamp == 0 }, "trace records zero timestamps without inventing values")
check(trace.samples.dropLast().allSatisfy { $0.afterTimestamp == 0 } && trace.samples.last?.afterTimestamp == 100,
      "trace distinguishes local timestamps before and after submission")
check(trace.callDurationsMs.count == 14 && trace.callDurationsMs.allSatisfy { abs($0 - 27) < 0.001 },
      "trace measures posting overhead separately")
check(trace.interCallGapsMs.count == 13 && trace.interCallGapsMs.dropLast().allSatisfy { abs($0 - 12) < 0.001 },
      "trace measures intentional inter-event gaps")
check(abs(trace.interCallGapsMs.last!) < 0.001, "trace captures immediate release after final drag event")
check(DragSubmissionTrace().interCallGapsMs.isEmpty, "empty submission trace has no gaps")

// Receipt classification is independent of CGEventPost. Unrelated input
// must never be retained, and missing/disabled/overflow evidence is explicit.
func receiptSample(_ type: UInt32, timestamp: UInt64 = 100) -> DragReceiptTrace.Sample {
    .init(type: type, timestamp: timestamp, receivedAt: 1, number: 7,
          x: 10, y: 20, flags: 0, clickState: 1, sourcePID: 42, targetPID: 99)
}
var receipt = DragReceiptTrace(tag: 12345, ownPID: 42)
check(!receipt.completeSequence, "empty receipt is not a complete drag")
receipt.observe(tag: 0, sourcePID: 77) { fatalError("unrelated metadata must not be read") }
receipt.observe(tag: 0, sourcePID: 42) { fatalError("own untagged metadata must not be read") }
check(receipt.untaggedCount == 2 && receipt.ownUntaggedCount == 1 && receipt.samples.isEmpty,
      "unmatched events counted without retaining metadata")
for type in [UInt32(1)] + Array(repeating: UInt32(6), count: 12) + [2] {
    receipt.observe(tag: 12345, sourcePID: 42) { receiptSample(type) }
}
check(receipt.completeSequence && receipt.samples.count == 14, "tagged down drag up sequence observed")
check(!receipt.authenticatedCompleteSequence, "unmatched input disqualifies a complete shape")
let exactReceiptTypes = [UInt32(1)] + Array(repeating: UInt32(6), count: 12) + [UInt32(2)]
func makeAuthenticatedReceipt(tag: Int64 = 17, ownPID: Int64 = 42,
                              types: [UInt32] = exactReceiptTypes,
                              foreignIndex: Int? = nil) -> DragReceiptTrace {
    var trace = DragReceiptTrace(tag: tag, ownPID: ownPID)
    for (index, type) in types.enumerated() {
        let sourcePID: Int64 = index == foreignIndex ? 77 : ownPID
        trace.observe(tag: tag, sourcePID: sourcePID) {
            .init(type: type, timestamp: UInt64(index), receivedAt: Double(index),
                  number: 7, x: 10, y: 20, flags: 0, clickState: 1,
                  sourcePID: sourcePID, targetPID: 99)
        }
    }
    return trace
}
var authenticated = makeAuthenticatedReceipt()
check(authenticated.authenticatedCompleteSequence, "clean exact 14-event source-authenticated sequence")
check(!makeAuthenticatedReceipt(types: [1, 2]).authenticatedCompleteSequence, "partial receipt cannot authorize restoration")
check(!makeAuthenticatedReceipt(types: exactReceiptTypes + [2]).authenticatedCompleteSequence, "duplicate release cannot authorize restoration")
check(!makeAuthenticatedReceipt(types: [2] + Array(exactReceiptTypes.dropFirst())).authenticatedCompleteSequence, "wrong receipt order cannot authorize restoration")
let wrongSourceReceipt = makeAuthenticatedReceipt(foreignIndex: 5)
check(!wrongSourceReceipt.completeSequence && !wrongSourceReceipt.authenticatedCompleteSequence &&
      wrongSourceReceipt.untaggedCount == 1 && wrongSourceReceipt.samples.count == 13,
      "matching tag from foreign PID counted without retaining metadata")
var foreignPayload = DragReceiptTrace(tag: 17, ownPID: 42)
foreignPayload.observe(tag: 17, sourcePID: 77) { fatalError("foreign-source payload must not be read") }
check(foreignPayload.samples.isEmpty && foreignPayload.untaggedCount == 1,
      "foreign source is rejected before payload capture")
check(!makeAuthenticatedReceipt(tag: 0).authenticatedCompleteSequence, "zero tag refused")
check(!makeAuthenticatedReceipt(ownPID: 0).authenticatedCompleteSequence, "zero source PID refused")
authenticated.noteDisabled()
check(!authenticated.authenticatedCompleteSequence, "disabled observer refuses restoration")
var overflowAuthenticated = makeAuthenticatedReceipt()
for _ in 0..<65 { overflowAuthenticated.observe(tag: 17, sourcePID: 42) { receiptSample(6) } }
check(!overflowAuthenticated.authenticatedCompleteSequence && overflowAuthenticated.overflow > 0, "overflow refuses restoration")
 
// Same clock domain for observed callbacks and local call boundaries.
// Use the simulated trace above; never post real events.
func temporalReceipts(times: [TimeInterval]) -> DragReceiptTrace {
    var receipt = DragReceiptTrace(tag: 17, ownPID: 42)
    for (index, time) in times.enumerated() {
        receipt.observe(tag: 17, sourcePID: 42) {
            .init(type: exactReceiptTypes[index], timestamp: UInt64(index), receivedAt: time,
                  number: 7, x: Double(index), y: 20, flags: 0, clickState: 1,
                  sourcePID: 42, targetPID: 99)
        }
    }
    return receipt
}
let callbackTimes = trace.samples.map { $0.beforeUptime }
let drainEnd = trace.samples.last!.afterUptime + 0.25
let timingReceipt = temporalReceipts(times: callbackTimes)
check(timingReceipt.temporallyConsistent(with: trace, drainDuration: 0.25, closedAt: drainEnd),
      "receipt at call start is allowed before post returns")
check(!timingReceipt.temporallyConsistent(with: trace, drainDuration: 0.25, closedAt: drainEnd - 0.001),
      "premature drain close refused")
var earlyTimes = callbackTimes
earlyTimes[5] -= 0.001
check(!temporalReceipts(times: earlyTimes).temporallyConsistent(with: trace, drainDuration: 0.25, closedAt: drainEnd),
      "receipt before corresponding submission refused")
var lateTimes = callbackTimes
lateTimes[13] = drainEnd
check(!temporalReceipts(times: lateTimes).temporallyConsistent(with: trace, drainDuration: 0.25, closedAt: drainEnd + 1),
      "receipt at drain deadline refused despite delayed close")
lateTimes[13] = drainEnd - 0.001
check(temporalReceipts(times: lateTimes).temporallyConsistent(with: trace, drainDuration: 0.25, closedAt: drainEnd + 1),
      "receipt within drain allowed")
var reversedTimes = callbackTimes
reversedTimes[5] = callbackTimes[6] + 0.001
check(!temporalReceipts(times: reversedTimes).temporallyConsistent(with: trace, drainDuration: 0.25, closedAt: drainEnd),
      "nonmonotonic receipt clock refused")
var invalidTimes = callbackTimes
invalidTimes[4] = .nan
check(!temporalReceipts(times: invalidTimes).temporallyConsistent(with: trace, drainDuration: 0.25, closedAt: drainEnd),
      "nonfinite receipt clock refused")
check(!timingReceipt.temporallyConsistent(with: DragSubmissionTrace(), drainDuration: 0.25, closedAt: drainEnd),
      "missing submission attempts refused")
check(!timingReceipt.temporallyConsistent(with: trace, drainDuration: .nan, closedAt: drainEnd),
      "invalid drain duration refused")
check(!timingReceipt.temporallyConsistent(with: trace, drainDuration: 0.25, closedAt: .infinity),
      "invalid close clock refused")

// The simulated path contains separated points for the twelve identical
// drag event types, with the final drag and release at the same location.
func spatialSubmission(points: [Double], capture: Bool = true,
                       wrongTypeIndex: Int? = nil) -> DragSubmissionTrace {
    var result = DragSubmissionTrace()
    for index in points.indices {
        let capturePayload: ((Int) -> DragSubmissionTrace.Payload)? = capture ? { i in
            .init(type: i == wrongTypeIndex ? 1 : exactReceiptTypes[i], x: points[i], y: 20)
        } : nil
        result.submit(index, now: { Double(index + 1) }, timestamp: { _ in 0 },
                      payload: capturePayload, post: { _ in })
    }
    return result
}
func spatialReceipts(points: [Double], y: Double = 20) -> DragReceiptTrace {
    var result = DragReceiptTrace(tag: 17, ownPID: 42)
    for index in points.indices {
        result.observe(tag: 17, sourcePID: 42) {
            .init(type: exactReceiptTypes[index], timestamp: UInt64(index), receivedAt: Double(index + 1),
                  number: 7, x: points[index], y: y, flags: 0, clickState: 1, sourcePID: 42, targetPID: 99)
        }
    }
    return result
}
let pathPoints = (0...12).map { Double($0) * 8 } + [96]
let spatialPosts = spatialSubmission(points: pathPoints)
let spatialExact = spatialReceipts(points: pathPoints)
check(spatialExact.spatiallyConsistent(with: spatialPosts, tolerance: 2),
      "exact submitted path correlates")
check(spatialReceipts(points: pathPoints.map { $0 + 2 }, y: 18).spatiallyConsistent(with: spatialPosts, tolerance: 2),
      "inclusive coordinate tolerance on both axes")
var repeatedPoint = pathPoints
repeatedPoint[6] = repeatedPoint[5]
let repeatedPointReceipt = spatialReceipts(points: repeatedPoint)
check(repeatedPointReceipt.authenticatedCompleteSequence &&
      !repeatedPointReceipt.spatiallyConsistent(with: spatialPosts, tolerance: 2),
      "duplicate intermediate coordinate cannot replace missing point")
var swappedPoints = pathPoints
swappedPoints.swapAt(5, 6)
check(!spatialReceipts(points: swappedPoints).spatiallyConsistent(with: spatialPosts, tolerance: 2),
      "swapped same-type drag points refused")
var outsidePoint = pathPoints
outsidePoint[6] += 2.001
check(!spatialReceipts(points: outsidePoint).spatiallyConsistent(with: spatialPosts, tolerance: 2),
      "out-of-tolerance point refused")
var overlappingPoints = pathPoints
overlappingPoints[6] = overlappingPoints[5] + 4
check(!spatialReceipts(points: overlappingPoints).spatiallyConsistent(with: spatialSubmission(points: overlappingPoints), tolerance: 2),
      "touching same-type tolerance boxes refused even when exact")
check(!spatialExact.spatiallyConsistent(with: spatialSubmission(points: pathPoints, capture: false), tolerance: 2),
      "missing submitted payload refused")
check(!spatialExact.spatiallyConsistent(with: spatialSubmission(points: pathPoints, wrongTypeIndex: 5), tolerance: 2),
      "submitted type mismatch refused")
var invalidPoint = pathPoints
invalidPoint[5] = .nan
check(!spatialReceipts(points: invalidPoint).spatiallyConsistent(with: spatialPosts, tolerance: 2) &&
      !spatialExact.spatiallyConsistent(with: spatialSubmission(points: invalidPoint), tolerance: 2),
      "nonfinite receipt or submission coordinates refused")
check(!spatialExact.spatiallyConsistent(with: spatialPosts, tolerance: .infinity) &&
      !spatialExact.spatiallyConsistent(with: spatialPosts, tolerance: -1),
      "invalid coordinate tolerance refused")

// Pre-admission gate: validate the actual prepared path before any posting.
func preparedPayloads(_ points: [Double], y: Double = 20) -> [DragSubmissionTrace.Payload] {
    points.enumerated().map { .init(type: exactReceiptTypes[$0.offset], x: $0.element, y: y) }
}
// Transaction-bound receipt evidence does not authorize another recovery.
let receiptTransaction = UUID()
let receiptAuthorization = DragReceiptAuthorization(transactionID: receiptTransaction, inputBoundary: 10)
check(receiptAuthorization.boundary(for: receiptTransaction, postedAt: 11) == 10,
      "RG07 matching transaction retains earlier input boundary")
check(receiptAuthorization.boundary(for: receiptTransaction, postedAt: 10) == 10,
      "RG07 equal boundary valid")
check(receiptAuthorization.boundary(for: UUID(), postedAt: 11) == nil,
      "RG07 different transaction refused")
check(receiptAuthorization.boundary(for: nil, postedAt: 11) == nil,
      "RG07 missing transaction refused")
check(receiptAuthorization.boundary(for: receiptTransaction, postedAt: 9) == nil,
      "RG07 posted time preceding boundary refused")
check(receiptAuthorization.boundary(for: receiptTransaction, postedAt: .nan) == nil,
      "RG07 nonfinite posted time refused")
check(DragReceiptAuthorization(transactionID: receiptTransaction, inputBoundary: -.infinity)
    .boundary(for: receiptTransaction, postedAt: 11) == nil,
      "RG07 nonfinite boundary refused")
check(DragReceiptAuthorization(transactionID: receiptTransaction, inputBoundary: -1)
    .boundary(for: receiptTransaction, postedAt: 11) == nil,
      "RG07 negative boundary refused")
let preparedPlan = preparedPayloads(pathPoints)
check(PreparedDragPathPolicy.admits(planned: preparedPlan, actual: preparedPlan),
      "RG06 exact prepared path admissible")
var intermediateRounding = pathPoints
intermediateRounding[5] += 1
check(PreparedDragPathPolicy.admits(planned: preparedPlan, actual: preparedPayloads(intermediateRounding)),
      "RG06 bounded intermediate normalization admissible")
intermediateRounding[5] += 0.001
check(!PreparedDragPathPolicy.admits(planned: preparedPlan, actual: preparedPayloads(intermediateRounding)),
      "RG06 excessive intermediate normalization refused")
var movedPress = pathPoints
movedPress[0] += 0.01
check(!PreparedDragPathPolicy.admits(planned: preparedPlan, actual: preparedPayloads(movedPress)),
      "RG06 changed exact press coordinate refused")
var movedRelease = pathPoints
movedRelease[13] += 0.01
check(!PreparedDragPathPolicy.admits(planned: preparedPlan, actual: preparedPayloads(movedRelease)),
      "RG06 changed exact release coordinate refused")
var movedLastDrag = pathPoints
movedLastDrag[12] -= 0.5
check(!PreparedDragPathPolicy.admits(planned: preparedPlan, actual: preparedPayloads(movedLastDrag)),
      "RG06 final drag and release mismatch refused")
check(!PreparedDragPathPolicy.admits(planned: preparedPlan, actual: preparedPayloads(repeatedPoint)),
      "RG06 duplicate prepared intermediate point refused")
check(!PreparedDragPathPolicy.admits(planned: preparedPlan, actual: preparedPayloads(invalidPoint)),
      "RG06 nonfinite prepared coordinate refused")
check(!PreparedDragPathPolicy.admits(planned: preparedPlan, actual: Array(preparedPlan.dropLast())),
      "RG06 incomplete prepared sequence refused")
var wrongPreparedType = preparedPlan
wrongPreparedType[5] = .init(type: 2, x: pathPoints[5], y: 20)
check(!PreparedDragPathPolicy.admits(planned: preparedPlan, actual: wrongPreparedType),
      "RG06 wrong prepared event type refused")
let shortPath = preparedPayloads((0...12).map { Double($0) * 6 } + [72])
check(!PreparedDragPathPolicy.admits(planned: shortPath, actual: shortPath),
      "RG06 insufficient horizontal displacement refused")
check(!PreparedDragPathPolicy.admits(planned: preparedPayloads(overlappingPoints), actual: preparedPayloads(overlappingPoints)),
      "RG06 ambiguous planned path refused")
var duplicateUpReceipt = DragReceiptTrace(tag: 54321, ownPID: 42)
let duplicateUpSequence = [UInt32(1)] + Array(repeating: UInt32(6), count: 12) + [UInt32(2), UInt32(2)]
for (index, type) in duplicateUpSequence.enumerated() {
    duplicateUpReceipt.observe(tag: 54321, sourcePID: 42) {
        DragReceiptTrace.Sample(type: type, timestamp: type == 2 ? 500 : UInt64(index),
                                receivedAt: Double(index), number: 7,
                                x: type == 2 ? 99 : Double(index), y: 20,
                                flags: 0, clickState: 1, sourcePID: 42, targetPID: 99)
    }
}
check(duplicateUpReceipt.sequenceStatus == .duplicateMouseUp &&
      !duplicateUpReceipt.completeSequence && duplicateUpReceipt.mouseUpCount == 2 &&
      duplicateUpReceipt.extraMouseUpCount == 1,
      "one extra tagged mouse-up is classified separately and never called a complete drag")
check(duplicateUpReceipt.adjacentExactDuplicateCount == 1,
      "receipt diagnostics identify an exact adjacent duplicate payload independent of receipt timing")
var activityReceipt = DragReceiptTrace(tag: 7, ownPID: 42)
activityReceipt.noteUnmatchedInput(sourcePID: 42)
check(activityReceipt.untaggedCount == 1 && activityReceipt.ownUntaggedCount == 1 &&
      activityReceipt.samples.isEmpty,
      "non-left-mouse input is counted without retaining event metadata")
check(receipt.samples.allSatisfy { $0.timestamp == 100 && $0.number == 7 }, "receipt retains actual tagged timestamp and number")
receipt.noteDisabled()
check(!receipt.completeSequence && receipt.disabledCount == 1, "disabled tap invalidates complete sequence")
var partialReceipt = DragReceiptTrace(tag: 5, ownPID: 42)
partialReceipt.observe(tag: 5, sourcePID: 42) { receiptSample(1) }
partialReceipt.observe(tag: 5, sourcePID: 42) { receiptSample(2) }
check(!partialReceipt.completeSequence, "missing drag samples do not count as complete")
for _ in 0..<70 { partialReceipt.observe(tag: 5, sourcePID: 42) { receiptSample(6) } }
check(partialReceipt.samples.count == 64 && partialReceipt.overflow == 8 && !partialReceipt.completeSequence,
      "receipt storage is bounded")
#if canImport(CoreGraphics)
if nativeEvents.count == 3 {
    for event in nativeEvents { event.setIntegerValueField(.eventSourceUserData, value: 12345) }
    check(nativeEvents.allSatisfy { $0.getIntegerValueField(.eventSourceUserData) == 12345 },
          "native CGEvent correlation tag round trips without posting")
} else {
    print("SKIP: native CGEvent correlation fixture unavailable")
}
#endif
