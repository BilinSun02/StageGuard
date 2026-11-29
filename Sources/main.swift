import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

enum Mode: String {
    case paused, observe, preserve, preserveWithShiftClick, preserveWithDrag, dragDiagnostic

    var usesGesture: Bool {
        self == .preserveWithShiftClick || self == .preserveWithDrag || self == .dragDiagnostic
    }
    var usesDrag: Bool { self == .preserveWithDrag || self == .dragDiagnostic }
    var isDragDiagnostic: Bool { self == .dragDiagnostic }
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

struct Transaction {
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
}

final class Engine {
    private let queue = DispatchQueue(label: "local.stageguard.engine", qos: .utility)
    private let mac = MacStage()
    let log = Log()
    private var timer: DispatchSourceTimer?
    private var mode: Mode = .paused
    private var stabilizer = Stabilizer()
    private var stripAvailability = StripAvailabilityGuard()
    private var baseline: Snapshot?
    private var baselineReading: Reading?
    private var transaction: Transaction?
    private var lastStatus = ""
    private var lastAXTrust: Bool?
    private var cooldownUntil: TimeInterval = 0
    var onStatus: ((String) -> Void)?

    private func report(_ status: String) {
        guard status != lastStatus else { return }
        lastStatus = status
        log.write(status)
        DispatchQueue.main.async { [weak self] in self?.onStatus?(status) }
    }

    private func reset() {
        baseline = nil
        baselineReading = nil
        stabilizer.reset()
        stripAvailability.reset()
        transaction = nil
    }

    private func logOutcome(_ tx: Transaction, reading: Reading, reason: String) {
        let expected = tx.previous.visible.union(tx.started.visible)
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
                  "axTrusted=\(axTrusted) postEvent=\(CGPreflightPostEventAccess()) listenEvent=\(CGPreflightListenEventAccess())" + prompt)
    }

    func setMode(_ value: Mode) {
        queue.async { [weak self] in
            guard let self else { return }
            self.timer?.cancel(); self.timer = nil
            self.mode = value; self.reset(); self.cooldownUntil = 0
            self.log.write("mode=\(value.rawValue)")
            if value == .paused { self.report("Paused — native behavior"); return }
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: .milliseconds(450), leeway: .milliseconds(100))
            timer.setEventHandler { [weak self] in self?.tick() }
            self.timer = timer; timer.resume()
        }
    }

    // Space switches, sleep/wake and display changes invalidate the old baseline.
    func invalidate() {
        queue.async { self.reset(); self.cooldownUntil = ProcessInfo.processInfo.systemUptime + 1.5 }
    }

    private func tick() {
        guard mode != .paused else { return }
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
            if mode.usesDrag, current == tx.started, tx.fallback?.isPending == true,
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
                    if mode.usesDrag && tx.dragRestoration == nil {
                        tx.fallback?.cancel()
                        tx.fallbackReason = "restorationContextUnavailable"
                        transaction = tx
                        log.write("Drag diagnostic stopped group=\(tx.pending.sorted()) reason=restorationContextUnavailable noInputPosted=true")
                        report("Drag stopped — exact geometry/focus restoration target unavailable")
                        return
                    }
                    log.write("\(label) invoking mode=\(mode.rawValue) attempt=\(attempt.rawValue) foregroundPID=\(foregroundPID) group=\(tx.pending.sorted())")
                    let result = mac.gesture(tx.pending, expected: current, foregroundPID: foregroundPID,
                                             drag: mode.usesDrag,
                                             afterReveal: attempt == .afterReveal, revealedAt: tx.revealedAt,
                                             log: log.write)
                    let returnedAt = ProcessInfo.processInfo.systemUptime
                    log.write("\(mode.isDragDiagnostic ? "Drag diagnostic" : "\(mode.gestureName) fallback") group=\(tx.pending.sorted()) result=\(result.rawValue) attempt=\(attempt.rawValue)")
                    tx.fallbackReason = result.rawValue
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
                        let reveal = mac.revealStrip(tx.pending, expected: current, foregroundPID: foregroundPID)
                        log.write("\(mode.gestureName) strip reveal group=\(tx.pending.sorted()) result=\(reveal.rawValue)")
                        tx.fallbackReason = "reveal:\(reveal.rawValue)"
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
            if mode.usesDrag, tx.fallbackReason == "posted", tx.pending.isSubset(of: current.visible),
               let context = tx.dragRestoration, let postedAt = tx.dragPostedAt {
                restorationResult = mac.restoreAfterDrag(context, current: reading, postedAt: postedAt, log: log.write)
                guard let refreshed = mac.read() else {
                    if let result = restorationResult {
                        log.write("Drag restoration provisional group=\(tx.pending.sorted()) \(result.diagnostics)")
                    }
                    log.write("Drag restoration terminal reason=finalStageReadUnavailable")
                    reset()
                    report("Drag ended — final membership unavailable")
                    return
                }
                guard refreshed.snapshot == current else {
                    if let result = restorationResult {
                        log.write("Drag restoration provisional group=\(tx.pending.sorted()) \(result.diagnostics)")
                    }
                    logOutcome(tx, reading: refreshed, reason: "stageChangedAfterRestoration")
                    reset()
                    report("Drag ended — stage changed after restoration")
                    return
                }
                progressReading = refreshed
                // Do not claim settled success if the final outcome reading
                // contradicts the verifier, or continue recovery from stale data.
                if let result = restorationResult, !result.restoredWindows.isEmpty || result.focusRestored {
                    if !mac.finalRestorationStillMatches(context, result: result, reading: refreshed, postedAt: postedAt) {
                        log.write("Drag restoration provisional group=\(tx.pending.sorted()) \(result.diagnostics)")
                        log.write("Drag restoration terminal reason=finalReadbackChanged complete=false \(refreshed.diagnostics)")
                        restorationResult = nil
                    }
                }
                if let result = restorationResult {
                    log.write("Drag restoration group=\(tx.pending.sorted()) \(result.diagnostics)")
                }
            } else if mode.usesDrag, tx.fallbackReason == "posted", tx.pending.isSubset(of: current.visible) {
                log.write("Drag restoration group=\(tx.pending.sorted()) result=unavailable reason=missingCapturedContext")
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
            if mode.usesDrag, tx.fallbackReason == "posted", restorationResult?.complete != true {
                transaction = nil
                baseline = progressReading.snapshot
                baselineReading = progressReading
                logOutcome(tx, reading: progressReading, reason: "dragRestorationIncomplete")
                report("Drag ended — restoration incomplete; no further group requests")
                return
            }
            if let group = MergePolicy.next(remaining: tx.previous.visible, anchor: anchor,
                                            space: tx.previous.space, current: progressReading.snapshot),
               !tx.attempted.contains(group), tx.attempted.count < 4 {
                request(group, previous: tx.previous, previousReading: tx.previousReading,
                        reading: progressReading, attempted: tx.attempted)
                return
            }
            transaction = nil; baseline = progressReading.snapshot
            baselineReading = progressReading
            let outcome = MergeOutcome(expected: tx.previous.visible.union(anchor), current: progressReading.snapshot)
            let reason = outcome.verified ? "membershipVerified" : tx.attempted.count >= 4 ? "requestLimit" : "noUnattemptedEligibleGroup"
            logOutcome(tx, reading: progressReading, reason: reason)
            report(outcome.verified ? "Merge verified — prior windows on stage (occlusion not checked)" : "Merge ended — some prior windows not verified")
            return
        }

        guard let previous = baseline else {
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
        guard let group = candidates.first else { return }
        if mode == .observe { report("Observed displacement — would merge \(group.sorted())"); return }
        if mode.isDragDiagnostic {
            scheduleDragDiagnostic(group, previous: previous, previousReading: previousReading, reading: reading)
            return
        }
        request(group, previous: previous, previousReading: previousReading, reading: reading)
    }

    // This opt-in route deliberately skips AXAddToStage. It waits for a known
    // destination owner to become foreground, then permits exactly one native
    // drag attempt. The same fresh exact-thumbnail, global hit-test, Space,
    // snapshot and input-idle guards remain inside MacStage.gesture().
    private func scheduleDragDiagnostic(_ group: Set<WindowID>, previous: Snapshot,
                                         previousReading: Reading?, reading: Reading) {
        let owners = Set(reading.windows.map(\.pid))
        let initialPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let foreground = ForegroundGate(owners: owners, initialPID: initialPID)
        let armed = foreground.state != .cancelled
        let now = ProcessInfo.processInfo.systemUptime
        let reason = !armed ? "noDestinationOwners" :
            foreground.pinnedPID == nil ? "waitingForDestinationForeground" : "scheduled"
        transaction = Transaction(previous: previous, pending: group, started: reading.snapshot,
                                  deadline: now + 8, foreground: foreground,
                                  fallback: armed ? ShiftFallback(now: now) : nil,
                                  fallbackReason: reason, attempted: [group],
                                  previousReading: previousReading)
        log.write("Drag diagnostic setup strategy=dragOnly axAddToStage=skipped " +
                  "reason=\(reason) initialPID=\(String(describing: initialPID)) " +
                  "owners=\(owners.sorted()) group=\(group.sorted()) delaySeconds=2 deadlineSeconds=8")
        stabilizer.reset()
        report("Drag diagnostic armed — awaiting destination foreground")
    }

    private func request(_ group: Set<WindowID>, previous: Snapshot, previousReading: Reading?,
                         reading: Reading, attempted: Set<Set<WindowID>> = []) {
        let snapshot = reading.snapshot
        guard mode.preserves, mode.recoveryStrategy.usesAXAddToStage else { return }
        // First request: owners of the new stage. Later requests: owners of
        // the already observed destination plus restored windows; native
        // grouping may have focused one of those restored windows.
        let owners = Set(reading.windows.map(\.pid))
        let foreground = mode.usesGesture
            ? ForegroundGate(owners: owners, initialPID: NSWorkspace.shared.frontmostApplication?.processIdentifier)
            : nil
        let result = mac.add(group, expected: snapshot)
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
                                  previousReading: previousReading)
        log.write("AXAddToStage accepted group=\(group.sorted()); awaiting verification")
        log.write("Fallback setup mode=\(mode.rawValue) reason=\(reason) initialPID=\(String(describing: foreground?.initialPID)) owners=\(owners.sorted()) group=\(group.sorted())")
        stabilizer.reset()
        report("Merge requested — verifying")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine = Engine()
    private var item: NSStatusItem!
    private var mode: Mode = .observe
    private let status = NSMenuItem(title: "Starting…", action: nil, keyEquivalent: "")
    private var choices: [Mode: NSMenuItem] = [:]
    private var tokens: [(NotificationCenter, NSObjectProtocol)] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.autoenablesItems = false
        status.isEnabled = false; menu.addItem(status); menu.addItem(.separator())
        for (value, title, selector) in [(Mode.preserve, "Preserve existing windows", #selector(preserve)),
                                          (.observe, "Observe only (diagnostics)", #selector(observe)),
                                          (.paused, "Pause (native behavior)", #selector(pause)),
                                          (.preserveWithShiftClick, "Preserve with Shift-click fallback (experimental)", #selector(preserveWithShiftClick)),
                                          (.preserveWithDrag, "Preserve with drag fallback (no Shift, experimental)", #selector(preserveWithDrag)),
                                          (.dragDiagnostic, "Drag diagnostic only (no AXAddToStage, one attempt)", #selector(dragDiagnostic))] {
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
        select(.observe) // Every launch starts with no mutations.
    }
    private func select(_ value: Mode) {
        mode = value
        for (m, entry) in choices { entry.state = m == value ? .on : .off }
        item.button?.title = value.preserves ? "SG●" : value == .observe ? "SG?" : "SG○"
        item.button?.toolTip = "StageGuard: \(value.rawValue)"
        status.title = "Changing mode…"
        engine.setMode(value)
    }
    @objc private func preserve() { select(.preserve) }
    @objc private func preserveWithShiftClick() { select(.preserveWithShiftClick) }
    @objc private func preserveWithDrag() { select(.preserveWithDrag) }
    @objc private func dragDiagnostic() { select(.dragDiagnostic) }
    @objc private func observe() { select(.observe) }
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
    @objc private func quit() { NSApp.terminate(nil) }
    func applicationWillTerminate(_ notification: Notification) {
        for (center, token) in tokens { center.removeObserver(token) }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
