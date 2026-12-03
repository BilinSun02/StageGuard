import Foundation
import CoreGraphics
import CoreFoundation
import Darwin

// Disposable listen-only bridge veto trial; no event posting or StageGuard calls.
private typealias Bridge = ContinuousDragNativeIngress
private typealias P = ContinuousDragObservationPolicy
private let generation: UInt64 = 1 // Local diagnostic generation, not StageGuard's.
private final class Receiver {
    var bridge: Bridge?
    var keyboard = 0
    var pointer = 0
    var scroll = 0
    var disabled = 0
    var beforeBridge = 0
    var firstKind: String?
    var firstFailure: P.Failure?
    var maxCallbackSeconds: TimeInterval = 0
    var total: Int { keyboard + pointer + scroll + disabled }
    var summary: String {
        "keyboard=\(keyboard) pointer=\(pointer) scroll=\(scroll) disabled=\(disabled)"
    }
    func receive(_ type: CGEventType, event: CGEvent) {
        let start = ProcessInfo.processInfo.systemUptime
        defer { maxCallbackSeconds = max(maxCallbackSeconds, ProcessInfo.processInfo.systemUptime - start) }
        let kind: String
        switch type {
        case .keyDown, .keyUp, .flagsChanged: keyboard += 1; kind = "keyboard"
        case .scrollWheel: scroll += 1; kind = "scroll"
        case .tapDisabledByTimeout, .tapDisabledByUserInput: disabled += 1; kind = "disabled"
        default: pointer += 1; kind = "pointer"
        }
        guard let bridge else { beforeBridge += 1; return }
        bridge.callback(type, event: event, generation: generation)
        if firstKind == nil {
            firstKind = kind
            firstFailure = bridge.failure
        }
    }
}
// LaunchServices app launch, rather than executing the app binary under Terminal.
// Log only category counts and lifecycle facts in a new, owner-only file.
private var evidence: FileHandle?
private var evidenceFailed = false
private func openEvidence() -> Bool {
    let path = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("sg15r-preparation/lifecycle.log").path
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
    typealias R = ContinuousDragRegistration
    guard openEvidence() else { return 2 }
    defer { try? evidence?.close() }
    report("15R START bundle=\(Bundle.main.bundleIdentifier ?? "none") pid=\(ProcessInfo.processInfo.processIdentifier)")
    guard !evidenceFailed, Bundle.main.bundleIdentifier == "local.stageguard.bridgeveto",
          Thread.isMainThread else { return 2 }
    guard CGPreflightListenEventAccess() else {
        report("15R BLOCKED: listen preflight false; no permission request")
        return 2
    }
    let mask = P.requiredMask
    let pid = ProcessInfo.processInfo.processIdentifier
    guard let before = R.snapshot() else {
        report("15R BLOCKED: before registration enumeration unavailable")
        return 2
    }
    let receiver = Receiver()
    defer { withExtendedLifetime(receiver) {} }
    guard let port = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap,
        place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask,
        callback: { _, type, event, context in
            if let context {
                Unmanaged<Receiver>.fromOpaque(context).takeUnretainedValue().receive(type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(receiver).toOpaque()) else {
        report("15R BLOCKED: tap creation failed")
        return 2
    }
    guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
        CFMachPortInvalidate(port)
        report("15R BLOCKED: source creation failed; portInvalidated=\(!CFMachPortIsValid(port))")
        return 2
    }
    let loop = CFRunLoopGetMain()!
    CFRunLoopAddSource(loop, source, .defaultMode)
    CGEvent.tapEnable(tap: port, enable: true)
    let identity = R.identify(before: before, after: R.snapshot(), owner: pid)
    guard case .identity(let id) = identity,
          let bridge = Bridge(port: port, source: source, before: before,
                              generation: generation, tag: 42,
                              deadline: ProcessInfo.processInfo.systemUptime + 160, drainDuration: 1) else {
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(loop, source, .defaultMode)
        CFMachPortInvalidate(port)
        let invalidated = !CFMachPortIsValid(port)
        let removed = !CFRunLoopContainsSource(loop, source, .defaultMode)
        var absent = false
        if case .identity(let id) = identity {
            let end = ProcessInfo.processInfo.systemUptime + 0.5
            repeat {
                absent = R.retirementObserved(rows: R.snapshot(), id: id,
                    portInvalidated: invalidated, sourceRemoved: removed)
                if absent { break }
                Thread.sleep(forTimeInterval: 0.05)
            } while ProcessInfo.processInfo.systemUptime < end
        }
        report("15R BLOCKED: bridge init failed; caller teardown portInvalidated=\(invalidated) sourceRemoved=\(removed) registrationAbsent=\(absent)")
        return 2
    }
    receiver.bridge = bridge
    func live() -> Bool {
        CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port) &&
        CFRunLoopContainsSource(loop, source, .defaultMode) &&
        R.verify(rows: R.snapshot(), id: id, owner: pid) == .identity(id) &&
        receiver.disabled == 0 && !evidenceFailed
    }
    bridge.control(.checkpoint, generation: generation)
    report("15R REGISTERED pid=\(pid) id=\(id) effectiveMaskComplete=true requestedMask=\(mask)")
    report("15R QUIET: hands off for 10 seconds")
    let quiet = pump(until: ProcessInfo.processInfo.systemUptime + 10, check: {
        bridge.control(.checkpoint, generation: generation)
        return live() && bridge.failure == nil && receiver.total == 0 && receiver.beforeBridge == 0
    })
    report("15R QUIET END clean=\(quiet) \(receiver.summary)")
    var healthy = false
    if quiet {
        let end = ProcessInfo.processInfo.systemUptime + 120
        report("15R INPUT: await Terminal witness READY; one lowercase q, no Return")
        healthy = pump(until: end, check: {
            bridge.control(.checkpoint, generation: generation)
            return live() && (bridge.failure == nil || bridge.failure == .input)
        })
        report("15R INPUT END healthy=\(healthy) \(receiver.summary)")
    }
    let veto = receiver.firstKind == "keyboard" && receiver.firstFailure == .input &&
        bridge.failure == .input && bridge.phase == .closing && !bridge.evidenceComplete
    report("15R VETO firstCategory=\(receiver.firstKind ?? "none") firstFailure=\(String(describing: receiver.firstFailure)) stickyInput=\(veto) maxCallbackSeconds=\(receiver.maxCallbackSeconds)")
    let retired = bridge.retire(generation: generation)
    let sticky = bridge.failure == .input && bridge.phase == .terminal &&
        bridge.cleanupConfirmed && !bridge.evidenceComplete
    report("15R RETIRED portInvalidated=\(retired.portInvalidated) sourceRemoved=\(retired.sourceRemoved) registrationAbsent=\(retired.registrationAbsent) cleanupConfirmed=\(bridge.cleanupConfirmed) stickyRejection=\(sticky) evidenceComplete=\(bridge.evidenceComplete)")
    if quiet && healthy && veto && receiver.keyboard >= 2 && receiver.pointer == 0 &&
        receiver.scroll == 0 && receiver.disabled == 0 && sticky &&
        retired.portInvalidated && retired.sourceRemoved && retired.registrationAbsent && !evidenceFailed {
        report("15R PASS: native keyboard-category veto and retirement only")
        return evidenceFailed ? 2 : 0
    }
    report("15R BLOCKED: veto or retirement evidence incomplete")
    return 2
}
exit(experiment())
