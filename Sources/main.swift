import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Darwin
import MachO

#if !STAGEGUARD_BUILD_PROVENANCE
private let stageGuardBuildRevision = "unknown"
private let stageGuardBuildRevisionSource = "unlabelled"
private let stageGuardBuildSourceSHA256 = "unknown"
#endif

enum Mode: String, CaseIterable {
    case paused, observe, stageEvidenceDiagnostic, preserve, preserveWithShiftClick, preserveWithDrag, preserveWithStripEvidence, dragDiagnostic, dragInterruptionTest, dragWitnessOnly

    var usesGesture: Bool {
        self == .preserveWithShiftClick || usesDrag
    }
    var usesDrag: Bool { self == .preserveWithDrag || self == .preserveWithStripEvidence || isDragDiagnostic }
    var isDragDiagnostic: Bool { self == .dragDiagnostic || self == .dragInterruptionTest || self == .dragWitnessOnly }
    var diagnosticTiming: DiagnosticDragTiming { (self == .dragInterruptionTest || self == .dragWitnessOnly) ? .interruptionTest : .standard }
    var recoveryStrategy: RecoveryStrategy { isDragDiagnostic ? .dragDiagnostic : .accessibilityFirst }
    var preserves: Bool { self == .preserve || usesGesture }
    var gestureName: String { usesDrag ? "Drag" : "Shift-click" }
}

final class Log {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/StageGuard.log")
    func write(_ message: String) {
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(message)\n"
        NSLog("%@", message)
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if !FileManager.default.fileExists(atPath: url.path) {
                try Data().write(to: url)
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(line.utf8))
        } catch { NSLog("StageGuard log: %@", String(describing: error)) }
    }
}

// Original capture and observer generation are immutable throughout a
// residual chain. No fresh context or observer may authorize continuation.
struct ResidualAXChain {
    let original: DragRestorationContext
    let started: Snapshot
    let observation: AXObservationIdentity
    var inputBoundary: TimeInterval { observation.inputBoundary }
    let generation: UInt64
    var verified: Set<WindowID>
}

// This holds only pre-mutation evidence. The baseline and AX observer
// remain live until a stable candidate is handed to the existing request path.
struct PendingEmptyStripTransition {
    var policy: EmptyStripTransitionHold
    let anchorOwners: [WindowID: Int32]
    let observation: AXObservationIdentity?
    let generation: UInt64
}

struct StageEvidenceCheckpoint {
    let snapshot: Snapshot
    let sample: StageContinuityEvidenceSample
    let readingKey: StageEvidenceReadingKey
    let coherent: Bool
}

struct Transaction {
    let id = UUID()
    let previous: Snapshot
    let pending: Set<WindowID>
    let started: Snapshot
    var deadline: TimeInterval
    var foreground: ForegroundGate?
    var fallback: ShiftFallback?
    var fallbackReason: String
    var revealedAt: TimeInterval?
    var attempted = Set<Set<WindowID>>()
    var previousReading: Reading? = nil
    var dragRestoration: DragRestorationContext? = nil
    var dragPostedAt: TimeInterval? = nil
    var axAcceptedAt: TimeInterval? = nil
    var axObservationRetired = false
    var diagnosticObservation = false
    var interruptionArmedAt: TimeInterval? = nil
    var nextPendingLogAt: TimeInterval = 0
    var residual: ResidualAXChain? = nil
    var axObservationIdentity: AXObservationIdentity? = nil
    var stripEvidence: StripEvidenceCapture? = nil
}

final class Engine {
    private let queue = DispatchQueue(label: "local.stageguard.engine", qos: .utility)
    private let mac = MacStage()
    private let stageManagerLogProbe = StageManagerLogProbe()
    private let cancellation = RecoverySessionPolicy(pid: ProcessInfo.processInfo.processIdentifier,
        revision: stageGuardBuildRevision, generation: 0,
        modes: Set(Mode.allCases.filter { $0.preserves }.map { $0.rawValue }))
    private lazy var approvalProvider = RecoveryApprovalProvider(policy: cancellation)
    private var appliedGeneration: UInt64 = 0
    private var dragSession = DragDiagnosticSession()
    private let statusSelection = CancellationGeneration()
    private var appliedStatusSelection: UInt64 = 0
    private var reportRevision: UInt64 = 0
    private var controlProbeStopped = true
    let log = Log()
    private var timer: DispatchSourceTimer?
    private var mode: Mode = .paused
    private var stabilizer = Stabilizer()
    private var stripAvailability = StripAvailabilityGuard()
    private var baseline: Snapshot?
    private var baselineReading: Reading?
    private var transaction: Transaction? {
        didSet {
            if oldValue?.id != transaction?.id { mac.clearDragReceiptAuthorization() }
        }
    }
    private var emptyStripTransition: PendingEmptyStripTransition?
    private var stageEvidenceBaseline: StageEvidenceCheckpoint?
    private var stageEvidenceSettle = StageEvidenceSettleGate()
    private var lastStatus = ""
    private var lastAXTrust: Bool?
    private var cooldownUntil: TimeInterval = 0
    var onStatus: ((String) -> Void)?
    var onForcedPause: (() -> Void)?
    var onRecoveryCommitted: ((Mode) -> Void)?

    init() {
        cancellation.setExpiryHandler { [weak self] notice in
            guard let self else { return }
            self.queue.async { [weak self] in
                guard let self,
                      self.appliedGeneration == notice.expiredGeneration,
                      self.cancellation.permits(notice.cancelledGeneration) else { return }
                self.timer?.cancel(); self.timer = nil
                self.appliedGeneration = notice.cancelledGeneration
                self.mode = .paused
                self.reset()
                self.dragSession.select(generation: nil)
                self.controlProbeStopped = self.stopStageEvidenceProbe(reason: "sessionExpired")
                self.report("Paused — recovery session expired")
                self.notifyForcedPause()
            }
        }
    }

    private func report(_ status: String) {
        reportRevision &+= 1
        guard status != lastStatus else { return }
        lastStatus = status
        log.write(status)
        let selection = appliedStatusSelection
        DispatchQueue.main.async { [weak self] in
            guard let self, self.statusSelection.permits(selection) else { return }
            self.onStatus?(status)
        }
    }

    // Keep the diagnostic menu selection visible, but remove its authorization
    // and stop polling. Only an explicit selection starts another session.
    private func finishDragSession(_ detail: String) {
        guard mode == .dragDiagnostic, dragSession.phase == .terminal else { return }
        timer?.cancel(); timer = nil
        reset()
        log.write("Drag diagnostic session terminal session=\(String(describing: dragSession.generation)) reason=\(detail) rearm=explicit")
        report("Drag diagnostic session ended — \(detail); reselect to arm")
    }

    private func reset() {
        // A safety reset ends a standard diagnostic, even before submission.
        // The explicit mode-selection path grants a fresh session separately.
        dragSession.terminate()
        mac.endAXObservation()
        baseline = nil
        baselineReading = nil
        stabilizer.reset()
        stripAvailability.reset()
        emptyStripTransition = nil
        stageEvidenceBaseline = nil
        stageEvidenceSettle.reset()
        transaction = nil
    }

    private func captureStageEvidence(_ reading: Reading, phase: String,
                                      additional: Set<WindowID> = []) -> StageEvidenceCheckpoint {
        let ids = StageEvidencePolicy.allTrackedIDs(reading.snapshot, additional: additional)
        let represented = Set(StageEvidencePolicy.allTrackedIDs(reading.snapshot))
        let key = reading.stageEvidenceKey
        log.write("Stage evidence ordered phase=\(phase) axTraversalGroups=\(key.orderedGroups) " +
                  "cgFrontToBack=\(key.frontToBack) \(reading.diagnostics) stageGroupContinuity=unproven authorizationUse=none")
        let foregroundMatches = mac.inspectForegroundEvidence(reading, phase: phase, log: log.write)
        let sample = mac.captureStageContinuityEvidence(ids: ids, represented: represented,
            exposedGroups: reading.snapshot.groups, expectedSpace: reading.snapshot.space,
            phase: phase, log: log.write)
        // Space brackets alone cannot detect stage switches within one Space.
        // Re-read the actionable state after capture. This is not atomic and
        // cannot exclude a change-and-return between observations.
        let reread = mac.canContinue() ? mac.read() : nil
        let matches = reread?.stageEvidenceKey == key
        let coherent = matches && foregroundMatches && sample.bracketMatches && mac.canContinue()
        log.write("Stage evidence checkpoint phase=\(phase) readingBracketMatches=\(matches) " +
                  "skyLightBracketMatches=\(sample.bracketMatches) foregroundBracketMatches=\(foregroundMatches) coherent=\(coherent) " +
                  "settledHeuristic=true atomic=false stageGroupContinuity=unproven authorizationUse=none")
        return StageEvidenceCheckpoint(snapshot: reading.snapshot, sample: sample,
            readingKey: key, coherent: coherent)
    }

    private func logStageEvidenceComparison(before: StageEvidenceCheckpoint,
                                            after: StageEvidenceCheckpoint,
                                            ids: [WindowID]) {
        for id in ids {
            let old = before.sample.windows[id]
            let new = after.sample.windows[id]
            let comparison = StageEvidencePolicy.compare(old?.spaces, new?.spaces)
            log.write("Stage evidence comparison id=\(id) " +
                "beforeSpaces=\(old?.spaces.diagnostic ?? "unavailable:noBaseline") " +
                "afterSpaces=\(new?.spaces.diagnostic ?? "unavailable:noSample") " +
                "spaceComparison=\(comparison.rawValue) " +
                "beforeOrder=\(old?.order.diagnostic ?? "unavailable:noBaseline") " +
                "afterOrder=\(new?.order.diagnostic ?? "unavailable:noSample") " +
                "beforeActiveSpace=\(String(describing: before.sample.activeSpaceAfter)) " +
                "afterActiveSpace=\(String(describing: after.sample.activeSpaceAfter)) " +
                "beforeBracket=\(before.sample.bracketMatches) afterBracket=\(after.sample.bracketMatches) " +
                "stageGroupContinuity=unproven")
        }
        if let anchor = after.snapshot.visible.sorted().first {
            for id in ids where id != anchor {
                let relation = StageEvidencePolicy.relation(after.sample.windows[id]?.spaces,
                                                            after.sample.windows[anchor]?.spaces)
                log.write("Stage evidence Space relation anchor=\(anchor) id=\(id) relation=\(relation.rawValue) " +
                          "stageGroupContinuity=unproven")
            }
        }
        log.write("Stage evidence comparison complete ids=\(ids) " +
            "beforeSpace=\(before.snapshot.space) afterSpace=\(after.snapshot.space) " +
            "beforeBracket=\(before.sample.bracketMatches) afterBracket=\(after.sample.bracketMatches) " +
            "stageGroupContinuity=unproven authorizationUse=none")
    }

    private func logOutcome(_ tx: Transaction, reading: Reading, reason: String) {
        let expected = tx.previous.visible.union(tx.residual?.started.visible ?? tx.started.visible)
        let outcome = MergeOutcome(expected: expected, current: reading.snapshot)
        log.write("Merge outcome reason=\(reason) expected=\(expected.sorted()) missing=\(outcome.missing.sorted()) unexpected=\(outcome.unexpected.sorted()) stillInStrip=\(outcome.stillInStrip.sorted()) blockedGroups=\(outcome.blockedGroups.map { $0.sorted() }) \(reading.diagnostics)")
    }

    // Keep all diagnostic file writes on the same serial queue as the engine.
    // Neither preflight call requests authorization or posts input.
    func diagnosePermissions(reason: String, promptResult: Bool? = nil) {
        queue.async { [weak self] in
            self?.writePermissionDiagnostics(reason: reason, axTrusted: AXIsProcessTrusted(),
                                             promptResult: promptResult)
        }
    }

    private func writePermissionDiagnostics(reason: String, axTrusted: Bool, promptResult: Bool? = nil) {
        let bundle = Bundle.main
        let process = ProcessInfo.processInfo
        let quote: (String) -> String = { String(reflecting: $0) }
        let prompt = promptResult.map { " promptReturned=\($0)" } ?? ""
        lastAXTrust = axTrusted
        log.write("permission reason=\(reason) pid=\(process.processIdentifier) " +
                  "bundleID=\(quote(bundle.bundleIdentifier ?? "unknown")) " +
                  "bundlePath=\(quote(bundle.bundleURL.path)) " +
                  "executablePath=\(quote(bundle.executableURL?.path ?? "unknown")) " +
                  "os=\(quote(process.operatingSystemVersionString)) " +
                  "buildRevision=\(stageGuardBuildRevision) revisionSource=\(stageGuardBuildRevisionSource) " +
                  "buildSourceSHA256=\(stageGuardBuildSourceSHA256) " +
                  "axTrusted=\(axTrusted) postEvent=\(CGPreflightPostEventAccess()) listenEvent=\(CGPreflightListenEventAccess())" + prompt)
    }

    // All probe lifecycle operations run on the engine queue. Each start
    // binds callbacks to one cancellation generation.
    @discardableResult
    private func stopStageEvidenceProbe(reason: String) -> Bool {
        let result = stageManagerLogProbe.stop()
        if result.status != "notRunning" {
            log.write("Stage evidence UnifiedLog cleanup reason=\(reason) status=\(result.status)")
        }
        return result.confirmed
    }

    private func startStageEvidenceProbe(generation: UInt64, reason: String) {
        guard mode == .stageEvidenceDiagnostic, cancellation.permits(generation) else { return }
        let probeStatus = stageManagerLogProbe.start(onEvent: { [weak self] event in
            self?.queue.async {
                guard let self, self.mode == .stageEvidenceDiagnostic,
                      self.appliedGeneration == generation,
                      self.cancellation.permits(generation) else { return }
                self.log.write("Stage evidence UnifiedLog timestamp=\(event.timestamp) " +
                    "processID=\(String(describing: event.processID)) category=\(String(describing: event.category)) " +
                    "payloadRedacted=\(event.payloadRedacted) marker=StageWindowsDidChange " +
                    "stageGroupContinuity=unproven")
            }
        }, onStatus: { [weak self] status in
            self?.queue.async {
                guard let self, self.mode == .stageEvidenceDiagnostic,
                      self.appliedGeneration == generation,
                      self.cancellation.permits(generation) else { return }
                self.log.write("Stage evidence UnifiedLog status=\(status) generation=\(generation)")
            }
        })
        log.write("Stage evidence UnifiedLog status=\(probeStatus) generation=\(generation) reason=\(reason) " +
            "subsystem=com.apple.windowmanagement predicate=StageWindowsDidChange privateDataRequested=false")
    }

    private func pauseForAccountingFault() {
        let state = cancellation.controlState()
        guard state.accountingFault else { return }
        timer?.cancel(); timer = nil
        appliedGeneration = state.generation
        mode = .paused
        reset()
        dragSession.select(generation: nil)
        controlProbeStopped = stopStageEvidenceProbe(reason: "accountingFault")
        report("Paused — native mutation accounting fault; restart required")
        notifyForcedPause()
    }

    private func notifyForcedPause() {
        let selection = appliedStatusSelection
        DispatchQueue.main.async { [weak self] in
            guard let self, self.statusSelection.permits(selection) else { return }
            self.onForcedPause?()
        }
    }

    func setMode(_ requested: Mode) {
        dispatchPrecondition(condition: .onQueue(.main))
        let selection = statusSelection.cancel()
        let generation = cancellation.cancel()
        approvalProvider.cancel()
        queue.async { [weak self] in
            guard let self, self.statusSelection.permits(selection) else { return }
            self.timer?.cancel(); self.timer = nil
            self.appliedGeneration = generation
            self.appliedStatusSelection = selection
            if self.cancellation.controlState().accountingFault {
                self.pauseForAccountingFault()
                return
            }
            // Prepare a quiescent paused engine before requesting authentication.
            let value: Mode = requested.preserves ? .paused : requested
            self.mode = value; self.reset(); self.cooldownUntil = 0
            self.dragSession.select(generation: value == .dragDiagnostic ? generation : nil)
            self.lastStatus = ""
            self.controlProbeStopped = self.stopStageEvidenceProbe(reason: "modeChange")
            if value == .stageEvidenceDiagnostic {
                self.startStageEvidenceProbe(generation: generation, reason: "modeChange")
            }
            self.log.write("mode=\(value.rawValue)")
            if value == .paused {
                if requested.preserves && self.controlProbeStopped {
                    self.report("Paused — awaiting recovery authentication")
                    DispatchQueue.main.async { [weak self] in
                        guard let self, self.statusSelection.permits(selection),
                              self.cancellation.permits(generation) else { return }
                        self.approvalProvider.begin(mode: requested.rawValue, generation: generation) { [weak self] request in
                            self?.finishRecoverySelection(requested, request: request,
                                                          generation: generation, selection: selection)
                        }
                    }
                } else {
                    self.report(requested.preserves ? "Paused — diagnostic cleanup unconfirmed" : "Paused — native behavior")
                    self.notifyForcedPause()
                }
                return
            }
            self.startPolling()
        }
    }

    private func startPolling() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(450), leeway: .milliseconds(100))
        timer.setEventHandler { [weak self] in self?.tick() }
        self.timer = timer; timer.resume()
    }

    // The OS callback carries a one-use request, not authority to select a mode.
    // Only this engine-queue path commits the approved session and starts polling.
    private func finishRecoverySelection(_ requested: Mode, request: RecoverySessionPolicy.Request?,
                                         generation: UInt64, selection: UInt64) {
        queue.async { [weak self] in
            guard let self, self.statusSelection.permits(selection),
                  self.appliedStatusSelection == selection, self.appliedGeneration == generation,
                  self.mode == .paused, self.timer == nil, self.controlProbeStopped,
                  self.transaction == nil, self.emptyStripTransition == nil else { return }
            guard let request, requested.preserves, request.mode == requested.rawValue,
                  request.generation == generation,
                  case .committed(let committed) = self.cancellation.activate(request, lifetime: 300),
                  let ack = self.cancellation.acknowledgment(for: request.id),
                  ack.committedGeneration == committed else {
                self.report("Paused — recovery authorization denied, unavailable or expired")
                self.notifyForcedPause()
                return
            }
            self.appliedGeneration = committed
            self.mode = requested
            self.dragSession.select(generation: requested == .dragDiagnostic ? committed : nil)
            if requested == .dragDiagnostic {
                self.log.write("Drag diagnostic session selected session=\(committed) phase=awaitingBaseline")
            }
            self.startPolling()
            let state = self.cancellation.controlState()
            guard self.statusSelection.permits(selection), state.generation == committed,
                  state.activeSession == ack, !state.accountingFault, !state.operationInFlight else {
                // A newer selection, invalidation or expiry owns the transition.
                // No tick may mutate under this cancelled generation.
                self.timer?.cancel(); self.timer = nil
                self.mode = .paused
                self.reset()
                return
            }
            self.log.write("Recovery activation committed request=\(request.id.uuidString) " +
                "pid=\(request.pid) revision=\(request.revision) mode=\(requested.rawValue) " +
                "generation=\(committed) sessionDeadlineUptime=\(ack.sessionDeadline) " +
                "timerActive=true pending=false probeStopped=true")
            self.report("Recovery authorized — \(requested.rawValue)")
            DispatchQueue.main.async { [weak self] in
                guard let self, self.statusSelection.permits(selection),
                      self.cancellation.controlState().activeSession == ack else { return }
                self.onRecoveryCommitted?(requested)
            }
        }
    }

    // A reply is a snapshot taken on the engine queue after the requested
    // selection, not merely a receipt by the menu or notification handler.
    func testControlSnapshot(_ request: TestControlRequest,
                             completion: @escaping ([String: String]) -> Void) {
        queue.async { [weak self] in
            guard let self, ProcessInfo.processInfo.systemUptime < request.deadline else { return }
            let selection = self.appliedStatusSelection
            let generation = self.appliedGeneration
            let policyState = self.cancellation.controlState()
            guard self.statusSelection.permits(selection),
                  policyState.generation == generation else { return }
            let mode = self.mode
            let timerActive = self.timer != nil
            let pending = self.transaction != nil || self.emptyStripTransition != nil
            let baselineReady = self.baseline != nil
            let probeStopped = self.controlProbeStopped && mode != .stageEvidenceDiagnostic
            let ok: Bool
            switch request.command {
            case .status: ok = true
            case .observe: ok = mode == .observe && timerActive && !pending && probeStopped &&
                    !policyState.accountingFault && !policyState.operationInFlight
            case .pause: ok = mode == .paused && !timerActive && !pending && probeStopped &&
                    !policyState.operationInFlight && !policyState.approvalPending && policyState.activeSession == nil
            }
            let fields = [
                "request": request.id.uuidString, "command": request.command.rawValue,
                "pid": String(ProcessInfo.processInfo.processIdentifier),
                "revision": stageGuardBuildRevision, "result": ok ? "ok" : "unconfirmed",
                "mode": mode.rawValue, "generation": String(generation),
                "baselineReady": String(baselineReady), "timerActive": String(timerActive),
                "pending": String(pending), "probeStopped": String(probeStopped),
                "accountingFault": String(policyState.accountingFault),
                "operationInFlight": String(policyState.operationInFlight),
                "approvalPending": String(policyState.approvalPending),
                "sessionRequest": policyState.activeSession?.request.id.uuidString ?? "none",
                "sessionDeadlineUptime": policyState.activeSession.map { String($0.sessionDeadline) } ?? "none"
            ]
            self.log.write("Test control snapshot request=\(request.id.uuidString) command=\(request.command.rawValue) " +
                           "result=\(fields["result"]!) mode=\(mode.rawValue) generation=\(generation) " +
                           "baselineReady=\(baselineReady) timerActive=\(timerActive) pending=\(pending) probeStopped=\(probeStopped) " +
                           "accountingFault=\(policyState.accountingFault) operationInFlight=\(policyState.operationInFlight)")
            DispatchQueue.main.async { [weak self] in
                guard let self, self.statusSelection.permits(selection),
                      self.cancellation.controlState() == policyState,
                      ProcessInfo.processInfo.systemUptime < request.deadline else { return }
                completion(fields)
            }
        }
    }

    // Space switches, sleep/wake and display changes invalidate the old baseline.
    func invalidate() {
        dispatchPrecondition(condition: .onQueue(.main))
        let selection = statusSelection.cancel()
        let generation = cancellation.cancel()
        approvalProvider.cancel()
        queue.async {
            guard self.statusSelection.permits(selection) else { return }
            self.appliedStatusSelection = selection
            self.appliedGeneration = generation
            if self.cancellation.controlState().accountingFault {
                self.pauseForAccountingFault()
                return
            }
            if self.mode.preserves || self.mode == .paused {
                self.timer?.cancel(); self.timer = nil
                self.mode = .paused
                self.reset()
                self.dragSession.select(generation: nil)
                self.controlProbeStopped = self.stopStageEvidenceProbe(reason: "baselineInvalidated")
                self.report("Paused — recovery authorization invalidated")
                self.notifyForcedPause()
                return
            }
            self.reset()
            self.cooldownUntil = ProcessInfo.processInfo.systemUptime + 1.5
            if self.mode == .stageEvidenceDiagnostic && self.cancellation.permits(generation) {
                self.stopStageEvidenceProbe(reason: "baselineInvalidated")
                self.startStageEvidenceProbe(generation: generation, reason: "baselineInvalidated")
            }
        }
    }

    func stopForQuit(_ completion: @escaping () -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        let selection = statusSelection.cancel()
        let generation = cancellation.cancel()
        approvalProvider.cancel()
        queue.async {
            guard self.statusSelection.permits(selection) else { return }
            self.appliedStatusSelection = selection
            self.appliedGeneration = generation
            self.timer?.cancel(); self.timer = nil
            self.mode = .paused
            let stopped = self.stopStageEvidenceProbe(reason: "quit")
            self.controlProbeStopped = stopped
            self.notifyForcedPause()
            self.reset()
            self.dragSession.select(generation: nil)
            guard stopped else {
                self.report("Quit deferred — diagnostic child still running; retry Quit")
                return
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.statusSelection.permits(selection) else { return }
                completion()
            }
        }
    }

    private func tick() {
        let generation = appliedGeneration
        guard mode != .paused, cancellation.permits(generation) else { return }
        guard mode != .dragDiagnostic || dragSession.isActive else { return }
        let startingReportRevision = reportRevision
        mac.canContinue = { [cancellation] in cancellation.permits(generation) }
        mac.reportPolicyRefusal = { [weak self] operation in
            self?.log.write("Native mutation policy refused operation=\(operation)")
        }
        mac.admitMutation = { [cancellation] gesture in
            cancellation.admit(generation: generation, requiresCleanup: gesture)
        }
        mac.admitDragEvent = { [cancellation] token in
            cancellation.permitsGestureProgress(token, generation: generation)
        }
        mac.beginPress = { [cancellation] token in
            cancellation.beginPress(token, generation: generation)
        }
        mac.finishMutation = { [weak self, cancellation] token, released in
            if !cancellation.complete(token, cleanupSubmitted: released) {
                // Policy completion already latches the fault and invalidates generation.
                // Do not clear the in-flight token: cleanup may still be owed.
                self?.log.write("Native mutation token accounting failed; generation invalidated")
            }
        }
        defer {
            if cancellation.controlState().accountingFault { pauseForAccountingFault() }
            if mode == .dragDiagnostic {
                if dragSession.phase == .consumed && transaction == nil {
                    dragSession.terminate()
                }
                if dragSession.phase == .terminal {
                    let detail = reportRevision != startingReportRevision
                        ? lastStatus : "authorization ended; inspect logs"
                    finishDragSession(detail)
                }
            }
            if transaction == nil && emptyStripTransition == nil { mac.endAXObservation() }
        }
        let axTrusted = AXIsProcessTrusted()
        if lastAXTrust != axTrusted {
            writePermissionDiagnostics(reason: "trustChanged", axTrusted: axTrusted)
        }
        guard axTrusted else { reset(); report("Accessibility permission required"); return }
        guard mac.stageManagerEnabled() else { reset(); report("Stage Manager is off"); return }
        guard mac.displayCount() == 1 else { reset(); report("Prototype supports one active display only"); return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= cooldownUntil else { return }
        guard let reading = mac.read() else { reset(); report("Stage data unavailable — no action taken"); return }
        let current = reading.snapshot
        guard mac.canContinue() else { reset(); return }
        if mode == .stageEvidenceDiagnostic {
            processStageEvidenceReading(reading)
            return
        }
        if transaction == nil, handleEmptyStripTransition(reading, generation: generation, readStarted: now) {
            return
        }
        if var tx = transaction, tx.diagnosticObservation, !tx.axObservationRetired {
            let observedAt = ProcessInfo.processInfo.systemUptime
            let observerSafe = mac.axObservationSafe()
            if current != tx.started || !observerSafe ||
                observedAt >= tx.deadline {
                let timing = tx.interruptionArmedAt.map {
                    " mode=\(mode.rawValue) armedUptime=\($0) dueUptime=\($0 + mode.diagnosticTiming.delay) checkedUptime=\(observedAt) elapsedSeconds=\(observedAt - $0)"
                } ?? ""
                log.write("Drag diagnostic pending veto group=\(tx.pending.sorted()) noInputPosted=true " +
                          "snapshotChanged=\(current != tx.started)\(timing) \(mac.quietObservationDiagnostics())")
                logOutcome(tx, reading: reading, reason: "diagnosticPendingVeto")
                reset()
                baseline = current
                baselineReading = reading
                report("Drag diagnostic stopped — input, stage change or deadline")
                return
            }
            if let armedAt = tx.interruptionArmedAt, observedAt >= tx.nextPendingLogAt {
                log.write("Interruption test pending group=\(tx.pending.sorted()) armedUptime=\(armedAt) " +
                          "checkedUptime=\(observedAt) elapsedSeconds=\(observedAt - armedAt) " +
                          "dueUptime=\(armedAt + mode.diagnosticTiming.delay) " +
                          "remainingSeconds=\(max(0, armedAt + mode.diagnosticTiming.delay - observedAt)) " +
                          mac.quietObservationDiagnostics())
                tx.nextPendingLogAt = observedAt + 1
                transaction = tx
            }
        }
        if let tx = transaction, tx.axAcceptedAt != nil, !tx.axObservationRetired {
            let plan = tx.dragRestoration?.plan
            let allowed = Set(plan?.originalWindows.values.map(\.pid) ?? [])
                .union(plan.map { [$0.destination.pid] } ?? [])
            let observed = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let authorization = mac.activeAXObservation()
            if authorization == nil || authorization != tx.axObservationIdentity ||
                ProcessInfo.processInfo.systemUptime >= tx.deadline ||
                current.space != tx.started.space || observed.map({ !allowed.contains($0) }) != false {
                logOutcome(tx, reading: reading, reason: "axInputForegroundSpaceCancellationOrDeadline")
                reset()
                report("AX recovery stopped — safety veto or deadline")
                return
            }
        }
        if var tx = transaction, tx.fallback?.isPending == true {
            let observedPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            let label = mode.isDragDiagnostic ? "Drag diagnostic" : "Fallback"
            if current != tx.started {
                tx.fallback?.cancel()
                tx.fallbackReason = "snapshotChanged"
                log.write("\(label) cancelled mode=\(mode.rawValue) reason=snapshotChanged group=\(tx.pending.sorted())")
            } else if var gate = tx.foreground {
                let oldState = gate.state
                gate.observe(observedPID)
                tx.foreground = gate
                if oldState != gate.state {
                    if let pid = gate.pinnedPID {
                        tx.fallbackReason = "scheduled"
                        log.write("\(label) foreground pinned mode=\(mode.rawValue) pid=\(pid) group=\(tx.pending.sorted())")
                    } else if gate.state == .cancelled {
                        tx.fallback?.cancel()
                        tx.fallbackReason = "foregroundChanged"
                        log.write("\(label) cancelled mode=\(mode.rawValue) reason=foregroundChanged observedPID=\(String(describing: observedPID)) group=\(tx.pending.sorted())")
                    }
                }
            }
            if mode.usesDrag, mode != .dragWitnessOnly, current == tx.started, tx.fallback?.isPending == true,
               tx.dragRestoration == nil,
               let pinnedPID = tx.foreground?.pinnedPID, pinnedPID == observedPID {
                tx.dragRestoration = mac.captureDragRestoration(group: tx.pending,
                    previous: tx.previousReading, current: reading)
                if let plan = tx.dragRestoration?.plan {
                    log.write("Drag restoration plan captured group=\(plan.group.sorted()) " +
                              "originalFrames=\(plan.originalWindows.mapValues { [$0.frame.x, $0.frame.y, $0.frame.width, $0.frame.height] }) " +
                              "destination=\(plan.destination.id):pid=\(plan.destination.pid):frame=\([plan.destination.frame.x, plan.destination.frame.y, plan.destination.frame.width, plan.destination.frame.height])")
                } else {
                    tx.fallback?.cancel()
                    tx.fallbackReason = "restorationContextUnavailable"
                    log.write("Drag diagnostic stopped group=\(tx.pending.sorted()) reason=restorationContextUnavailable noInputPosted=true")
                }
            }
            transaction = tx
            if mode.usesDrag, tx.fallbackReason == "restorationContextUnavailable" {
                transaction = nil
                baseline = current
                baselineReading = reading
                stabilizer.reset()
                report("Drag stopped — exact geometry/focus restoration target unavailable")
                return
            }
        }
        if let baseline {
            switch stripAvailability.evaluate(previous: baseline, current: current, now: now) {
            case .holdStarted:
                let previousStrip = baseline.groups.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
                log.write("Strip unavailable grace started graceSeconds=\(stripAvailability.gracePeriod) " +
                          "previousVisible=\(baseline.visible.sorted()) previousStrip=\(previousStrip.sorted()) " +
                          "currentVisible=\(current.visible.sorted()) space=\(current.space)")
                stabilizer.reset()
                return
            case .holding:
                stabilizer.reset()
                return
            case .expired:
                log.write("Strip unavailable grace expired action=stableRebaseOnly noMutation=true " +
                          "previousVisible=\(baseline.visible.sorted()) currentVisible=\(current.visible.sorted()) " +
                          "space=\(current.space)")
                if mode == .dragDiagnostic {
                    reset()
                    report("Drag diagnostic stopped — strip unavailable")
                    return
                }
            case .available:
                break
            }
        }
        guard stabilizer.ingest(current) else {
            // A posted drag must not wait indefinitely for identical readings.
            if let tx = transaction, mode.usesDrag,
               tx.fallbackReason == "posted", ProcessInfo.processInfo.systemUptime >= tx.deadline {
                logOutcome(tx, reading: reading, reason: "unstableAtDeadline")
                reset()
                report("Merge stopped — stage not stable after drag")
            }
            return
        }
        if let before = baseline, before.space != current.space {
            reset()
            baseline = current
            baselineReading = reading
            report("Desktop changed — baseline reset")
            return
        }

        if var tx = transaction {
            if mode.usesDrag, tx.fallbackReason == "restorationContextUnavailable" {
                transaction = nil
                baseline = current
                baselineReading = reading
                log.write("Drag diagnostic terminal reason=restorationContextUnavailable noInputPosted=true")
                report("Drag stopped — exact geometry/focus restoration target unavailable")
                return
            }
            let anchor = tx.started.visible
            guard anchor.isSubset(of: current.visible),
                  current.visible.isSubset(of: anchor.union(tx.previous.visible)) else {
                transaction = nil
                baseline = current
                baselineReading = reading
                log.write("Merge stage changed anchor=\(anchor.sorted()) visible=\(current.visible.sorted()) strip=\(current.groups.map { $0.sorted() })")
                logOutcome(tx, reading: reading, reason: "stageChanged")
                report("Merge stopped — stage changed"); return
            }
            let restored = tx.pending.intersection(current.visible)
            if restored.isEmpty {
                // Use the opt-in fallback only on the original, continuously observed stage.
                if let foregroundPID = tx.foreground?.pinnedPID,
                   let attempt = tx.fallback?.take(now: ProcessInfo.processInfo.systemUptime, deadline: tx.deadline) {
                    let label = mode.isDragDiagnostic ? "Drag diagnostic" : "Fallback"
                    if mode == .dragWitnessOnly {
                        // Measurement control only: never invoke a gesture,
                        // capture a restoration context, or perform AX writes.
                        let observerSafe = mac.axObservationSafe()
                        let checked = ProcessInfo.processInfo.systemUptime
                        log.write("Input witness terminal group=\(tx.pending.sorted()) " +
                                  "armedUptime=\(String(describing: tx.interruptionArmedAt)) checkedUptime=\(checked) " +
                                  "pendingObserverSafe=\(observerSafe) noInputPosted=true " +
                                  mac.quietObservationDiagnostics())
                        logOutcome(tx, reading: reading, reason: "inputWitnessReadOnly")
                        reset()
                        baseline = current
                        baselineReading = reading
                        report("Input witness ended — no recovery gesture posted")
                        return
                    }
                    if mode.usesDrag && tx.dragRestoration == nil {
                        tx.fallback?.cancel()
                        tx.fallbackReason = "restorationContextUnavailable"
                        transaction = tx
                        log.write("Drag diagnostic stopped group=\(tx.pending.sorted()) reason=restorationContextUnavailable noInputPosted=true")
                        report("Drag stopped — exact geometry/focus restoration target unavailable")
                        return
                    }
                    log.write("\(label) invoking mode=\(mode.rawValue) attempt=\(attempt.rawValue) foregroundPID=\(foregroundPID) group=\(tx.pending.sorted())")
                    // Retire AX observation before synthetic input, retaining
                    // its event-age boundary until the first actual post.
                    var inputBoundary: TimeInterval?
                    if (tx.axAcceptedAt != nil || tx.diagnosticObservation), !tx.axObservationRetired {
                        if let armedAt = tx.interruptionArmedAt {
                            log.write("Interruption test preGesture group=\(tx.pending.sorted()) armedUptime=\(armedAt) " +
                                      "dueUptime=\(armedAt + mode.diagnosticTiming.delay) checkedUptime=\(ProcessInfo.processInfo.systemUptime) " +
                                      mac.quietObservationDiagnostics())
                        }
                        guard let since = mac.retireAXObservation() else {
                            if tx.interruptionArmedAt != nil {
                                log.write("Interruption test handoff veto noInputPosted=true \(mac.quietObservationDiagnostics())")
                            }
                            logOutcome(tx, reading: reading, reason: "axInputBeforeFallback")
                            reset()
                            return
                        }
                        inputBoundary = since
                        tx.axObservationRetired = true
                    }
                    guard mac.canContinue() else { reset(); return }
                    let result = mac.gesture(tx.pending, expected: current, foregroundPID: foregroundPID,
                                             drag: mode.usesDrag,
                                             afterReveal: attempt == .afterReveal, revealedAt: tx.revealedAt,
                                             inputBoundary: inputBoundary,
                                             restorationContext: tx.dragRestoration, dragTransactionID: tx.id,
                                             log: log.write)
                    let returnedAt = ProcessInfo.processInfo.systemUptime
                    log.write("\(mode.isDragDiagnostic ? "Drag diagnostic" : "\(mode.gestureName) fallback") group=\(tx.pending.sorted()) result=\(result.rawValue) attempt=\(attempt.rawValue)")
                    tx.fallbackReason = result.rawValue
                    if result == .cancelled || !mac.canContinue() {
                        log.write("Gesture cancelled group=\(tx.pending.sorted()) noFurtherMutation=true")
                        reset()
                        return
                    }
                    if result == .posted {
                        if mode.usesDrag {
                            tx.dragPostedAt = returnedAt
                            if let deadline = tx.fallback?.finishPostedDrag(now: returnedAt) {
                                tx.deadline = deadline
                                log.write("Drag verification group=\(tx.pending.sorted()) windowSeconds=4 deadlineUptime=\(deadline) retries=0")
                            }
                        }
                        stabilizer.reset()
                    } else if result == .thumbnailUnavailable, attempt == .initial,
                              mode.recoveryStrategy.allowsStripRevealRetry {
                        let reveal = mac.revealStrip(tx.pending, expected: current, foregroundPID: foregroundPID,
                                                     inputBoundary: inputBoundary)
                        log.write("\(mode.gestureName) strip reveal group=\(tx.pending.sorted()) result=\(reveal.rawValue)")
                        tx.fallbackReason = "reveal:\(reveal.rawValue)"
                        if reveal == .cancelled || !mac.canContinue() {
                            logOutcome(tx, reading: reading, reason: "revealCancelled")
                            reset()
                            return
                        }
                        if reveal == .posted {
                            let revealedAt = ProcessInfo.processInfo.systemUptime
                            tx.revealedAt = revealedAt
                            tx.fallback?.scheduleAfterReveal(now: revealedAt)
                            // One bounded extension, including animation/idle/stability checks.
                            tx.deadline = max(tx.deadline, revealedAt + 3)
                            stabilizer.reset()
                        }
                    } else if mode.isDragDiagnostic {
                        log.write("Drag diagnostic stopped group=\(tx.pending.sorted()) reason=\(result.rawValue) retries=0 revealRetry=disabled")
                    }
                    transaction = tx
                    return
                }
                if now >= tx.deadline {
                    transaction = nil
                    baseline = current
                    baselineReading = reading
                    let terminalLabel = mode.isDragDiagnostic ? "Drag diagnostic timeout" : "Merge timeout"
                    log.write("\(terminalLabel) unverified=\(tx.pending.subtracting(current.visible).sorted()) visible=\(current.visible.sorted()) strip=\(current.groups.map { $0.sorted() })")
                    let observedPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
                    let owners = tx.foreground?.owners.sorted() ?? []
                    log.write("\(mode.isDragDiagnostic ? "Drag diagnostic terminal" : "Fallback terminal") mode=\(mode.rawValue) reason=\(tx.fallbackReason) foreground=\(String(describing: tx.foreground?.state)) observedPID=\(String(describing: observedPID)) owners=\(owners) group=\(tx.pending.sorted())")
                    logOutcome(tx, reading: reading,
                               reason: mode.isDragDiagnostic ? "dragDiagnosticTimeout" : "timeout")
                    report(mode.isDragDiagnostic
                           ? "Drag diagnostic ended — membership not verified"
                           : "Merge stopped — windows did not reappear")
                }
                return
            }
            log.write("Merge progress restored=\(restored.sorted()) visible=\(current.visible.sorted()) strip=\(current.groups.map { $0.sorted() }) \(reading.diagnostics)")
            var progressReading = reading
            var restorationResult: DragRestorationResult?
            let viaAX = tx.axAcceptedAt != nil && !tx.axObservationRetired
            let viaDrag = mode.usesDrag && tx.fallbackReason == "posted"
            let requiresRestoration = tx.axAcceptedAt != nil || viaDrag
            let partialMembership = !tx.pending.isSubset(of: current.visible)
            let preserving = tx.residual.flatMap {
                $0.original.subset($0.verified, expectedVisible: current.visible)
            }
            var residualProgress: ResidualAXPolicy.Progress?
            if let chain = tx.residual {
                let authorization = mac.activeAXObservation()
                let observerMatches = authorization == chain.observation
                let generationMatches = chain.generation == generation && cancellation.permits(generation)
                let progress = ResidualAXPolicy.progress(original: chain.original.plan,
                    started: chain.started, current: current, verified: chain.verified,
                    returned: restored, pending: tx.pending)
                residualProgress = progress
                let beforeGroups = chain.started.groups.subtracting([chain.original.plan.group])
                let nowGroups = current.groups.filter { $0.isDisjoint(with: chain.original.plan.group) }
                log.write("Residual AX progress validation status=\(progress.rawValue) " +
                          "preservingContext=\(preserving != nil) viaAX=\(viaAX) " +
                          "observerMatches=\(observerMatches) generationMatches=\(generationMatches) " +
                          "verified=\(chain.verified.sorted()) returned=\(restored.sorted()) pending=\(tx.pending.sorted()) " +
                          "originalVisible=\(chain.started.visible.sorted()) currentVisible=\(current.visible.sorted()) " +
                          "unrelatedBefore=\(beforeGroups.map { $0.sorted() }) unrelatedNow=\(nowGroups.map { $0.sorted() }) " +
                          "removedGroups=\(beforeGroups.subtracting(nowGroups).map { $0.sorted() }) " +
                          "addedGroups=\(nowGroups.subtracting(beforeGroups).map { $0.sorted() })")
                guard preserving != nil, viaAX, generationMatches, observerMatches,
                      mac.canContinue(), progress.permitsRepair else {
                    log.write("Residual AX progress refused status=\(progress.rawValue) complete=false noFurtherMutation=true " +
                              mac.quietObservationDiagnostics())
                    logOutcome(tx, reading: reading, reason: "residualScopeChanged")
                    reset()
                    baseline = current
                    baselineReading = reading
                    report("Residual AX recovery stopped — original scope or authorization changed")
                    return
                }
            }
            let absoluteDeadline = tx.residual.map { $0.inputBoundary + ResidualAXPolicy.verificationAge } ?? .infinity
            let scope = tx.dragRestoration.flatMap {
                RecoveryRestorationScope.select(original: $0.plan, started: tx.started, current: current)
            }
            if (viaAX || viaDrag), let scope,
               let context = tx.dragRestoration?.restricted(to: scope),
               let postedAt = viaAX ? tx.axAcceptedAt : tx.dragPostedAt {
                log.write("Restoration route=\(viaAX ? "AX" : "drag") group=\(tx.pending.sorted()) " +
                          "scope=\(scope.plan.group.sorted()) missingFromScope=\(scope.missing.sorted()) " +
                          "partialMembership=\(scope.isPartial)")
                restorationResult = mac.restoreAfterDrag(context, current: reading, postedAt: postedAt,
                                                         viaAX: viaAX, dragTransactionID: tx.id, preserving: preserving,
                                                         absoluteDeadline: absoluteDeadline, log: log.write)
                guard let refreshed = mac.read() else {
                    if let result = restorationResult {
                        log.write("Drag restoration provisional group=\(scope.plan.group.sorted()) \(result.diagnostics.replacingOccurrences(of: " complete=", with: " scopeComplete="))")
                    }
                    log.write("Drag restoration terminal reason=finalStageReadUnavailable")
                    reset()
                    report("Drag ended — final membership unavailable")
                    return
                }
                guard refreshed.snapshot == current else {
                    if let result = restorationResult {
                        log.write("Drag restoration provisional group=\(scope.plan.group.sorted()) \(result.diagnostics.replacingOccurrences(of: " complete=", with: " scopeComplete="))")
                    }
                    log.write("Restoration terminal reason=stageChangedAfterRestoration complete=false noFurtherMutation=true")
                    logOutcome(tx, reading: refreshed, reason: "stageChangedAfterRestoration")
                    reset()
                    report("Drag ended — stage changed after restoration")
                    return
                }
                progressReading = refreshed
                // Do not claim settled success if the final outcome reading
                // contradicts the verifier, or continue recovery from stale data.
                if let result = restorationResult, !result.restoredWindows.isEmpty || result.focusRestored {
                    if !mac.finalRestorationStillMatches(context, result: result, reading: refreshed, postedAt: postedAt, viaAX: viaAX, dragTransactionID: tx.id, preserving: preserving, absoluteDeadline: absoluteDeadline) {
                        log.write("Drag restoration provisional group=\(scope.plan.group.sorted()) \(result.diagnostics.replacingOccurrences(of: " complete=", with: " scopeComplete="))")
                        log.write("Drag restoration terminal reason=finalReadbackChanged complete=false \(refreshed.diagnostics)")
                        restorationResult = nil
                    }
                }
                if let result = restorationResult {
                    if scope.isPartial {
                        log.write("Partial restoration group=\(tx.pending.sorted()) scope=\(scope.plan.group.sorted()) " +
                                  "missing=\(scope.missing.sorted()) membershipComplete=false complete=false route=\(viaAX ? "AX" : "drag") " +
                                  result.diagnostics.replacingOccurrences(of: " complete=", with: " scopeComplete="))
                    } else if tx.residual != nil {
                        log.write("Residual restoration group=\(tx.pending.sorted()) route=AX " +
                                  result.diagnostics.replacingOccurrences(of: " complete=", with: " scopeComplete="))
                    } else {
                        log.write("Drag restoration group=\(tx.pending.sorted()) route=\(viaAX ? "AX" : "drag") \(result.diagnostics)")
                    }
                }
            } else if requiresRestoration {
                log.write("Drag restoration group=\(tx.pending.sorted()) result=unavailable reason=missingContextUnsafeMembershipOrRetiredObserver " +
                          "scopeAvailable=\(scope != nil) contextAvailable=\(tx.dragRestoration != nil) " +
                          "routeAX=\(viaAX) routeDrag=\(viaDrag)")
            }
            var collectRefusalEvidence = false
            // Only an uninterrupted AX route may continue a split group.
            // Drag and diagnostic routes remain terminal on partial membership.
            if !mode.recoveryStrategy.isOneShot, viaAX, restorationResult?.complete == true,
               restorationResult?.restoredWindows == restored,
               let originalContext = tx.residual?.original ?? tx.dragRestoration,
               (partialMembership || tx.residual != nil),
               let observation = tx.axObservationIdentity,
               mac.activeAXObservation() == observation {
                var chain = tx.residual ?? ResidualAXChain(original: originalContext,
                    started: tx.started, observation: observation, generation: generation, verified: [])
                chain.verified.formUnion(restorationResult?.restoredWindows ?? [])
                let observerMatches = chain.observation == observation
                let generationMatches = chain.generation == generation
                let cancellationClean = mac.canContinue()
                let inputClean = mac.axObservationSafe()
                let safe = observerMatches && generationMatches && cancellationClean && inputClean
                let consistent = ResidualAXPolicy.consistent(original: chain.original.plan,
                    started: chain.started, current: progressReading.snapshot, verified: chain.verified)
                if safe, chain.verified == chain.original.plan.group,
                   (consistent || residualProgress == .terminalUnrelatedStripDelta),
                   ProcessInfo.processInfo.systemUptime - chain.inputBoundary <= ResidualAXPolicy.verificationAge {
                    // The exact current snapshot has remained stable throughout
                    // restoration, including its newly observed strip groups.
                    // Report repaired geometry/focus separately from strict
                    // original scope continuity; never continue after this delta.
                    let stripContinuity = consistent
                    transaction = nil
                    baseline = progressReading.snapshot
                    baselineReading = progressReading
                    let outcome = MergeOutcome(expected: tx.previous.visible.union(chain.started.visible),
                                               current: progressReading.snapshot)
                    log.write("Residual AX terminal verifiedWindows=\(chain.verified.sorted()) " +
                              "membershipComplete=\(outcome.verified) restorationComplete=true " +
                              "stripContinuity=\(stripContinuity) complete=\(outcome.verified && stripContinuity) " +
                              "focusRestored=true attempts=\(tx.attempted.count) noFurtherMutation=true")
                    logOutcome(tx, reading: progressReading,
                               reason: !stripContinuity ? "residualAXRepairedStripChanged" :
                                   outcome.verified ? "residualAXVerified" : "residualAXOriginalGroupVerified")
                    report(!stripContinuity ? "Residual AX repaired — unrelated strip changed; chain stopped" :
                           outcome.verified ? "Merge verified — residual AX geometry and focus restored" :
                           "Original group restored — other windows remain missing")
                    return
                }
                let checkedAt = ProcessInfo.processInfo.systemUptime
                let decision = ResidualAXPolicy.decision(original: chain.original.plan, started: chain.started,
                    current: progressReading.snapshot, verified: chain.verified, attempted: tx.attempted,
                    now: checkedAt, inputBoundary: chain.inputBoundary, safe: safe)
                logResidualDecision(decision, chain: chain, tx: tx, current: progressReading.snapshot,
                    checkedAt: checkedAt, phase: "afterRepair",
                    authorization: "observerMatches=\(observerMatches) generationMatches=\(generationMatches) cancellationClean=\(cancellationClean) inputClean=\(inputClean)")
                if residualProgress != .terminalUnrelatedStripDelta, let next = decision.group {
                    requestResidual(next, tx: tx, chain: chain, reading: progressReading)
                    return
                }
                collectRefusalEvidence = mode == .preserveWithStripEvidence && decision.scope == .unrelatedStripChanged
                log.write("Residual AX stopped verifiedWindows=\(chain.verified.sorted()) " +
                          "missing=\(chain.original.plan.group.subtracting(chain.verified).sorted()) " +
                          "complete=false noFurtherMutation=true reasons=\(decision.reasons) " +
                          "terminalStripDelta=\(residualProgress == .terminalUnrelatedStripDelta)")
            }
            // Evidence only: classify exposed strip continuity after a partial
            // native drag using existing snapshots. Never authorize a residual
            // request from this record; the drag path remains terminal.
            if viaDrag, partialMembership, let original = tx.dragRestoration?.plan {
                let final = progressReading.snapshot
                let returned = original.group.intersection(final.visible)
                let missing = original.group.subtracting(returned)
                let unrelatedBefore = tx.started.groups.subtracting([original.group])
                let unrelatedAfter = final.groups.filter { $0.isDisjoint(with: original.group) }
                let scope = ResidualAXPolicy.consistency(original: original,
                    started: tx.started, current: final, verified: returned)
                log.write("Drag partial evidence original=\(original.group.sorted()) " +
                          "returned=\(returned.sorted()) missing=\(missing.sorted()) " +
                          "repaired=\((restorationResult?.restoredWindows ?? []).sorted()) " +
                          "repairComplete=\(restorationResult?.complete == true) " +
                          "focusRestored=\(restorationResult?.focusRestored == true) " +
                          "stripBefore=\(tx.started.groups.map { $0.sorted() }) " +
                          "stripAfter=\(final.groups.map { $0.sorted() }) " +
                          "unrelatedRemoved=\(unrelatedBefore.subtracting(unrelatedAfter).map { $0.sorted() }) " +
                          "unrelatedAdded=\(unrelatedAfter.subtracting(unrelatedBefore).map { $0.sorted() }) " +
                          "exposedScope=\(scope.rawValue) stageGroupContinuity=unproven " +
                          "authorizationUse=none noFurtherMutation=true")
            }
            if partialMembership || tx.residual != nil {
                transaction = nil
                baseline = progressReading.snapshot
                baselineReading = progressReading
                let reason = mode.recoveryStrategy.isOneShot ? "dragDiagnosticPartial" :
                    tx.residual != nil ? "residualAXIncomplete" : "partialMembership"
                let originalGroup = tx.residual?.original.plan.group ?? tx.pending
                log.write("Partial recovery terminal missing=\(originalGroup.subtracting(progressReading.snapshot.visible).sorted()) " +
                          "scopeComplete=\(restorationResult?.complete == true) complete=false noFurtherMutation=true")
                logOutcome(tx, reading: progressReading, reason: reason)
                report(tx.residual != nil
                       ? "Residual AX recovery incomplete — inspect logs"
                       : restorationResult?.complete == true
                           ? "Partial recovery — returned windows repaired; missing windows remain"
                           : "Partial recovery — missing windows; restoration incomplete")
                if collectRefusalEvidence, let capture = tx.stripEvidence {
                    // The continuation has already been refused. No sample
                    // result is used to authorize any mutation; discard the
                    // baseline after diagnostic reads rather than use stale data.
                    mac.finishStripEvidence(capture, refused: progressReading.snapshot, log: log.write)
                    reset()
                }
                return
            }
            if mode.recoveryStrategy.isOneShot {
                transaction = nil
                baseline = progressReading.snapshot
                baselineReading = progressReading
                let outcome = MergeOutcome(expected: tx.previous.visible.union(anchor), current: progressReading.snapshot)
                logOutcome(tx, reading: progressReading,
                           reason: outcome.verified ? "dragDiagnosticMembershipObserved" : "dragDiagnosticPartial")
                if !outcome.verified {
                    report("Drag diagnostic — partial membership; inspect logs")
                } else if restorationResult?.complete == true {
                    report("Drag diagnostic — membership, geometry and focus restored")
                } else {
                    report("Drag diagnostic — membership observed; geometry/focus restoration incomplete")
                }
                return
            }
            // An interrupted or incomplete restoration must not trigger a new
            // mutating group request in the same transaction.
            if requiresRestoration, restorationResult?.complete != true {
                transaction = nil
                baseline = progressReading.snapshot
                baselineReading = progressReading
                logOutcome(tx, reading: progressReading, reason: viaDrag ? "dragRestorationIncomplete" : "axRestorationIncomplete")
                report("Recovery ended — restoration incomplete; no further group requests")
                return
            }
            guard mac.canContinue() else { reset(); return }
            if let group = MergePolicy.next(remaining: tx.previous.visible, anchor: anchor,
                                            space: tx.previous.space, current: progressReading.snapshot),
               !tx.attempted.contains(group), tx.attempted.count < 4 {
                request(group, previous: tx.previous, previousReading: tx.previousReading,
                        reading: progressReading, attempted: tx.attempted,
                        continuingSince: viaAX ? tx.axAcceptedAt : tx.dragPostedAt)
                return
            }
            transaction = nil; baseline = progressReading.snapshot
            baselineReading = progressReading
            let outcome = MergeOutcome(expected: tx.previous.visible.union(anchor), current: progressReading.snapshot)
            let reason = outcome.verified ? "membershipVerified" : tx.attempted.count >= 4 ? "requestLimit" : "noUnattemptedEligibleGroup"
            logOutcome(tx, reading: progressReading, reason: reason)
            report(outcome.verified
                   ? (restorationResult?.complete == true ? "Merge verified — geometry and focus restored (occlusion not checked)" : "Merge verified — prior windows on stage (occlusion not checked)")
                   : "Merge ended — some prior windows not verified")
            return
        }

        guard let previous = baseline else {
            if mode == .dragDiagnostic {
                guard dragSession.establishBaseline(generation: generation) else {
                    reset()
                    report("Drag diagnostic refused — session baseline authorization unavailable")
                    return
                }
                log.write("Drag diagnostic session armed session=\(generation) visible=\(current.visible.sorted())")
            }
            baseline = current
            baselineReading = reading
            log.write("baseline space=\(current.space) visible=\(current.visible.sorted()) groups=\(current.groups.map { $0.sorted() }) \(reading.diagnostics)")
            let status = mode == .observe ? "Observing — no window changes" :
                mode.isDragDiagnostic ? "Drag diagnostic armed — awaiting a stage transition" :
                "Preserving existing windows"
            report(status)
            return
        }
        guard previous != current else { baselineReading = reading; return }
        let previousReading = baselineReading
        baseline = current
        baselineReading = reading
        let candidates = MergePolicy.candidates(previous: previous, current: current)
        log.write("transition space=\(current.space) before=\(previous.visible.sorted()) after=\(current.visible.sorted()) strip=\(current.groups.map { $0.sorted() }) candidates=\(candidates.map { $0.sorted() }) \(reading.diagnostics)")
        guard let group = candidates.first else {
            if mode == .dragDiagnostic {
                reset()
                report("Drag diagnostic stopped — first settled transition had no eligible group")
            }
            return
        }
        if mode == .observe { report("Observed displacement — would merge \(group.sorted())"); return }
        if mode.isDragDiagnostic {
            scheduleDragDiagnostic(group, previous: previous, previousReading: previousReading, reading: reading)
            return
        }
        request(group, previous: previous, previousReading: previousReading, reading: reading)
    }

    // This branch is entered before every recovery/transaction guard. It has
    // no path to request(), AX actions, input posting or restoration.
    private func processStageEvidenceReading(_ reading: Reading) {
        let current = reading.snapshot
        let key = reading.stageEvidenceKey
        let now = ProcessInfo.processInfo.systemUptime
        // Log transient readings separately, not as authoritative baselines.
        if baselineReading?.stageEvidenceKey != key {
            log.write("Stage evidence observation space=\(current.space) visible=\(current.visible.sorted()) " +
                      "axTraversalGroups=\(key.orderedGroups) cgFrontToBack=\(key.frontToBack) " +
                      "\(reading.diagnostics) observedUptime=\(now) " +
                      "settled=false stageGroupContinuity=unproven")
        }
        baselineReading = reading
        guard stageEvidenceSettle.ingest(key, now: now) else { return }
        if let previous = stageEvidenceBaseline, previous.readingKey == key { return }

        let previous = stageEvidenceBaseline
        let sameSpace = previous?.snapshot.space == current.space
        let tracked: [WindowID]
        if let previous, sameSpace {
            tracked = StageEvidencePolicy.allTrackedIDs(previous: previous.snapshot, current: current)
        } else {
            tracked = StageEvidencePolicy.allTrackedIDs(current)
        }
        let phase = previous == nil ? "baseline" : (sameSpace ? "transition" : "spaceReset")
        if let previous, sameSpace {
            log.write("Stage evidence transition space=\(current.space) beforeVisible=\(previous.snapshot.visible.sorted()) " +
                      "afterVisible=\(current.visible.sorted()) beforeGroups=\(previous.snapshot.groups.map { $0.sorted() }) " +
                      "afterGroups=\(current.groups.map { $0.sorted() }) tracked=\(tracked) settledHeuristic=true")
        } else {
            log.write("Stage evidence baseline phase=\(phase) space=\(current.space) visible=\(current.visible.sorted()) " +
                      "groups=\(current.groups.map { $0.sorted() }) settledHeuristic=true")
        }
        let after = captureStageEvidence(reading, phase: phase, additional: Set(tracked))
        guard mac.canContinue() else { return }
        guard after.coherent else {
            // Do not promote a raced sample. Retain the prior
            // checkpoint and require a fresh dwell before another attempt.
            stageEvidenceSettle.reset()
            report("Stage evidence sample inconclusive — awaiting stable reading")
            return
        }
        if let previous, sameSpace, previous.coherent {
            if let delta = StageEvidenceProjectionDelta.compare(before: previous.snapshot, after: after.snapshot) {
                log.write("Stage evidence projection delta space=\(current.space) \(delta.diagnostic)")
            } else {
                log.write("Stage evidence projection delta unavailable reason=invalidProjection nativeGroupContinuity=unproven authorizationUse=none")
            }
            logStageEvidenceComparison(before: previous, after: after, ids: tracked)
        }
        baseline = current
        stageEvidenceBaseline = after
        report(previous == nil ? "Stage evidence armed — read-only" :
            "Stage evidence sampled — no recovery actions")
    }

    // Called only before any transaction exists. A hold cannot turn an
    // anchor-loss during accepted AX recovery into a new authorization.
    private func handleEmptyStripTransition(_ reading: Reading, generation: UInt64,
                                            readStarted: TimeInterval) -> Bool {
        let current = reading.snapshot
        func abandon(_ reason: String) {
            log.write("Empty-strip transition abandoned reason=\(reason) noMutation=true action=stableRebaseOnly " +
                      "visible=\(current.visible.sorted()) strip=\(current.groups.map { $0.sorted() }) \(mac.quietObservationDiagnostics())")
            reset()
            report("Empty-strip transition stopped — \(reason)")
        }
        guard let previous = baseline, let originalReading = baselineReading else {
            if emptyStripTransition != nil { abandon("baselineUnavailable"); return true }
            return false
        }
        if emptyStripTransition == nil {
            guard EmptyStripTransitionHold.needed(previous: previous, current: current) else { return false }
            let destinationIDs = current.visible.subtracting(previous.visible)
            guard let originalOwners = EmptyStripTransitionHold.ownerMap(visible: previous.visible,
                        windows: originalReading.windows.map { ($0.id, $0.pid) }),
                  let anchorOwners = EmptyStripTransitionHold.ownerMap(visible: current.visible,
                        windows: reading.windows.map { ($0.id, $0.pid) }),
                  EmptyStripTransitionHold.initialOwnersMatch(previous: originalOwners, anchor: anchorOwners) else {
                abandon("initialWindowIdentityAmbiguous"); return true
            }
            // A source lingering in the first sample is not a destination
            // owner. Permit only the original foreground lag already allowed.
            let owners = Set(destinationIDs.compactMap { anchorOwners[$0] })
            let oldOwners = Set(originalOwners.values)
            let initial = reading.foregroundPID
            guard !owners.isEmpty,
                  initial.map({ owners.contains($0) || oldOwners.contains($0) }) ?? true else {
                abandon("unrelatedInitialForeground"); return true
            }
            var observation: AXObservationIdentity?
            if mode != .observe {
                let extended = mode == .dragInterruptionTest || mode == .dragWitnessOnly
                let status = mac.beginAXObservation(continuingSince: readStarted, recordFirstVeto: extended)
                guard status == "active", let active = mac.activeAXObservation() else {
                    abandon("observerUnavailableOrInterrupted:\(status)"); return true
                }
                observation = active
            }
            let deadline = readStarted + stripAvailability.gracePeriod
            let policy = EmptyStripTransitionHold(previous: previous, anchor: current, owners: owners,
                initialPID: initial, deadline: deadline)
            emptyStripTransition = PendingEmptyStripTransition(policy: policy, anchorOwners: anchorOwners,
                observation: observation, generation: generation)
            log.write("Empty-strip transition held before=\(previous.visible.sorted()) anchor=\(current.visible.sorted()) " +
                      "destinationIDs=\(destinationIDs.sorted()) transientSource=\(current.visible.intersection(previous.visible).sorted()) " +
                      "destinationOwners=\(owners.sorted()) lost=\(previous.visible.subtracting(current.visible).sorted()) previousStrip=\(previous.groups.map { $0.sorted() }) " +
                      "deadlineUptime=\(deadline) inputBoundaryUptime=\(String(describing: observation?.inputBoundary)) " +
                      "observerID=\(String(describing: observation?.observer)) generation=\(generation)")
            stabilizer.reset()
        }
        guard var hold = emptyStripTransition else { return true }
        let currentOwners = EmptyStripTransitionHold.ownerMap(visible: current.visible,
            windows: reading.windows.map { ($0.id, $0.pid) })
        let identityMatches = currentOwners.map {
            EmptyStripTransitionHold.remainingOwnersMatch(anchor: hold.anchorOwners, current: $0)
        } ?? false
        let previousVisible = hold.policy.lastVisible
        let authorization = mode == .observe ||
            (hold.observation != nil && mac.activeAXObservation() == hold.observation)
        let live = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let checkedAt = ProcessInfo.processInfo.systemUptime
        let decision = hold.policy.observe(current: current, now: checkedAt,
            safe: authorization && hold.generation == generation && mac.canContinue(),
            identitiesMatch: identityMatches, readingPID: reading.foregroundPID, livePID: live)
        log.write("Empty-strip transition sample uptime=\(checkedAt) decision=\(decision) " +
                  "observerMatches=\(authorization) identitiesMatch=\(identityMatches) " +
                  "destinationIDs=\(hold.policy.destinationIDs.sorted()) " +
                  "removedVisible=\(previousVisible.subtracting(current.visible).sorted()) " +
                  "addedVisible=\(current.visible.subtracting(previousVisible).sorted()) " +
                  "lost=\(previous.visible.subtracting(current.visible).sorted()) " +
                  "visible=\(current.visible.sorted()) strip=\(current.groups.map { $0.sorted() }) " +
                  "readingPID=\(String(describing: reading.foregroundPID)) livePID=\(String(describing: live)) " +
                  "readStartedUptime=\(readStarted) readToDecisionSeconds=\(checkedAt - readStarted) " +
                  "remainingSeconds=\(hold.policy.deadline - checkedAt) " +
                  "lastEvaluatedUptime=\(String(describing: hold.policy.lastEvaluatedAt)) " +
                  "evaluatedCurrentSample=\(hold.policy.lastEvaluatedAt == checkedAt) " +
                  "lastEvaluation=\(hold.policy.lastEvaluation) lastAccounted=\(hold.policy.lastAccounted.sorted()) " +
                  "lastMissing=\(hold.policy.lastMissing.sorted()) " +
                  "pinnedPID=\(String(describing: hold.policy.pinnedPID)) stableSamples=\(hold.policy.stableSamples)")
        switch decision {
        case .waiting:
            emptyStripTransition = hold
        case .refused(let reason):
            abandon(reason)
        case .ready(let group):
            guard ProcessInfo.processInfo.systemUptime < hold.policy.deadline else {
                abandon("deadlineAtHandoff"); return true
            }
            guard mac.canContinue(),
                  mode == .observe || (hold.observation != nil && mac.activeAXObservation() == hold.observation) else {
                abandon("authorizationChangedAtHandoff"); return true
            }
            emptyStripTransition = nil
            stripAvailability.reset()
            stabilizer.reset()
            baseline = current
            baselineReading = reading
            log.write("Empty-strip transition resolved group=\(group.sorted()) before=\(previous.visible.sorted()) " +
                      "after=\(current.visible.sorted()) strip=\(current.groups.map { $0.sorted() }) " +
                      "inputBoundaryUptime=\(String(describing: hold.observation?.inputBoundary)) " +
                      "observerID=\(String(describing: hold.observation?.observer)) generation=\(generation)")
            if mode == .observe {
                report("Observed displacement — would merge \(group.sorted())")
            } else if mode.isDragDiagnostic {
                scheduleDragDiagnostic(group, previous: previous, previousReading: originalReading,
                    reading: reading, retainingObservation: hold.observation)
            } else {
                request(group, previous: previous, previousReading: originalReading,
                    reading: reading, retainingObservation: hold.observation)
            }
        }
        return true
    }

    // This opt-in route deliberately skips AXAddToStage. It waits for a known
    // destination owner to become foreground, then permits exactly one native
    // drag attempt. The same fresh exact-thumbnail, global hit-test, Space,
    // snapshot and input-idle guards remain inside MacStage.gesture().
    private func scheduleDragDiagnostic(_ group: Set<WindowID>, previous: Snapshot,
                                         previousReading: Reading?, reading: Reading,
                                         retainingObservation: AXObservationIdentity? = nil) {
        if mode == .dragDiagnostic {
            guard transaction == nil, dragSession.consume(generation: appliedGeneration) else {
                reset()
                report("Drag diagnostic refused — session authorization unavailable")
                return
            }
            log.write("Drag diagnostic session consumed session=\(appliedGeneration) group=\(group.sorted())")
        }
        let owners = Set(reading.windows.map(\.pid))
        let initialPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let foreground = ForegroundGate(owners: owners, initialPID: initialPID)
        let oldOwners = Set(previousReading?.windows.map(\.pid) ?? [])
        guard foreground.state != .cancelled,
              initialPID.map({ owners.contains($0) || oldOwners.contains($0) }) ?? true else {
            log.write("Drag diagnostic refused reason=unrelatedForegroundOrNoDestinationOwners noInputPosted=true")
            if mode == .dragDiagnostic { report("Drag diagnostic refused — unrelated foreground or no destination owners") }
            return
        }
        let extended = mode == .dragInterruptionTest || mode == .dragWitnessOnly
        let observerStatus: String
        if let retainingObservation {
            observerStatus = mac.activeAXObservation() == retainingObservation ? "active" : "interrupted"
        } else {
            observerStatus = mac.beginAXObservation(recordFirstVeto: extended)
        }
        guard observerStatus == "active", mac.axObservationSafe() else {
            log.write("Drag diagnostic refused reason=pendingObserverUnavailableOrInterrupted observer=\(observerStatus) noInputPosted=true" +
                      (extended ? " " + mac.quietObservationDiagnostics() : ""))
            if mode == .dragDiagnostic { report("Drag diagnostic refused — pending observer unavailable or interrupted") }
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let reason = foreground.pinnedPID == nil ? "waitingForDestinationForeground" : "scheduled"
        let timing = mode.diagnosticTiming
        transaction = Transaction(previous: previous, pending: group, started: reading.snapshot,
                                  deadline: now + timing.deadline, foreground: foreground,
                                  fallback: ShiftFallback(now: now, initialDelay: timing.delay),
                                  fallbackReason: reason, attempted: [group],
                                  previousReading: previousReading, diagnosticObservation: true,
                                  interruptionArmedAt: extended ? now : nil, nextPendingLogAt: now + 1)
        log.write("Drag diagnostic setup strategy=dragOnly axAddToStage=skipped " +
                  "reason=\(reason) initialPID=\(String(describing: initialPID)) " +
                  "owners=\(owners.sorted()) group=\(group.sorted()) delaySeconds=\(Int(timing.delay)) deadlineSeconds=\(Int(timing.deadline)) pendingObserver=active mode=\(mode.rawValue)")
        if extended {
            log.write("Interruption test armed group=\(group.sorted()) armedUptime=\(now) " +
                      "dueUptime=\(now + timing.delay) deadlineUptime=\(now + timing.deadline) " +
                      mac.quietObservationDiagnostics())
        }
        stabilizer.reset()
        report(extended ? "Interruption test armed — 8-second protected wait" :
               "Drag diagnostic armed — awaiting destination foreground")
    }

    private func logResidualDecision(_ decision: ResidualAXPolicy.Decision, chain: ResidualAXChain,
                                     tx: Transaction, current: Snapshot, checkedAt: TimeInterval,
                                     phase: String, authorization: String) {
        let before = chain.started.groups.subtracting([chain.original.plan.group])
        let now = current.groups.filter { $0.isDisjoint(with: chain.original.plan.group) }
        log.write("Residual AX selection phase=\(phase) scope=\(decision.scope.rawValue) reasons=\(decision.reasons) " +
                  "selected=\(String(describing: decision.group?.sorted())) eligible=\(decision.eligible.map { $0.sorted() }) " +
                  "unattempted=\(decision.unattempted.map { $0.sorted() }) attempted=\(tx.attempted.map { $0.sorted() }) " +
                  "checkedUptime=\(checkedAt) inputBoundaryUptime=\(chain.inputBoundary) ageSeconds=\(checkedAt - chain.inputBoundary) " +
                  "requestAgeLimit=\(ResidualAXPolicy.requestAge) requestLimit=\(ResidualAXPolicy.requestLimit) " +
                  "originalVisible=\(chain.started.visible.sorted()) currentVisible=\(current.visible.sorted()) " +
                  "verified=\(chain.verified.sorted()) originalStrip=\(chain.started.groups.map { $0.sorted() }) " +
                  "currentStrip=\(current.groups.map { $0.sorted() }) unrelatedBefore=\(before.map { $0.sorted() }) " +
                  "unrelatedNow=\(now.map { $0.sorted() }) removedGroups=\(before.subtracting(now).map { $0.sorted() }) " +
                  "addedGroups=\(now.subtracting(before).map { $0.sorted() }) \(authorization)")
    }

    private func requestResidual(_ group: Set<WindowID>, tx: Transaction,
                                 chain: ResidualAXChain, reading: Reading) {
        // No beginAXObservation, no recapture, no synthetic fallback.
        let snapshot = reading.snapshot
        func stop(_ reason: String) {
            log.write("Residual AX refused group=\(group.sorted()) reason=\(reason) complete=false noFurtherMutation=true")
            let final = mac.read()
            if let final { logOutcome(tx, reading: final, reason: "residualAXIncomplete") }
            else { log.write("Residual AX terminal reason=finalStageReadUnavailable complete=false") }
            reset()
            baseline = final?.snapshot
            baselineReading = final
            report("Residual AX recovery stopped — \(reason)")
        }
        guard !mode.recoveryStrategy.isOneShot, mode.preserves else { stop("modeChanged"); return }
        guard cancellation.permits(chain.generation), appliedGeneration == chain.generation
        else { stop("generationChanged"); return }
        guard mac.activeAXObservation() == chain.observation
        else { stop("observerChangedOrInputVeto"); return }
        let checkedAt = ProcessInfo.processInfo.systemUptime
        let decision = ResidualAXPolicy.decision(original: chain.original.plan, started: chain.started,
            current: snapshot, verified: chain.verified, attempted: tx.attempted,
            now: checkedAt, inputBoundary: chain.inputBoundary, safe: mac.canContinue())
        guard decision.group == group else {
            logResidualDecision(decision, chain: chain, tx: tx, current: snapshot,
                                checkedAt: checkedAt, phase: "beforeRequest", authorization: "")
            stop("selectionChanged")
            return
        }
        guard let context = chain.original.subset(group, expectedVisible: snapshot.visible.union(group)),
              let preserving = chain.original.subset(chain.verified, expectedVisible: snapshot.visible)
        else { stop("originalContextSubsetUnavailable"); return }
        log.write("Residual AX request group=\(group.sorted()) originalGroup=\(chain.original.plan.group.sorted()) " +
                  "verified=\(chain.verified.sorted()) attempt=\(tx.attempted.count + 1) " +
                  "inputBoundaryUptime=\(chain.inputBoundary) generation=\(chain.generation) observerID=\(chain.observation.observer) fallback=disabled")
        let result = mac.add(group, expected: snapshot, context: context, preserving: preserving,
                             originalObservation: chain.observation)
        guard result == .success else {
            stop("AXActionRefusedOrFailed:\(result.map { String($0.rawValue) } ?? "preflight")")
            return
        }
        let acceptedAt = ProcessInfo.processInfo.systemUptime
        transaction = Transaction(previous: tx.previous, pending: group, started: snapshot,
            deadline: min(acceptedAt + 4, chain.inputBoundary + ResidualAXPolicy.verificationAge),
            foreground: nil, fallback: nil, fallbackReason: "residualAXOnly",
            attempted: tx.attempted.union([group]), previousReading: tx.previousReading,
            dragRestoration: context, axAcceptedAt: acceptedAt, residual: chain,
            axObservationIdentity: chain.observation, stripEvidence: tx.stripEvidence)
        log.write("Residual AX accepted group=\(group.sorted()) awaitingVerification=true")
        stabilizer.reset()
        report("Residual AX requested — verifying")
    }

    private func request(_ group: Set<WindowID>, previous: Snapshot, previousReading: Reading?,
                         reading: Reading, attempted: Set<Set<WindowID>> = [],
                         continuingSince: TimeInterval? = nil,
                         retainingObservation: AXObservationIdentity? = nil) {
        let snapshot = reading.snapshot
        guard mode.preserves, mode.recoveryStrategy.usesAXAddToStage else { return }
        // First request: owners of the new stage. Later requests: owners of
        // the already observed destination plus restored windows; native
        // grouping may have focused one of those restored windows.
        let owners = Set(reading.windows.map(\.pid))
        let initialPID = reading.foregroundPID
        let previousOwners = Set(previousReading?.windows.map(\.pid) ?? [])
        let observerStatus: String
        if let retainingObservation {
            observerStatus = mac.activeAXObservation() == retainingObservation ? "active" : "interrupted"
        } else {
            observerStatus = mac.beginAXObservation(continuingSince: continuingSince)
        }
        let waitDeadline = ProcessInfo.processInfo.systemUptime + 2
        var wait = AXDestinationWait(owners: owners, previousOwners: previousOwners,
                                     initialPID: initialPID, deadline: waitDeadline)
        func refuse(_ reason: String) {
            log.write("AX recovery refused group=\(group.sorted()) observer=\(observerStatus) reason=\(reason) noMutation=true \(reading.diagnostics)")
            reset()
            baseline = snapshot
            baselineReading = reading
            report("AX recovery refused — \(reason)")
        }
        guard observerStatus == "active" else { refuse("observerUnavailable"); return }
        log.write("AX foreground wait group=\(group.sorted()) initialPID=\(String(describing: initialPID)) " +
                  "owners=\(owners.sorted()) previousOwners=\(previousOwners.sorted()) deadlineSeconds=2")
        guard mac.waitForAXIdle() else { refuse("inputBusyOrInterrupted"); return }
        var settledReading: Reading?
        while wait.status == .waiting {
            let before = ProcessInfo.processInfo.systemUptime
            guard before < waitDeadline, mac.axObservationSafe(), mac.canContinue(),
                  mac.stageManagerEnabled(), mac.displayCount() == 1 else {
                refuse(before >= waitDeadline ? "destinationForegroundTimeout" : "foregroundWaitSafetyVeto")
                return
            }
            guard let fresh = mac.read() else { refuse("foregroundWaitStageUnavailable"); return }
            let live = NSWorkspace.shared.frontmostApplication?.processIdentifier
            wait.observe(now: ProcessInfo.processInfo.systemUptime,
                         safe: mac.axObservationSafe() && mac.canContinue(),
                         snapshotMatches: fresh.snapshot == snapshot &&
                             fresh.windows.count == reading.windows.count &&
                             fresh.windows.allSatisfy { window in
                                 reading.windows.filter { $0.id == window.id && $0.pid == window.pid }.count == 1
                             },
                         readingPID: fresh.foregroundPID, livePID: live)
            log.write("AX foreground sample group=\(group.sorted()) readingPID=\(String(describing: fresh.foregroundPID)) " +
                      "livePID=\(String(describing: live)) state=\(wait.status) \(fresh.diagnostics)")
            if case .ready = wait.status { settledReading = fresh }
            if wait.status == .waiting {
                Thread.sleep(forTimeInterval: min(0.10, max(0, waitDeadline - ProcessInfo.processInfo.systemUptime)))
            }
        }
        guard case .ready(let pinnedPID) = wait.status, let settledReading,
              mac.axObservationSafe(), mac.canContinue() else {
            refuse(wait.status == .expired ? "destinationForegroundTimeout" : "destinationForegroundChanged")
            return
        }
        log.write("AX foreground pinned group=\(group.sorted()) pid=\(pinnedPID)")
        let foreground = mode.usesGesture ? ForegroundGate(owners: owners, initialPID: pinnedPID) : nil
        guard let context = mac.captureDragRestoration(group: group, previous: previousReading, current: settledReading),
              context.plan.destination.pid == pinnedPID
        else { refuse("restorationContextUnavailable"); return }
        guard mac.axObservationSafe(), mac.canContinue(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pinnedPID
        else { refuse("inputOrCancellationDuringCapture"); return }
        let plan = context.plan
        log.write("AX restoration plan captured group=\(plan.group.sorted()) originalFrames=\(plan.originalWindows.mapValues { [$0.frame.x, $0.frame.y, $0.frame.width, $0.frame.height] }) destination=\(plan.destination.id):pid=\(plan.destination.pid) observer=active")
        guard let observation = mac.activeAXObservation(),
              retainingObservation.map({ $0 == observation }) ?? true else {
            refuse("observerChangedBeforeAXAction")
            return
        }
        log.write("AX original authorization group=\(group.sorted()) inputBoundaryUptime=\(observation.inputBoundary) " +
                  "generation=\(appliedGeneration) observerID=\(observation.observer)")
        let stripEvidence = mode == .preserveWithStripEvidence
            ? mac.captureStripEvidence(original: snapshot, group: group, observation: observation,
                context: context, log: log.write)
            : nil
        // The ordinary fresh snapshot, identity, observer and deadline checks
        // inside add() are still performed after all diagnostic reads.
        let result = mac.add(group, expected: snapshot, context: context, originalObservation: observation)
        guard result == .success else {
            transaction = nil; baseline = nil; stabilizer.reset()
            cooldownUntil = ProcessInfo.processInfo.systemUptime + 1
            log.write("AXAddToStage refused group=\(group.sorted()) result=\(result.map { String($0.rawValue) } ?? "staleSnapshot")")
            report("Merge refused or AX action failed — no retry"); return
        }
        let acceptedAt = ProcessInfo.processInfo.systemUptime
        let armed = foreground.map { $0.state != .cancelled } ?? false
        let reason = !mode.usesGesture ? "modeDisabled" : !armed ? "noDestinationOwners" :
            foreground?.pinnedPID == nil ? "waitingForDestinationForeground" : "scheduled"
        transaction = Transaction(previous: previous, pending: group, started: snapshot,
                                  deadline: acceptedAt + 4, foreground: foreground,
                                  fallback: armed ? ShiftFallback(now: acceptedAt) : nil,
                                  fallbackReason: reason, attempted: attempted.union([group]),
                                  previousReading: previousReading,
                                  dragRestoration: context, axAcceptedAt: acceptedAt,
                                  axObservationIdentity: observation, stripEvidence: stripEvidence)
        log.write("AXAddToStage accepted group=\(group.sorted()); awaiting verification")
        log.write("Fallback setup mode=\(mode.rawValue) reason=\(reason) initialPID=\(String(describing: foreground?.initialPID)) owners=\(owners.sorted()) group=\(group.sorted())")
        stabilizer.reset()
        report("Merge requested — verifying")
    }
}

// Local-session distributed notifications are a testbench transport, not
// an authentication boundary. No command can arm a mutating recovery mode.
// Delivery is not guaranteed; the client requires a matching bounded reply.
private enum TestControlTransport {
    static let request = Notification.Name("local.stageguard.test-control.request.v1")
    static let reply = Notification.Name("local.stageguard.test-control.reply.v1")
}

private final class TestControlClient: NSObject {
    let id = UUID()
    let command: TestControlCommand
    let pid: Int32
    var response: [String: String]?

    init(command: TestControlCommand, pid: Int32) {
        self.command = command
        self.pid = pid
    }

    @objc func received(_ note: Notification) {
        guard let fields = note.userInfo as? [String: String],
              fields["request"] == id.uuidString,
              fields["command"] == command.rawValue,
              fields["pid"] == String(pid),
              fields["revision"] == stageGuardBuildRevision,
              response == nil else { return }
        response = fields
    }

    private static func currentExecutableURL() -> URL? {
        var size: UInt32 = 1024
        var buffer = [CChar](repeating: 0, count: Int(size))
        let first = buffer.withUnsafeMutableBufferPointer { _NSGetExecutablePath($0.baseAddress!, &size) }
        if first != 0 {
            guard size > 0, size <= 65536 else { return nil }
            buffer = [CChar](repeating: 0, count: Int(size))
            guard buffer.withUnsafeMutableBufferPointer({ _NSGetExecutablePath($0.baseAddress!, &size) }) == 0
            else { return nil }
        }
        guard buffer.contains(0) else { return nil }
        let path = String(cString: buffer)
        guard path.hasPrefix("/") else { return nil }
        return URL(fileURLWithPath: path)
    }

    static func run(_ command: TestControlCommand) -> Int32 {
        // The CLI is not a LaunchServices-launched GUI app. Do not assume
        // Bundle.main points to its enclosing .app, or trust argv[0].
        guard stageGuardBuildRevision != "unknown" else {
            print("control-unavailable: unknown embedded build revision")
            return 2
        }
        guard let executable = currentExecutableURL() else {
            print("control-unavailable: executable path unavailable")
            return 2
        }
        guard let identity = TestControlBundleIdentity.resolve(executableURL: executable) else {
            print("control-unavailable: executable is not in a verified StageGuard bundle")
            return 2
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let matches = NSRunningApplication.runningApplications(withBundleIdentifier: TestControlBundleIdentity.identifier)
            .filter { !$0.isTerminated && $0.processIdentifier != ownPID }
        guard matches.count == 1, let target = matches.first else {
            print("control-unavailable: require exactly one running StageGuard instance; found \(matches.count)")
            return 2
        }
        guard identity.matches(bundle: target.bundleURL, executable: target.executableURL) else {
            print("control-unavailable: running bundle or executable identity differs")
            return 2
        }
        let client = TestControlClient(command: command, pid: target.processIdentifier)
        let center = DistributedNotificationCenter.default()
        let object = String(target.processIdentifier)
        center.addObserver(client, selector: #selector(TestControlClient.received(_:)),
                           name: TestControlTransport.reply, object: object,
                           suspensionBehavior: .deliverImmediately)
        defer { center.removeObserver(client) }
        let deadline = ProcessInfo.processInfo.systemUptime + TestControlRequest.timeout
        center.postNotificationName(TestControlTransport.request, object: object, userInfo: [
            "request": client.id.uuidString, "command": command.rawValue,
            "revision": stageGuardBuildRevision, "deadline": deadline
        ], deliverImmediately: true)
        while client.response == nil, ProcessInfo.processInfo.systemUptime < deadline {
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05))
        }
        guard let fields = client.response else {
            print("control-timeout: no matching engine reply; mode unconfirmed")
            return 2
        }
        let keys = ["result", "command", "mode", "pid", "revision", "generation",
                    "baselineReady", "timerActive", "pending", "probeStopped", "accountingFault", "operationInFlight",
                    "approvalPending", "sessionRequest", "sessionDeadlineUptime", "request"]
        print("control " + keys.map { "\($0)=\(fields[$0] ?? "unknown")" }.joined(separator: " "))
        guard fields["result"] == "ok",
              fields["generation"].flatMap({ UInt64($0) }) != nil,
              let mode = fields["mode"], Mode(rawValue: mode) != nil else { return 2 }
        switch command {
        case .status: return 0
        case .observe:
            return mode == "observe" && fields["timerActive"] == "true" &&
                fields["pending"] == "false" && fields["probeStopped"] == "true" ? 0 : 2
        case .pause:
            return mode == "paused" && fields["timerActive"] == "false" &&
                fields["pending"] == "false" && fields["probeStopped"] == "true" &&
                fields["operationInFlight"] == "false" && fields["approvalPending"] == "false" &&
                fields["sessionRequest"] == "none" ? 0 : 2
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = Engine()
    private var item: NSStatusItem!
    private var mode: Mode = .observe
    private let status = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private var choices: [Mode: NSMenuItem] = [:]
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []
    private let testControls: Bool
    private var controlRequests: [UUID: TimeInterval] = [:]

    init(testControls: Bool) {
        self.testControls = testControls
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        status.isEnabled = false; menu.addItem(status); menu.addItem(.separator())
        for (value, title, selector) in [(Mode.preserve, "Preserve existing windows", #selector(preserve)),
                                          (.observe, "Observe only (diagnostics)", #selector(observe)),
                                          (.stageEvidenceDiagnostic, "Stage evidence diagnostic (read-only)", #selector(stageEvidenceDiagnostic)),
                                          (.paused, "Pause (native behavior)", #selector(pause)),
                                          (.preserveWithShiftClick, "Preserve with Shift-click fallback (experimental)", #selector(preserveWithShiftClick)),
                                          (.preserveWithDrag, "Preserve with drag fallback (no Shift, experimental)", #selector(preserveWithDrag)),
                                          (.preserveWithStripEvidence, "Preserve with drag + strip evidence (diagnostic)", #selector(preserveWithStripEvidence)),
                                          (.dragDiagnostic, "Drag diagnostic only (no AXAddToStage, one attempt)", #selector(dragDiagnostic)),
                                          (.dragInterruptionTest, "Drag interruption test (8-second wait, experimental)", #selector(dragInterruptionTest)),
                                          (.dragWitnessOnly, "Input witness test (8-second wait, no recovery)", #selector(dragWitnessOnly))] {
            let entry = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            entry.target = self; menu.addItem(entry); choices[value] = entry
        }
        menu.addItem(.separator())
        for (title, selector) in [("Request Accessibility Permission", #selector(requestPermission)),
                                  ("Request Mouse Diagnostic Permission", #selector(requestMousePermission)),
                                  ("Log Permission Diagnostics", #selector(logPermissions)),
                                  ("Open Diagnostic Log", #selector(openLog)),
                                  ("Reset Baseline", #selector(resetBaseline)),
                                  ("Quit StageGuard", #selector(quit))] {
            let entry = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            entry.target = self; menu.addItem(entry)
        }
        item.menu = menu
        engine.onStatus = { [weak self] in self?.status.title = $0 }
        engine.onForcedPause = { [weak self] in self?.showMode(.paused) }
        engine.onRecoveryCommitted = { [weak self] mode in self?.showMode(mode) }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.engine.invalidate() }
            tokens.append((center, token))
        }
        let center2 = NotificationCenter.default
        let token = center2.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                        object: nil, queue: .main) { [weak self] _ in self?.engine.invalidate() }
        tokens.append((center2, token))
        engine.diagnosePermissions(reason: "launch")
        select(.paused) // Every launch starts paused; no authorization persists.
        if testControls {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(receiveTestControl(_:)),
                name: TestControlTransport.request,
                object: String(ProcessInfo.processInfo.processIdentifier),
                suspensionBehavior: .deliverImmediately)
        }
    }

    @objc private func receiveTestControl(_ note: Notification) {
        guard let info = note.userInfo,
              let id = info["request"] as? String,
              let command = info["command"] as? String,
              let revision = info["revision"] as? String,
              let deadline = info["deadline"] as? Double else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.testControls, revision == stageGuardBuildRevision,
                  let request = TestControlRequest.parse(id: id, command: command, deadline: deadline,
                      now: ProcessInfo.processInfo.systemUptime) else { return }
            let now = ProcessInfo.processInfo.systemUptime
            self.controlRequests = self.controlRequests.filter { $0.value > now }
            // Valid Pause is never throttled by the request-cache capacity.
            if request.command != .pause {
                guard self.controlRequests.count < 64, self.controlRequests[request.id] == nil else { return }
                self.controlRequests[request.id] = request.deadline
            }
            // Never route arbitrary mode names through select().
            switch request.command {
            case .status: break
            case .observe:
                if self.mode != .observe { self.select(.observe) }
            case .pause:
                self.select(.paused) // Always invalidate outstanding authorization.
            }
            self.engine.testControlSnapshot(request) { fields in
                DistributedNotificationCenter.default().postNotificationName(TestControlTransport.reply,
                    object: String(ProcessInfo.processInfo.processIdentifier),
                    userInfo: fields, deliverImmediately: true)
            }
        }
    }
    private func showMode(_ value: Mode) {
        mode = value
        for (m, entry) in choices { entry.state = m == value ? .on : .off }
        item.button?.title = value.preserves ? "SG●" : (value == .observe || value == .stageEvidenceDiagnostic) ? "SG?" : "SG○"
        item.button?.toolTip = "StageGuard: \(value.rawValue)"
    }
    private func select(_ value: Mode) {
        showMode(value.preserves ? .paused : value)
        status.title = "Changing mode…"
        engine.setMode(value)
    }
    @objc private func preserve() { select(.preserve) }
    @objc private func preserveWithShiftClick() { select(.preserveWithShiftClick) }
    @objc private func preserveWithDrag() { select(.preserveWithDrag) }
    @objc private func preserveWithStripEvidence() { select(.preserveWithStripEvidence) }
    @objc private func dragDiagnostic() { select(.dragDiagnostic) }
    @objc private func dragInterruptionTest() { select(.dragInterruptionTest) }
    @objc private func dragWitnessOnly() { select(.dragWitnessOnly) }
    @objc private func observe() { select(.observe) }
    @objc private func stageEvidenceDiagnostic() { select(.stageEvidenceDiagnostic) }
    @objc private func pause() { select(.paused) }
    @objc private func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let result = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        // The prompt is asynchronous; this return value is not a grant.
        engine.diagnosePermissions(reason: "request", promptResult: result)
    }
    @objc private func requestMousePermission() {
        _ = CGRequestListenEventAccess()
        engine.diagnosePermissions(reason: "listenRequest")
    }
    @objc private func logPermissions() { engine.diagnosePermissions(reason: "manual") }
    @objc private func resetBaseline() { engine.invalidate() }
    @objc private func openLog() { NSWorkspace.shared.open(engine.log.url) }
    @objc private func quit() {
        engine.stopForQuit { NSApp.terminate(nil) }
    }
    func applicationWillTerminate(_ notification: Notification) {
        for (center, token) in tokens { center.removeObserver(token) }
        if testControls { DistributedNotificationCenter.default().removeObserver(self) }
    }
}

let invocation = TestControlInvocation.parse(Array(CommandLine.arguments.dropFirst()))
switch invocation {
case .command(let command):
    exit(TestControlClient.run(command))
case .invalid:
    print("Usage: StageGuard [--test-controls | --control status|observe|pause]")
    exit(64)
case .normalLaunch, .testLaunch:
    let app = NSApplication.shared
    let delegate = AppDelegate(testControls: invocation == .testLaunch)
    app.setActivationPolicy(.accessory)
    app.delegate = delegate
    // NSApplication's delegate is not strongly retained by AppKit.
    withExtendedLifetime(delegate) { app.run() }
}
