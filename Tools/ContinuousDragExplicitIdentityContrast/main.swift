import Foundation
import CoreGraphics
import CoreFoundation
import Darwin
import AppKit

// Compile-only session-route candidate. No runtime authorization; never target WindowManager or other apps.
// Preparation does not launch or grant permissions. A separate runtime assignment
// must authorize the disposable window, focus effects and exact arm directory.
private typealias P = ContinuousDragObservationPolicy
private typealias S = ContinuousDragSubmission
private typealias R = ContinuousDragRegistration
private enum TrialIdentity {
    static let pid = ProcessInfo.processInfo.processIdentifier
    static let eventTag = Int64.random(in: 1...Int64.max)
}
private let mask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    .reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }

private final class Receiver {
    var attempted: [P.Mouse] = []
    var received: [P.Mouse] = []
    var rejected = false
    var unexpected = 0
    var disabled = 0
    var tagMismatch = 0
    var sourceMismatch = 0
    var targetMismatch = 0
    var releaseSelf = 0
    var orderMismatch = 0
    func receive(_ type: CGEventType, event: CGEvent) {
        switch ContinuousDragNativeIngress.classify(type, event: event) {
        case .receipt(let kind, let observedTag, let observedPID):
            let tagOK = observedTag == TrialIdentity.eventTag
            let sourceOK = observedPID == Int64(TrialIdentity.pid)
            let targetOK = event.getIntegerValueField(.eventTargetUnixProcessID) == Int64(TrialIdentity.pid)
            let orderOK = received.count < attempted.count && kind == attempted[received.count]
            if kind == .up && attempted.last == .up && tagOK && sourceOK && targetOK { releaseSelf += 1 }
            if !tagOK { tagMismatch += 1 }
            if !sourceOK { sourceMismatch += 1 }
            if !targetOK { targetMismatch += 1 }
            if !orderOK { orderMismatch += 1 }
            guard tagOK, sourceOK, targetOK, orderOK else {
                rejected = true; unexpected += 1; return
            }
            received.append(kind)
        case .disabled:
            rejected = true; disabled += 1
        default:
            rejected = true; unexpected += 1
        }
    }
}

// Compare the actual production-style annotated ingress with the positive
// process-local receiver. Do not retain input data or claim membership.
private typealias Bridge = ContinuousDragNativeIngress
private let generation: UInt64 = 1 // diagnostic-local epoch, not StageGuard generation
private final class SessionReceiver {
    var bridge: Bridge?
    var matched = 0
    var foreign = 0
    var disabled = 0
    var beforeBridge = 0
    var targetSelf = 0
    var targetOther = 0
    var releaseAttempted = false
    var releaseSelf = 0
    var releaseOther = 0
    func receive(_ type: CGEventType, event: CGEvent) {
        guard let bridge else { beforeBridge += 1; return }
        switch Bridge.classify(type, event: event) {
        case .receipt(let kind, let observedTag, let observedPID):
            if kind == .up && releaseAttempted && observedTag == TrialIdentity.eventTag && observedPID == Int64(TrialIdentity.pid) {
                if event.getIntegerValueField(.eventTargetUnixProcessID) == Int64(TrialIdentity.pid) {
                    releaseSelf += 1
                } else { releaseOther += 1 }
            }
            if observedTag == TrialIdentity.eventTag && observedPID == Int64(TrialIdentity.pid) &&
                matched < P.sequence.count && kind == P.sequence[matched] {
                matched += 1
                if event.getIntegerValueField(.eventTargetUnixProcessID) == Int64(TrialIdentity.pid) {
                    targetSelf += 1
                } else { targetOther += 1 }
            } else { foreign += 1 }
        case .disabled: disabled += 1
        default: foreign += 1
        }
        bridge.callback(type, event: event, generation: generation)
    }
}
private func startSession(loop: CFRunLoop) -> (Bridge, SessionReceiver)? {
    guard let before = R.snapshot() else { report("15BA BLOCKED: session baseline"); return nil }
    let receiver = SessionReceiver()
    guard let port = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap,
        place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: P.requiredMask, callback: { _, type, event, context in
            if let context {
                Unmanaged<SessionReceiver>.fromOpaque(context).takeUnretainedValue().receive(type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(receiver).toOpaque()) else {
        report("15BA BLOCKED: session tap create"); return nil
    }
    guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
        CFMachPortInvalidate(port)
        report("15BA BLOCKED: session source; invalidated=\(!CFMachPortIsValid(port))")
        return nil
    }
    CFRunLoopAddSource(loop, source, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
    let identity = R.identify(before: before, after: R.snapshot(), owner: TrialIdentity.pid)
    guard case .identity(let id) = identity,
          let bridge = Bridge(port: port, source: source, before: before, generation: generation,
            tag: TrialIdentity.eventTag, deadline: ProcessInfo.processInfo.systemUptime + 25,
            drainDuration: 1, attachmentMode: .commonModes, requiredModes: [.defaultMode]) else {
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(loop, source, .commonModes)
        CFMachPortInvalidate(port)
        report("15BA BLOCKED: session bridge init; invalidated=\(!CFMachPortIsValid(port)) sourceRemoved=\(!CFRunLoopContainsSource(loop, source, .commonModes) && !CFRunLoopContainsSource(loop, source, .defaultMode))")
        return nil
    }
    receiver.bridge = bridge
    report("15BA SESSION REGISTERED id=\(id) mask=\(P.requiredMask) common=true default=true")
    return (bridge, receiver)
}

// LaunchServices app launch, rather than executing the app binary under Terminal.
// Log only category counts and lifecycle facts in a new, owner-only file.
private var evidence: FileHandle?
private var evidenceFailed = false
private func openEvidence() -> Bool {
    let path = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("sg15bar-preparation/lifecycle.log").path
    let fd = Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
    guard fd >= 0 else { return false }
    evidence = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    return true
}
private func report(_ message: String) {
    guard let evidence else { evidenceFailed = true; return }
    do { try evidence.write(contentsOf: Data((message + "\n").utf8)) }
    catch { evidenceFailed = true }
}
// Observe, never alter, native events already dequeued or dispatched to our window.
// Retain only counts and phase-local mouse-kind order; no key or coordinate payload.
private final class BoundaryCounts {
    var kinds: [P.Mouse] = []
    var total = 0
    var tagMatches = 0
    var sourceMatches = 0
    var cgMissing = 0
    var ownWindow = 0
    var noWindow = 0
    var otherWindow = 0
    func observe(_ event: NSEvent, window: NSWindow?) {
        let kind: P.Mouse
        switch event.type {
        case .leftMouseDown: kind = .down
        case .leftMouseDragged: kind = .drag
        case .leftMouseUp: kind = .up
        default: return
        }
        total += 1
        if kinds.count < 32 { kinds.append(kind) }
        if let cg = event.cgEvent {
            if cg.getIntegerValueField(.eventSourceUserData) == TrialIdentity.eventTag { tagMatches += 1 }
            if cg.getIntegerValueField(.eventSourceUnixProcessID) == Int64(TrialIdentity.pid) { sourceMatches += 1 }
        } else { cgMissing += 1 }
        if let target = event.window {
            if target === window { ownWindow += 1 } else { otherWindow += 1 }
        } else { noWindow += 1 }
    }
    func reportLine(_ phase: String, _ boundary: String) {
        report("15BA BOUNDARY phase=\(phase) layer=\(boundary) total=\(total) tag=\(tagMatches) source=\(sourceMatches) cgMissing=\(cgMissing) ownWindow=\(ownWindow) noWindow=\(noWindow) otherWindow=\(otherWindow) order=\(kinds.map { String(describing: $0) }.joined(separator: ","))")
    }
}
private let syntheticQueue = BoundaryCounts()
private let syntheticWindow = BoundaryCounts()
private enum CapturePhase { case inactive, synthetic }
private var capturePhase = CapturePhase.inactive
private weak var observedWindow: NSWindow?
private final class ObservedWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        switch capturePhase {
        case .inactive: break
        case .synthetic: syntheticWindow.observe(event, window: self)
        }
        super.sendEvent(event)
    }
}

private func pump(until deadline: TimeInterval, check: () -> Bool) -> Bool {
    while ProcessInfo.processInfo.systemUptime < deadline {
        guard check() else { return false }
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        if remaining > 0 {
            // Standard AppKit dequeue/dispatch; not direct synthetic NSEvent injection.
            if let event = NSApp.nextEvent(matching: .any,
                until: Date(timeIntervalSinceNow: min(0.05, remaining)),
                inMode: .default, dequeue: true) {
                switch capturePhase {
                case .inactive: break
                case .synthetic: syntheticQueue.observe(event, window: observedWindow)
                }
                NSApp.sendEvent(event)
            }
            NSApp.updateWindows()
        }
    }
    return check()
}

// Record only actual NSView callbacks after AppKit dequeues native events.
// No event is constructed or directly dispatched into the handler by the fixture.
private final class FixtureView: NSView {
    var attempted: [P.Mouse] = []
    var received: [P.Mouse] = []
    var rejected = false
    var foreign = 0
    var identityMismatch = 0
    var handlerTagMismatch = 0
    var handlerSourceMismatch = 0
    var orderMismatch = 0
    var geometryMismatch = 0
    var releaseOwn = 0
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { observe(.down, event) }
    override func mouseDragged(with event: NSEvent) { observe(.drag, event) }
    override func mouseUp(with event: NSEvent) { observe(.up, event) }
    private func observe(_ kind: P.Mouse, _ event: NSEvent) {
        guard let expectedWindow = window, event.window === expectedWindow,
              let cg = event.cgEvent else { foreign += 1; rejected = true; return }
        let tagOK = cg.getIntegerValueField(.eventSourceUserData) == TrialIdentity.eventTag
        let sourceOK = cg.getIntegerValueField(.eventSourceUnixProcessID) == Int64(TrialIdentity.pid)
        if !tagOK { handlerTagMismatch += 1 }
        if !sourceOK { handlerSourceMismatch += 1 }
        let identityOK = tagOK && sourceOK
        let orderOK = received.count < attempted.count && kind == attempted[received.count]
        let geometryOK = bounds.contains(convert(event.locationInWindow, from: nil))
        if kind == .up && attempted.last == .up && identityOK && geometryOK { releaseOwn += 1 }
        if !identityOK { identityMismatch += 1 }
        if !orderOK { orderMismatch += 1 }
        if !geometryOK { geometryMismatch += 1 }
        guard identityOK, orderOK, geometryOK else { rejected = true; return }
        received.append(kind)
    }
}

private func experiment() -> Int32 {
    let fm = FileManager.default
    let work = fm.homeDirectoryForCurrentUser.appendingPathComponent("sg15bar-preparation")
    let arm = work.appendingPathComponent("runtime-arm")
    var isDirectory: ObjCBool = false
    // This preparation assignment does not create the arm directory.
    guard Bundle.main.bundleIdentifier == "local.stageguard.explicitidentitycontrast",
          Thread.isMainThread, fm.fileExists(atPath: arm.path, isDirectory: &isDirectory),
          isDirectory.boolValue else { return 2 }
    guard openEvidence() else { return 2 }
    defer { try? evidence?.close() }
    report("15BA START pid=\(TrialIdentity.pid) target=fixture route=session")
    let app = NSApplication.shared
    // LSUIElement supplies the initial policy. Do not demand a redundant
    // transition or request a different policy if the actual state is wrong.
    report("15BA INITIAL policy=\(app.activationPolicy().rawValue) accessory=\(app.activationPolicy() == .accessory) windows=\(app.windows.count) active=\(app.isActive)")
    guard app.activationPolicy() == .accessory, app.windows.isEmpty, !app.isActive, !evidenceFailed else {
        report("15BA BLOCKED: initial accessory/windowless/inactive state unavailable")
        return 2
    }
    app.finishLaunching()
    let initialized = app.activationPolicy() == .accessory && app.windows.isEmpty && !app.isActive
    report("15BA AFTER_FINISH policy=\(app.activationPolicy().rawValue) accessory=\(app.activationPolicy() == .accessory) windows=\(app.windows.count) active=\(app.isActive)")
    let listen = CGPreflightListenEventAccess()
    let post = CGPreflightPostEventAccess()
    report("15BA APPKIT initialized=\(initialized) windows=\(app.windows.count) listen=\(listen) post=\(post)")
    guard initialized, listen, post, !evidenceFailed,
          let before = R.snapshot(), !before.contains(where: { $0.owner == TrialIdentity.pid }) else {
        report("15BA BLOCKED: initialization, native preflight or owner baseline")
        return 2
    }
    let receiver = Receiver()
    defer { withExtendedLifetime(receiver) {} }
    guard let port = CGEvent.tapCreateForPid(pid: TrialIdentity.pid, place: .tailAppendEventTap,
        options: .listenOnly, eventsOfInterest: mask,
        callback: { _, type, event, context in
            if let context {
                Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue().receive(type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(receiver).toOpaque()) else {
        report("15BA BLOCKED: process tap create")
        return 2
    }
    guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
        CFMachPortInvalidate(port)
        report("15BA BLOCKED: source create; portInvalidated=\(!CFMachPortIsValid(port))")
        return 2
    }
    let loop = CFRunLoopGetMain()!
    CFRunLoopAddSource(loop, source, .defaultMode)
    CGEvent.tapEnable(tap: port, enable: true)
    let priorIDs = Set(before.map(\.id))
    let newRows = R.snapshot()?.filter { $0.owner == TrialIdentity.pid && $0.target == TrialIdentity.pid &&
        $0.listenOnly && !priorIDs.contains($0.id) } ?? []
    let id = newRows.count == 1 ? newRows.first?.id : nil
    func live() -> Bool {
        guard let id, let rows = R.snapshot(),
              let row = rows.first(where: { $0.id == id }) else { return false }
        return row.owner == TrialIdentity.pid && row.target == TrialIdentity.pid && row.listenOnly &&
            row.mask & mask == mask && row.enabled &&
            CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port) &&
            CFRunLoopContainsSource(loop, source, .defaultMode)
    }
    func idleButtons() -> Bool {
        [CGMouseButton.left, .right, .center].allSatisfy {
            !CGEventSource.buttonState(.combinedSessionState, button: $0) &&
            !CGEventSource.buttonState(.hidSystemState, button: $0)
        }
    }
    // No window until both permission preflights and process-tap setup have passed.
    // Use a single display and a stationary interior point; reject unsupported
    // coordinate configurations rather than guessing the Quartz transform.
    var fixtureWindow: NSWindow?
    let fixtureView = FixtureView(frame: NSRect(x: 0, y: 0, width: 320, height: 200))
    var fixturePoint: CGPoint?
    var fixtureFrame: NSRect?
    func windowReady() -> Bool {
        guard let window = fixtureWindow, let frame = fixtureFrame,
              let point = fixturePoint, let screen = NSScreen.screens.first,
              NSScreen.screens.count == 1,
              app.activationPolicy() == .accessory, app.isActive,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == TrialIdentity.pid,
              window.isVisible, window.isKeyWindow, window.isOnActiveSpace,
              window.occlusionState.contains(.visible),
              window.windowNumber > 0, window.frame == frame,
              app.windows.filter({ $0.isVisible }).count == 1,
              window.contentView === fixtureView else { return false }
        let localCenter = NSPoint(x: fixtureView.bounds.midX, y: fixtureView.bounds.midY)
        let screenCenter = window.convertPoint(toScreen: fixtureView.convert(localCenter, to: nil))
        return abs(screenCenter.x - point.x) < 0.5 &&
            abs(screen.frame.maxY - screenCenter.y - point.y) < 0.5
    }
    // Preserve 15at's short-circuit order; latch the first decisive false
    // rather than resampling after refusal. No logging or extra hit query
    // on the successful path. Latch failure for all subsequent ordinary gates.
    let veto = ContinuousDragTrialVeto()
    var firstRefusal: String? { veto.reason }
    var quietChecks = 0
    var gatePhase = "quiet"
    func refuse(_ reason: String) -> Bool {
        veto.refuse(reason)
    }
    func pointReady() -> Bool {
        guard windowReady() else { return refuse("\(gatePhase).windowReady") }
        guard let point = fixturePoint, let window = fixtureWindow,
              let screen = NSScreen.screens.first,
              let cursor = CGEvent(source: nil)?.location else {
            return refuse("\(gatePhase).pointInputs")
        }
        let dx = abs(cursor.x - point.x)
        let dy = abs(cursor.y - point.y)
        guard dx < 0.5 && dy < 0.5 else {
            return refuse("\(gatePhase).cursorTolerance dx=\(dx) dy=\(dy)")
        }
        let number = window.windowNumber
        let intended = NSPoint(x: point.x, y: screen.frame.maxY - point.y)
        let actual = NSPoint(x: cursor.x, y: screen.frame.maxY - cursor.y)
        guard number > 0 else { return refuse("\(gatePhase).windowNumber") }
        let intendedHit = NSWindow.windowNumber(at: intended, belowWindowWithWindowNumber: 0)
        guard intendedHit == number else {
            return refuse("\(gatePhase).intendedHit positive=\(intendedHit > 0)")
        }
        let actualHit = NSWindow.windowNumber(at: actual, belowWindowWithWindowNumber: 0)
        guard actualHit == number else {
            return refuse("\(gatePhase).actualHit positive=\(actualHit > 0)")
        }
        return true
    }
    func closeFixture() {
        if let window = fixtureWindow {
            window.orderOut(nil)
            window.close()
            fixtureWindow = nil
        }
    }
    defer { closeFixture() }
    var success = false
    var syntheticComplete = false
    var sessionCleanup = false
    if let id, live(), !evidenceFailed, let (bridge, session) = startSession(loop: loop) {
        defer { withExtendedLifetime(session) {} }
        func sessionHealthy() -> Bool {
            bridge.control(.checkpoint, generation: generation)
            return bridge.failure == nil && session.foreign == 0 &&
                session.disabled == 0 && session.beforeBridge == 0 && session.targetOther == 0 && !evidenceFailed
        }
        report("15BA REGISTERED id=\(id) ownerAndTargetSelf=true mask=\(mask)")
        if let screen = NSScreen.screens.first, NSScreen.screens.count == 1,
           screen.frame.origin == .zero, CGDisplayBounds(CGMainDisplayID()).origin == .zero,
           abs(screen.frame.width - CGDisplayBounds(CGMainDisplayID()).width) < 0.5,
           abs(screen.frame.height - CGDisplayBounds(CGMainDisplayID()).height) < 0.5,
           screen.visibleFrame.width >= 440, screen.visibleFrame.height >= 320,
           live(), idleButtons(), sessionHealthy(),
           let cursor = CGEvent(source: nil)?.location {
            // Build around the stationary pointer, never warp it.
            let rect = NSRect(x: cursor.x - 160,
                              y: screen.frame.maxY - cursor.y - 100, width: 320, height: 200)
            if screen.visibleFrame.contains(rect.insetBy(dx: -20, dy: -60)) {
            let window = ObservedWindow(contentRect: rect, styleMask: [.titled, .closable],
                backing: .buffered, defer: false, screen: screen)
            window.isReleasedWhenClosed = false
            window.title = "StageGuard disposable handler fixture"
            window.contentView = fixtureView
            fixtureWindow = window
            observedWindow = window
            app.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            fixtureFrame = window.frame
            let center = window.convertPoint(toScreen: fixtureView.convert(
                NSPoint(x: fixtureView.bounds.midX, y: fixtureView.bounds.midY), to: nil))
            fixturePoint = CGPoint(x: center.x, y: screen.frame.maxY - center.y)
            }
        }
        // Exactly the original fail-fast settle and quiet conjunctions.
        let settled = pump(until: ProcessInfo.processInfo.systemUptime + 1) {
            guard fixtureWindow != nil else { return refuse("settle.fixture") }
            guard live() else { return refuse("settle.processLive") }
            guard idleButtons() else { return refuse("settle.buttons") }
            guard sessionHealthy() else { return refuse("settle.sessionHealth") }
            guard !fixtureView.rejected else { return refuse("settle.viewRejected") }
            guard !receiver.rejected else { return refuse("settle.receiverRejected") }
            return true
        }
        let quiet = settled && pump(until: ProcessInfo.processInfo.systemUptime + 10) {
            quietChecks += 1
            guard pointReady() else { return false }
            guard live() else { return refuse("quiet.processLive") }
            guard idleButtons() else { return refuse("quiet.buttons") }
            guard sessionHealthy() else { return refuse("quiet.sessionHealth") }
            guard session.matched == 0 else { return refuse("quiet.sessionMatched") }
            guard !receiver.rejected else { return refuse("quiet.receiverRejected") }
            guard receiver.received.isEmpty else { return refuse("quiet.receiverReceived") }
            guard !fixtureView.rejected else { return refuse("quiet.viewRejected") }
            guard fixtureView.received.isEmpty else { return refuse("quiet.viewReceived") }
            guard !evidenceFailed else { return refuse("quiet.evidence") }
            return true
        }
        report("15BA FIRST QUIET REFUSAL reason=\(firstRefusal ?? "none") quietChecks=\(quietChecks)")
        report("15BA QUIET settled=\(settled) clean=\(quiet) sampledNotAtomic=true")
        gatePhase = "submission"
        if quiet, let eventSource = CGEventSource(stateID: .privateState),
           let cursor = fixturePoint {
            // Stationary interior point of this fixture only. Never forge source PID.
            let types: [CGEventType] = [.leftMouseDown] + Array(repeating: .leftMouseDragged, count: 12) + [.leftMouseUp]
            let events = types.compactMap { type -> CGEvent? in
                guard let event = CGEvent(mouseEventSource: eventSource, mouseType: type,
                                          mouseCursorPosition: cursor, mouseButton: .left) else { return nil }
                event.flags = []
                event.setIntegerValueField(.eventSourceUserData, value: TrialIdentity.eventTag)
                event.setIntegerValueField(.mouseEventClickState, value: 1)
                return event
            }
            var index = 0
            let end = ProcessInfo.processInfo.systemUptime + 5
            // Sticky veto: a failed pacing check must not be forgotten if
            // the next sample recovers. Only S.run's mandatory prepared up
            // bypasses ordinary admission after an attempted down.
            func admitted() -> Bool {
                guard veto.permitsSubmission else { return false }
                guard ProcessInfo.processInfo.systemUptime < end else { return refuse("submission.deadline") }
                guard pointReady() else { return false }
                guard live() else { return refuse("submission.processLive") }
                guard sessionHealthy() else { return refuse("submission.sessionHealth") }
                guard !receiver.rejected else { return refuse("submission.receiverRejected") }
                guard !fixtureView.rejected else { return refuse("submission.viewRejected") }
                guard !evidenceFailed else { return refuse("submission.evidence") }
                guard syntheticQueue.total == syntheticQueue.ownWindow else { return refuse("submission.queueWindow") }
                guard syntheticQueue.total == syntheticQueue.tagMatches else { return refuse("submission.queueTag") }
                guard syntheticQueue.total == syntheticQueue.sourceMatches else { return refuse("submission.queueSource") }
                return true
            }
            let prepared = events.count == 14 && events.allSatisfy {
                $0.getIntegerValueField(.eventSourceUserData) == TrialIdentity.eventTag
            }
            if prepared {
                var releaseGateCalled = false
                var releaseGateHealthy = false
                var pendingAtRelease = -1
                capturePhase = .synthetic
                let result = S.run(prepared: true, admit: {
                        guard admitted() else { return false }
                        guard idleButtons() else { return refuse("submission.buttons") }
                        return true
                    },
                    begin: {
                        guard admitted() else { return false }
                        bridge.control(.beginSubmission, generation: generation)
                        guard bridge.failure == nil else { return refuse("submission.bridgeBegin") }
                        return true
                    }, admitDrag: {
                        guard admitted() else { return false }
                        guard receiver.received.count == receiver.attempted.count else { return refuse("submission.pendingReceipt") }
                        return true
                    }, admitRelease: {
                        releaseGateCalled = true
                        pendingAtRelease = receiver.attempted.count - receiver.received.count
                        releaseGateHealthy = admitted()
                        return releaseGateHealthy
                    }, record: { kind in
                        guard admitted() else { return false }
                        bridge.control(.post(kind), generation: generation)
                        guard bridge.failure == nil else { return refuse("submission.bridgeRecord") }
                        return true
                    }, submit: { kind in
                        // Mandatory release always uses preallocated up, even on rejection.
                        let event = kind == .up ? events[13] : events[index]
                        receiver.attempted.append(kind)
                        fixtureView.attempted.append(kind)
                        // Session posting is coordinate-routed, not PID constrained.
                        // Mandatory up remains at original stationary point on veto.
                        if kind == .up { session.releaseAttempted = true }
                        event.post(tap: .cgSessionEventTap)
                        index += 1
                    }, pace: {
                        _ = pump(until: ProcessInfo.processInfo.systemUptime + 0.15) { admitted() }
                    }, finish: {
                        guard admitted() else { return false }
                        bridge.control(.finishSubmission, generation: generation)
                        guard bridge.failure == nil else { return refuse("submission.bridgeFinish") }
                        return true
                    }, cancel: {
                        receiver.rejected = true
                        bridge.control(.cancel, generation: generation)
                    })
                report("15BA FIRST SUBMISSION REFUSAL reason=\(firstRefusal ?? "none")")
                gatePhase = "drain"
                let drained = pump(until: ProcessInfo.processInfo.systemUptime + 1.1) {
                    guard veto.permitsSubmission else { return false }
                    guard pointReady() else { return false }
                    guard live() else { return refuse("drain.processLive") }
                    guard sessionHealthy() else { return refuse("drain.sessionHealth") }
                    guard !fixtureView.rejected else { return refuse("drain.viewRejected") }
                    guard !evidenceFailed else { return refuse("drain.evidence") }
                    return true
                }
                // No further submission path after S.run returns. If normal
                // drain failed, retain the fixture and observers for a bounded
                // observation-only interval. Do not reopen ordinary admission,
                // clear the latch, or treat fallback observation as clean drain.
                var fallbackCompleted = false
                let fallbackRan = !drained && veto.observeAfterRelease(result) {
                    fallbackCompleted = pump(until: ProcessInfo.processInfo.systemUptime + 1.1) { true }
                }
                report("15BA RELEASE OBSERVATION attempted=\(result.releaseAttempted) fallbackRan=\(fallbackRan) fallbackCompleted=\(fallbackCompleted) processSelf=\(receiver.releaseSelf) sessionSelf=\(session.releaseSelf) sessionOther=\(session.releaseOther) viewOwn=\(fixtureView.releaseOwn)")
                report("15BA FIRST FINAL REFUSAL reason=\(firstRefusal ?? "none")")
                capturePhase = .inactive
                syntheticQueue.reportLine("synthetic", "queue")
                syntheticWindow.reportLine("synthetic", "window")
                let submitted = result.result == .submitted
                let attemptedExact = result.attempted == P.sequence
                let receivedExact = receiver.received == P.sequence
                let combinedIdle = [CGMouseButton.left, .right, .center].allSatisfy {
                    !CGEventSource.buttonState(.combinedSessionState, button: $0)
                }
                let hidIdle = [CGMouseButton.left, .right, .center].allSatisfy {
                    !CGEventSource.buttonState(.hidSystemState, button: $0)
                }
                let finalLive = live()
                let fixtureReady = windowReady()
                let handlerExact = fixtureView.received == P.sequence && !fixtureView.rejected
                let boundaryExact = [syntheticQueue, syntheticWindow].allSatisfy {
                    $0.total == 14 && $0.kinds == P.sequence && $0.tagMatches == 14 &&
                    $0.sourceMatches == 14 && $0.ownWindow == 14 && $0.cgMissing == 0
                }
                report("15BA BOUNDARY EXACT \(boundaryExact)")
                report("15BA GATES releaseGateCalled=\(releaseGateCalled) releaseGateHealthy=\(releaseGateHealthy) pendingAtRelease=\(pendingAtRelease) submission=\(result.result) attemptedExact=\(attemptedExact) receivedExact=\(receivedExact) rejected=\(receiver.rejected) drained=\(drained) combinedIdle=\(combinedIdle) hidIdle=\(hidIdle) finalLive=\(finalLive) fixtureReady=\(fixtureReady) evidenceHealthy=\(!evidenceFailed)")
                success = veto.permitsSubmission && submitted && attemptedExact && receivedExact && !receiver.rejected &&
                    drained && combinedIdle && hidIdle && finalLive && fixtureReady && !evidenceFailed
                report("15BA DELIVERY attempted=\(receiver.attempted.count) received=\(receiver.received.count) exact=\(success) releaseAttempted=\(result.releaseAttempted) unexpected=\(receiver.unexpected) disabled=\(receiver.disabled) tagMismatch=\(receiver.tagMismatch) sourceMismatch=\(receiver.sourceMismatch) targetMismatch=\(receiver.targetMismatch) orderMismatch=\(receiver.orderMismatch)")
                report("15BA HANDLER received=\(fixtureView.received.count) exact=\(handlerExact) foreign=\(fixtureView.foreign) identityMismatch=\(fixtureView.identityMismatch) tagMismatch=\(fixtureView.handlerTagMismatch) sourceMismatch=\(fixtureView.handlerSourceMismatch) orderMismatch=\(fixtureView.orderMismatch) geometryMismatch=\(fixtureView.geometryMismatch)")
                syntheticComplete = success
                success = success && handlerExact && boundaryExact
            } else {
                report("15BA BLOCKED: event preparation")
            }
        }
        if bridge.phase == .draining {
            bridge.control(.closeDrain, generation: generation)
        }
        let full = session.matched == 14 && bridge.phase == .verifying && bridge.failure == nil
        let none = session.matched == 0 && bridge.failure == .drain
        let contrast = session.foreign == 0 && session.disabled == 0 && session.beforeBridge == 0 && (full || none)
        report("15BA SESSION matched=\(session.matched) foreign=\(session.foreign) disabled=\(session.disabled) beforeBridge=\(session.beforeBridge) targetSelf=\(session.targetSelf) targetOther=\(session.targetOther) phase=\(bridge.phase) failure=\(String(describing: bridge.failure)) route=\(full ? "visible" : (none ? "notObserved" : "incomplete"))")
        // No membership/restoration assertion: this is not a recovery test.
        if bridge.failure == nil { bridge.control(.cancel, generation: generation) }
        let retired = bridge.retire(generation: generation)
        let sessionRetired = retired.portInvalidated && retired.sourceRemoved &&
            retired.registrationAbsent && bridge.cleanupConfirmed && !bridge.evidenceComplete
        report("15BA SESSION RETIRED portInvalidated=\(retired.portInvalidated) sourceRemoved=\(retired.sourceRemoved) registrationAbsent=\(retired.registrationAbsent) cleanupConfirmed=\(bridge.cleanupConfirmed) evidenceComplete=\(bridge.evidenceComplete)")
        sessionCleanup = sessionRetired
        syntheticComplete = syntheticComplete && contrast && full
        success = success && contrast && full && sessionRetired && session.targetOther == 0
    } else {
        report("15BA BLOCKED: observer setup or registration")
    }
    CGEvent.tapEnable(tap: port, enable: false)
    CFRunLoopRemoveSource(loop, source, .defaultMode)
    CFMachPortInvalidate(port)
    let invalidated = !CFMachPortIsValid(port)
    let removed = !CFRunLoopContainsSource(loop, source, .defaultMode)
    var absent = false
    if let id {
        let end = ProcessInfo.processInfo.systemUptime + 0.5
        repeat {
            absent = R.retirementObserved(rows: R.snapshot(), id: id, portInvalidated: invalidated, sourceRemoved: removed)
            if absent { break }
            Thread.sleep(forTimeInterval: 0.05)
        } while ProcessInfo.processInfo.systemUptime < end
    }
    report("15BA RETIRED portInvalidated=\(invalidated) sourceRemoved=\(removed) registrationAbsent=\(absent)")
    closeFixture()
    let fixtureClosed = app.windows.allSatisfy { !$0.isVisible }
    report("15BA WINDOW closed=\(fixtureClosed) focusRestorationNotProven=true")
    if success && invalidated && removed && absent && fixtureClosed && !evidenceFailed {
        report("15BA PASS: guarded stationary session-route fixture delivery only")
        return evidenceFailed ? 2 : 0
    }
    report("15BA RESULT syntheticHandlerPass=\(success) syntheticTapPass=\(syntheticComplete) retirement=\(sessionCleanup && invalidated && removed && absent) fixtureClosed=\(fixtureClosed)")
    report("15BA BLOCKED: guarded session delivery or retirement incomplete")
    return 2
}
exit(experiment())
