import Foundation
import CoreGraphics
import CoreFoundation
import Darwin
import AppKit

// Experimental AppKit handler contrast; own-PID posting only, never session.
// Preparation does not launch or grant permissions. A separate runtime assignment
// must authorize the disposable window, focus effects and exact arm directory.
private typealias P = ContinuousDragObservationPolicy
private typealias S = ContinuousDragSubmission
private typealias R = ContinuousDragRegistration
private let pid = ProcessInfo.processInfo.processIdentifier
private let tag = Int64.random(in: 1...Int64.max)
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
    var orderMismatch = 0
    func receive(_ type: CGEventType, event: CGEvent) {
        switch ContinuousDragNativeIngress.classify(type, event: event) {
        case .receipt(let kind, let observedTag, let observedPID):
            let tagOK = observedTag == tag
            let sourceOK = observedPID == Int64(pid)
            let targetOK = event.getIntegerValueField(.eventTargetUnixProcessID) == Int64(pid)
            let orderOK = received.count < attempted.count && kind == attempted[received.count]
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
    func receive(_ type: CGEventType, event: CGEvent) {
        guard let bridge else { beforeBridge += 1; return }
        switch Bridge.classify(type, event: event) {
        case .receipt(let kind, let observedTag, let observedPID):
            if observedTag == tag && observedPID == Int64(pid) &&
                matched < P.sequence.count && kind == P.sequence[matched] {
                matched += 1
                if event.getIntegerValueField(.eventTargetUnixProcessID) == Int64(pid) {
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
    guard let before = R.snapshot() else { report("15AL BLOCKED: session baseline"); return nil }
    let receiver = SessionReceiver()
    guard let port = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap,
        place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: P.requiredMask, callback: { _, type, event, context in
            if let context {
                Unmanaged<SessionReceiver>.fromOpaque(context).takeUnretainedValue().receive(type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(receiver).toOpaque()) else {
        report("15AL BLOCKED: session tap create"); return nil
    }
    guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
        CFMachPortInvalidate(port)
        report("15AL BLOCKED: session source; invalidated=\(!CFMachPortIsValid(port))")
        return nil
    }
    CFRunLoopAddSource(loop, source, .commonModes)
    CGEvent.tapEnable(tap: port, enable: true)
    let identity = R.identify(before: before, after: R.snapshot(), owner: pid)
    guard case .identity(let id) = identity,
          let bridge = Bridge(port: port, source: source, before: before, generation: generation,
            tag: tag, deadline: ProcessInfo.processInfo.systemUptime + 25,
            drainDuration: 1, attachmentMode: .commonModes, requiredModes: [.defaultMode]) else {
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(loop, source, .commonModes)
        CFMachPortInvalidate(port)
        report("15AL BLOCKED: session bridge init; invalidated=\(!CFMachPortIsValid(port)) sourceRemoved=\(!CFRunLoopContainsSource(loop, source, .commonModes) && !CFRunLoopContainsSource(loop, source, .defaultMode))")
        return nil
    }
    receiver.bridge = bridge
    report("15AL SESSION REGISTERED id=\(id) mask=\(P.requiredMask) common=true default=true")
    return (bridge, receiver)
}

// LaunchServices app launch, rather than executing the app binary under Terminal.
// Log only category counts and lifecycle facts in a new, owner-only file.
private var evidence: FileHandle?
private var evidenceFailed = false
private func openEvidence() -> Bool {
    let path = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("sg15al-preparation/lifecycle.log").path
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
            if cg.getIntegerValueField(.eventSourceUserData) == tag { tagMatches += 1 }
            if cg.getIntegerValueField(.eventSourceUnixProcessID) == Int64(pid) { sourceMatches += 1 }
        } else { cgMissing += 1 }
        if let target = event.window {
            if target === window { ownWindow += 1 } else { otherWindow += 1 }
        } else { noWindow += 1 }
    }
    func reportLine(_ phase: String, _ boundary: String) {
        report("15AL BOUNDARY phase=\(phase) layer=\(boundary) total=\(total) tag=\(tagMatches) source=\(sourceMatches) cgMissing=\(cgMissing) ownWindow=\(ownWindow) noWindow=\(noWindow) otherWindow=\(otherWindow) order=\(kinds.map { String(describing: $0) }.joined(separator: ","))")
    }
}
private let syntheticQueue = BoundaryCounts()
private let syntheticWindow = BoundaryCounts()
private let controlQueue = BoundaryCounts()
private let controlWindow = BoundaryCounts()
private let controlView = BoundaryCounts()
private enum CapturePhase { case inactive, synthetic, control }
private var capturePhase = CapturePhase.inactive
private weak var observedWindow: NSWindow?
private final class ObservedWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        switch capturePhase {
        case .inactive: break
        case .synthetic: syntheticWindow.observe(event, window: self)
        case .control: controlWindow.observe(event, window: self)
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
                case .control: controlQueue.observe(event, window: observedWindow)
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
    var orderMismatch = 0
    var geometryMismatch = 0
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { observe(.down, event) }
    override func mouseDragged(with event: NSEvent) { observe(.drag, event) }
    override func mouseUp(with event: NSEvent) { observe(.up, event) }
    private func observe(_ kind: P.Mouse, _ event: NSEvent) {
        if capturePhase == .control {
            controlView.observe(event, window: window)
            return
        }
        guard let expectedWindow = window, event.window === expectedWindow,
              let cg = event.cgEvent else { foreign += 1; rejected = true; return }
        let identityOK = cg.getIntegerValueField(.eventSourceUserData) == tag &&
            cg.getIntegerValueField(.eventSourceUnixProcessID) == Int64(pid)
        let orderOK = received.count < attempted.count && kind == attempted[received.count]
        let geometryOK = bounds.contains(convert(event.locationInWindow, from: nil))
        if !identityOK { identityMismatch += 1 }
        if !orderOK { orderMismatch += 1 }
        if !geometryOK { geometryMismatch += 1 }
        guard identityOK, orderOK, geometryOK else { rejected = true; return }
        received.append(kind)
    }
}

private func experiment() -> Int32 {
    let fm = FileManager.default
    let work = fm.homeDirectoryForCurrentUser.appendingPathComponent("sg15al-preparation")
    let arm = work.appendingPathComponent("runtime-arm")
    var isDirectory: ObjCBool = false
    // This preparation assignment does not create the arm directory.
    guard Bundle.main.bundleIdentifier == "local.stageguard.dispatchcontrast",
          Thread.isMainThread, fm.fileExists(atPath: arm.path, isDirectory: &isDirectory),
          isDirectory.boolValue else { return 2 }
    guard openEvidence() else { return 2 }
    defer { try? evidence?.close() }
    report("15AL START pid=\(pid) target=self route=processDirected")
    let app = NSApplication.shared
    // LSUIElement supplies the initial policy. Do not demand a redundant
    // transition or request a different policy if the actual state is wrong.
    report("15AL INITIAL policy=\(app.activationPolicy().rawValue) accessory=\(app.activationPolicy() == .accessory) windows=\(app.windows.count) active=\(app.isActive)")
    guard app.activationPolicy() == .accessory, app.windows.isEmpty, !app.isActive, !evidenceFailed else {
        report("15AL BLOCKED: initial accessory/windowless/inactive state unavailable")
        return 2
    }
    app.finishLaunching()
    let initialized = app.activationPolicy() == .accessory && app.windows.isEmpty && !app.isActive
    report("15AL AFTER_FINISH policy=\(app.activationPolicy().rawValue) accessory=\(app.activationPolicy() == .accessory) windows=\(app.windows.count) active=\(app.isActive)")
    let listen = CGPreflightListenEventAccess()
    let post = CGPreflightPostEventAccess()
    report("15AL APPKIT initialized=\(initialized) windows=\(app.windows.count) listen=\(listen) post=\(post)")
    guard initialized, listen, post, !evidenceFailed,
          let before = R.snapshot(), !before.contains(where: { $0.owner == pid }) else {
        report("15AL BLOCKED: initialization, native preflight or owner baseline")
        return 2
    }
    let receiver = Receiver()
    defer { withExtendedLifetime(receiver) {} }
    guard let port = CGEvent.tapCreateForPid(pid: pid, place: .tailAppendEventTap,
        options: .listenOnly, eventsOfInterest: mask,
        callback: { _, type, event, context in
            if let context {
                Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue().receive(type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(receiver).toOpaque()) else {
        report("15AL BLOCKED: process tap create")
        return 2
    }
    guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
        CFMachPortInvalidate(port)
        report("15AL BLOCKED: source create; portInvalidated=\(!CFMachPortIsValid(port))")
        return 2
    }
    let loop = CFRunLoopGetMain()!
    CFRunLoopAddSource(loop, source, .defaultMode)
    CGEvent.tapEnable(tap: port, enable: true)
    let priorIDs = Set(before.map(\.id))
    let newRows = R.snapshot()?.filter { $0.owner == pid && $0.target == pid &&
        $0.listenOnly && !priorIDs.contains($0.id) } ?? []
    let id = newRows.count == 1 ? newRows.first?.id : nil
    func live() -> Bool {
        guard let id, let rows = R.snapshot(),
              let row = rows.first(where: { $0.id == id }) else { return false }
        return row.owner == pid && row.target == pid && row.listenOnly &&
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
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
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
                session.disabled == 0 && session.beforeBridge == 0 && !evidenceFailed
        }
        report("15AL REGISTERED id=\(id) ownerAndTargetSelf=true mask=\(mask)")
        if let screen = NSScreen.screens.first, NSScreen.screens.count == 1,
           screen.frame.origin == .zero, CGDisplayBounds(CGMainDisplayID()).origin == .zero,
           abs(screen.frame.width - CGDisplayBounds(CGMainDisplayID()).width) < 0.5,
           abs(screen.frame.height - CGDisplayBounds(CGMainDisplayID()).height) < 0.5,
           screen.visibleFrame.width >= 440, screen.visibleFrame.height >= 320,
           live(), idleButtons(), sessionHealthy() {
            let rect = NSRect(x: screen.visibleFrame.midX - 160,
                              y: screen.visibleFrame.midY - 100, width: 320, height: 200)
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
        // Allow activation to settle without accepting any foreign input.
        let settled = pump(until: ProcessInfo.processInfo.systemUptime + 1) {
            fixtureWindow != nil && live() && idleButtons() && sessionHealthy() &&
                !fixtureView.rejected && !receiver.rejected
        }
        let quiet = settled && pump(until: ProcessInfo.processInfo.systemUptime + 10) {
            windowReady() && live() && idleButtons() && sessionHealthy() &&
                session.matched == 0 && !receiver.rejected && receiver.received.isEmpty &&
                !fixtureView.rejected && fixtureView.received.isEmpty && !evidenceFailed
        }
        report("15AL QUIET clean=\(quiet) scope=dualObserved fixtureReady=\(windowReady())")
        if quiet, let eventSource = CGEventSource(stateID: .privateState),
           let cursor = fixturePoint {
            // Stationary interior point of this fixture only. Never forge source PID.
            let types: [CGEventType] = [.leftMouseDown] + Array(repeating: .leftMouseDragged, count: 12) + [.leftMouseUp]
            let events = types.compactMap { type -> CGEvent? in
                guard let event = CGEvent(mouseEventSource: eventSource, mouseType: type,
                                          mouseCursorPosition: cursor, mouseButton: .left) else { return nil }
                event.flags = []
                event.setIntegerValueField(.eventSourceUserData, value: tag)
                event.setIntegerValueField(.mouseEventClickState, value: 1)
                return event
            }
            var index = 0
            let end = ProcessInfo.processInfo.systemUptime + 5
            func admitted() -> Bool {
                ProcessInfo.processInfo.systemUptime < end && windowReady() && live() && sessionHealthy() && !receiver.rejected && !fixtureView.rejected && !evidenceFailed
            }
            let prepared = events.count == 14 && events.allSatisfy {
                $0.getIntegerValueField(.eventSourceUserData) == tag
            }
            if prepared {
                var releaseGateCalled = false
                var releaseGateHealthy = false
                var pendingAtRelease = -1
                capturePhase = .synthetic
                let result = S.run(prepared: true, admit: { admitted() && idleButtons() },
                    begin: {
                        guard admitted() else { return false }
                        bridge.control(.beginSubmission, generation: generation)
                        return bridge.failure == nil
                    }, admitDrag: {
                        admitted() && receiver.received.count == receiver.attempted.count
                    }, admitRelease: {
                        releaseGateCalled = true
                        pendingAtRelease = receiver.attempted.count - receiver.received.count
                        releaseGateHealthy = admitted()
                        return releaseGateHealthy
                    }, record: { kind in
                        guard admitted() else { return false }
                        bridge.control(.post(kind), generation: generation)
                        return bridge.failure == nil
                    }, submit: { kind in
                        // Mandatory release always uses preallocated up, even on rejection.
                        let event = kind == .up ? events[13] : events[index]
                        receiver.attempted.append(kind)
                        fixtureView.attempted.append(kind)
                        event.postToPid(pid)
                        index += 1
                    }, pace: {
                        _ = pump(until: ProcessInfo.processInfo.systemUptime + 0.15) { admitted() }
                    }, finish: {
                        guard admitted() else { return false }
                        bridge.control(.finishSubmission, generation: generation)
                        return bridge.failure == nil
                    }, cancel: {
                        receiver.rejected = true
                        bridge.control(.cancel, generation: generation)
                    })
                let drained = pump(until: ProcessInfo.processInfo.systemUptime + 1.1) {
                    windowReady() && live() && sessionHealthy() && !fixtureView.rejected && !evidenceFailed
                }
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
                report("15AL GATES releaseGateCalled=\(releaseGateCalled) releaseGateHealthy=\(releaseGateHealthy) pendingAtRelease=\(pendingAtRelease) submission=\(result.result) attemptedExact=\(attemptedExact) receivedExact=\(receivedExact) rejected=\(receiver.rejected) drained=\(drained) combinedIdle=\(combinedIdle) hidIdle=\(hidIdle) finalLive=\(finalLive) fixtureReady=\(fixtureReady) evidenceHealthy=\(!evidenceFailed)")
                success = submitted && attemptedExact && receivedExact && !receiver.rejected &&
                    drained && combinedIdle && hidIdle && finalLive && fixtureReady && !evidenceFailed
                report("15AL DELIVERY attempted=\(receiver.attempted.count) received=\(receiver.received.count) exact=\(success) releaseAttempted=\(result.releaseAttempted) unexpected=\(receiver.unexpected) disabled=\(receiver.disabled) tagMismatch=\(receiver.tagMismatch) sourceMismatch=\(receiver.sourceMismatch) targetMismatch=\(receiver.targetMismatch) orderMismatch=\(receiver.orderMismatch)")
                report("15AL HANDLER received=\(fixtureView.received.count) exact=\(handlerExact) foreign=\(fixtureView.foreign) identityMismatch=\(fixtureView.identityMismatch) orderMismatch=\(fixtureView.orderMismatch) geometryMismatch=\(fixtureView.geometryMismatch)")
                syntheticComplete = success
                success = success && handlerExact
            } else {
                report("15AL BLOCKED: event preparation")
            }
        }
        if bridge.phase == .draining {
            bridge.control(.closeDrain, generation: generation)
        }
        let full = session.matched == 14 && bridge.phase == .verifying && bridge.failure == nil
        let none = session.matched == 0 && bridge.failure == .drain
        let contrast = session.foreign == 0 && session.disabled == 0 && session.beforeBridge == 0 && (full || none)
        report("15AL SESSION matched=\(session.matched) foreign=\(session.foreign) disabled=\(session.disabled) beforeBridge=\(session.beforeBridge) targetSelf=\(session.targetSelf) targetOther=\(session.targetOther) phase=\(bridge.phase) failure=\(String(describing: bridge.failure)) route=\(full ? "visible" : (none ? "notObserved" : "incomplete"))")
        // No membership/restoration assertion: this is not a recovery test.
        if bridge.failure == nil { bridge.control(.cancel, generation: generation) }
        let retired = bridge.retire(generation: generation)
        let sessionRetired = retired.portInvalidated && retired.sourceRemoved &&
            retired.registrationAbsent && bridge.cleanupConfirmed && !bridge.evidenceComplete
        report("15AL SESSION RETIRED portInvalidated=\(retired.portInvalidated) sourceRemoved=\(retired.sourceRemoved) registrationAbsent=\(retired.registrationAbsent) cleanupConfirmed=\(bridge.cleanupConfirmed) evidenceComplete=\(bridge.evidenceComplete)")
        sessionCleanup = sessionRetired
        syntheticComplete = syntheticComplete && contrast && full
        success = success && contrast && full && sessionRetired
    } else {
        report("15AL BLOCKED: observer setup or registration")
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
    report("15AL RETIRED portInvalidated=\(invalidated) sourceRemoved=\(removed) registrationAbsent=\(absent)")
    // Positive control only after all synthetic input and observer retirement.
    // An ordinary tester click on our blank content is the sole stimulus.
    // Do not post or synthesize any event for this control.
    var controlExact = false
    if syntheticComplete && sessionCleanup && invalidated && removed && absent &&
        windowReady() && idleButtons() && !evidenceFailed, let window = fixtureWindow {
        capturePhase = .control
        window.title = "CONTROL READY - click blank center once"
        report("15AL CONTROL READY: one ordinary click inside blank fixture; no drag")
        let limit = ProcessInfo.processInfo.systemUptime + 20
        while ProcessInfo.processInfo.systemUptime < limit && windowReady() &&
            !evidenceFailed && controlView.total < 2 {
            _ = pump(until: min(limit, ProcessInfo.processInfo.systemUptime + 0.05)) {
                windowReady() && !evidenceFailed
            }
        }
        // Observe a short quiet tail for duplicate mouse events.
        _ = pump(until: ProcessInfo.processInfo.systemUptime + 0.3) { windowReady() && !evidenceFailed }
        capturePhase = .inactive
        for (name, count) in [("queue", controlQueue), ("window", controlWindow), ("view", controlView)] {
            count.reportLine("control", name)
        }
        let pair: [P.Mouse] = [.down, .up]
        controlExact = [controlQueue, controlWindow, controlView].allSatisfy {
            $0.total == 2 && $0.kinds == pair && $0.ownWindow == 2 &&
            $0.tagMatches == 0 && $0.sourceMatches == 0
        } && idleButtons() && windowReady() && !evidenceFailed
        report("15AL CONTROL exact=\(controlExact)")
    } else {
        report("15AL CONTROL skipped: synthetic or retirement prerequisites incomplete")
    }
    closeFixture()
    let fixtureClosed = app.windows.allSatisfy { !$0.isVisible }
    report("15AL WINDOW closed=\(fixtureClosed) focusRestorationNotProven=true")
    if success && controlExact && invalidated && removed && absent && fixtureClosed && !evidenceFailed {
        report("15AL PASS: own-PID stationary fixture handler delivery with ordinary click control")
        return evidenceFailed ? 2 : 0
    }
    report("15AL RESULT syntheticHandlerPass=\(success) syntheticTapPass=\(syntheticComplete) controlExact=\(controlExact) retirement=\(sessionCleanup && invalidated && removed && absent) fixtureClosed=\(fixtureClosed)")
    report("15AL BLOCKED: handler delivery, control or retirement incomplete")
    return 2
}
exit(experiment())
