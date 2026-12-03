import Foundation
import CoreGraphics
import CoreFoundation
import Darwin
import AppKit

// Dual-observer visibility contrast; posts exclusively to own PID, never to session.
// No windows, AX actions, other target PID, session posting, or permission requests.
// A future separately authorized runtime helper must create the exact arm directory.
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
    guard let before = R.snapshot() else { report("15AA BLOCKED: session baseline"); return nil }
    let receiver = SessionReceiver()
    guard let port = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap,
        place: .tailAppendEventTap, options: .listenOnly,
        eventsOfInterest: P.requiredMask, callback: { _, type, event, context in
            if let context {
                Unmanaged<SessionReceiver>.fromOpaque(context).takeUnretainedValue().receive(type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(receiver).toOpaque()) else {
        report("15AA BLOCKED: session tap create"); return nil
    }
    guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
        CFMachPortInvalidate(port)
        report("15AA BLOCKED: session source; invalidated=\(!CFMachPortIsValid(port))")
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
        report("15AA BLOCKED: session bridge init; invalidated=\(!CFMachPortIsValid(port)) sourceRemoved=\(!CFRunLoopContainsSource(loop, source, .commonModes) && !CFRunLoopContainsSource(loop, source, .defaultMode))")
        return nil
    }
    receiver.bridge = bridge
    report("15AA SESSION REGISTERED id=\(id) mask=\(P.requiredMask) common=true default=true")
    return (bridge, receiver)
}

// LaunchServices app launch, rather than executing the app binary under Terminal.
// Log only category counts and lifecycle facts in a new, owner-only file.
private var evidence: FileHandle?
private var evidenceFailed = false
private func openEvidence() -> Bool {
    let path = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("sg15aa-preparation/lifecycle.log").path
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
private func pump(until deadline: TimeInterval, check: () -> Bool) -> Bool {
    while ProcessInfo.processInfo.systemUptime < deadline {
        guard check() else { return false }
        let remaining = deadline - ProcessInfo.processInfo.systemUptime
        if remaining > 0 {
            _ = CFRunLoopRunInMode(.defaultMode, min(0.05, remaining), false)
        }
    }
    return check()
}

private func experiment() -> Int32 {
    let fm = FileManager.default
    let work = fm.homeDirectoryForCurrentUser.appendingPathComponent("sg15aa-preparation")
    let arm = work.appendingPathComponent("runtime-arm")
    var isDirectory: ObjCBool = false
    // This preparation assignment does not create the arm directory.
    guard Bundle.main.bundleIdentifier == "local.stageguard.routecontrast",
          Thread.isMainThread, fm.fileExists(atPath: arm.path, isDirectory: &isDirectory),
          isDirectory.boolValue else { return 2 }
    guard openEvidence() else { return 2 }
    defer { try? evidence?.close() }
    report("15AA START pid=\(pid) target=self route=processDirected")
    let app = NSApplication.shared
    guard app.setActivationPolicy(.prohibited) else {
        report("15AA BLOCKED: prohibited activation policy refused")
        return 2
    }
    app.finishLaunching()
    let initialized = app.activationPolicy() == .prohibited && app.windows.isEmpty
    let listen = CGPreflightListenEventAccess()
    let post = CGPreflightPostEventAccess()
    report("15AA APPKIT initialized=\(initialized) windows=\(app.windows.count) listen=\(listen) post=\(post)")
    guard initialized, listen, post, !evidenceFailed,
          let before = R.snapshot(), !before.contains(where: { $0.owner == pid }) else {
        report("15AA BLOCKED: initialization, native preflight or owner baseline")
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
        report("15AA BLOCKED: process tap create")
        return 2
    }
    guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
        CFMachPortInvalidate(port)
        report("15AA BLOCKED: source create; portInvalidated=\(!CFMachPortIsValid(port))")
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
    var success = false
    if let id, live(), !evidenceFailed, let (bridge, session) = startSession(loop: loop) {
        defer { withExtendedLifetime(session) {} }
        func sessionHealthy() -> Bool {
            bridge.control(.checkpoint, generation: generation)
            return bridge.failure == nil && session.foreign == 0 &&
                session.disabled == 0 && session.beforeBridge == 0 && !evidenceFailed
        }
        report("15AA REGISTERED id=\(id) ownerAndTargetSelf=true mask=\(mask)")
        let quiet = pump(until: ProcessInfo.processInfo.systemUptime + 10) {
            live() && idleButtons() && sessionHealthy() && session.matched == 0 && !receiver.rejected && receiver.received.isEmpty && !evidenceFailed
        }
        report("15AA QUIET clean=\(quiet) scope=dualObserved")
        if quiet, let eventSource = CGEventSource(stateID: .privateState),
           let cursor = CGEvent(source: nil)?.location {
            // No coordinate displacement; no UI target. Do not forge source PID.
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
                ProcessInfo.processInfo.systemUptime < end && app.activationPolicy() == .prohibited && app.windows.isEmpty && live() && sessionHealthy() && !receiver.rejected && !evidenceFailed
            }
            let prepared = events.count == 14 && events.allSatisfy {
                $0.getIntegerValueField(.eventSourceUserData) == tag
            }
            if prepared {
                var releaseGateCalled = false
                var releaseGateHealthy = false
                var pendingAtRelease = -1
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
                    live() && sessionHealthy() && !evidenceFailed
                }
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
                let windowless = app.activationPolicy() == .prohibited && app.windows.isEmpty
                report("15AA GATES releaseGateCalled=\(releaseGateCalled) releaseGateHealthy=\(releaseGateHealthy) pendingAtRelease=\(pendingAtRelease) submission=\(result.result) attemptedExact=\(attemptedExact) receivedExact=\(receivedExact) rejected=\(receiver.rejected) drained=\(drained) combinedIdle=\(combinedIdle) hidIdle=\(hidIdle) finalLive=\(finalLive) windowless=\(windowless) evidenceHealthy=\(!evidenceFailed)")
                success = submitted && attemptedExact && receivedExact && !receiver.rejected &&
                    drained && combinedIdle && hidIdle && finalLive && windowless && !evidenceFailed
                report("15AA DELIVERY attempted=\(receiver.attempted.count) received=\(receiver.received.count) exact=\(success) releaseAttempted=\(result.releaseAttempted) unexpected=\(receiver.unexpected) disabled=\(receiver.disabled) tagMismatch=\(receiver.tagMismatch) sourceMismatch=\(receiver.sourceMismatch) targetMismatch=\(receiver.targetMismatch) orderMismatch=\(receiver.orderMismatch)")
            } else {
                report("15AA BLOCKED: event preparation")
            }
        }
        if bridge.phase == .draining {
            bridge.control(.closeDrain, generation: generation)
        }
        let full = session.matched == 14 && bridge.phase == .verifying && bridge.failure == nil
        let none = session.matched == 0 && bridge.failure == .drain
        let contrast = session.foreign == 0 && session.disabled == 0 && session.beforeBridge == 0 && (full || none)
        report("15AA SESSION matched=\(session.matched) foreign=\(session.foreign) disabled=\(session.disabled) beforeBridge=\(session.beforeBridge) targetSelf=\(session.targetSelf) targetOther=\(session.targetOther) phase=\(bridge.phase) failure=\(String(describing: bridge.failure)) route=\(full ? "visible" : (none ? "notObserved" : "incomplete"))")
        // No membership/restoration assertion: this is not a recovery test.
        if bridge.failure == nil { bridge.control(.cancel, generation: generation) }
        let retired = bridge.retire(generation: generation)
        let sessionRetired = retired.portInvalidated && retired.sourceRemoved &&
            retired.registrationAbsent && bridge.cleanupConfirmed && !bridge.evidenceComplete
        report("15AA SESSION RETIRED portInvalidated=\(retired.portInvalidated) sourceRemoved=\(retired.sourceRemoved) registrationAbsent=\(retired.registrationAbsent) cleanupConfirmed=\(bridge.cleanupConfirmed) evidenceComplete=\(bridge.evidenceComplete)")
        success = success && contrast && sessionRetired
    } else {
        report("15AA BLOCKED: observer setup or registration")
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
    report("15AA RETIRED portInvalidated=\(invalidated) sourceRemoved=\(removed) registrationAbsent=\(absent)")
    if success && invalidated && removed && absent && app.windows.isEmpty && !evidenceFailed {
        report("15AA PASS: own-PID delivery and annotated-observer route contrast only")
        return evidenceFailed ? 2 : 0
    }
    report("15AA BLOCKED: route contrast or retirement incomplete")
    return 2
}
exit(experiment())
