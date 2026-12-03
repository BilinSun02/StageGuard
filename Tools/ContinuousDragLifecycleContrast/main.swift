import Foundation
import CoreGraphics
import CoreFoundation
import Darwin

// Disposable, bounded, listen-only registration/lifecycle experiment.
// No event content, keycodes, coordinates or source/target process data retained.
// Never requests permission, posts events, or invokes StageGuard.
private final class Counts {
    var keyboard = 0
    var pointer = 0
    var scroll = 0
    var disabled = 0
    var total: Int { keyboard + pointer + scroll }
    func receive(_ type: CGEventType) {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            disabled += 1
        case .keyDown, .keyUp, .flagsChanged:
            keyboard += 1
        case .scrollWheel:
            scroll += 1
        default:
            pointer += 1
        }
    }
    var summary: String {
        "keyboard=\(keyboard) pointer=\(pointer) scroll=\(scroll) disabled=\(disabled)"
    }
}
// LaunchServices app launch, rather than executing the app binary under Terminal.
// Log only category counts and lifecycle facts in a new, owner-only file.
private var evidence: FileHandle?
private var evidenceFailed = false
private func openEvidence() -> Bool {
    let path = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("sg15oc-preparation/lifecycle.log").path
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
    report("15C START bundle=\(Bundle.main.bundleIdentifier ?? "none") pid=\(ProcessInfo.processInfo.processIdentifier)")
    guard !evidenceFailed, Bundle.main.bundleIdentifier == "local.stageguard.lifecyclecontrast" else { return 2 }
    guard CGPreflightListenEventAccess() else {
        report("15C BLOCKED: listen preflight false; no permission request")
        return 2
    }
    let types: [CGEventType] = [.leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged, .otherMouseDown,
        .otherMouseUp, .otherMouseDragged, .mouseMoved, .tabletPointer,
        .tabletProximity, .keyDown, .keyUp, .flagsChanged, .scrollWheel]
    let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
    guard mask == ContinuousDragObservationPolicy.requiredMask else {
        report("15C BLOCKED: native mask differs from model")
        return 2
    }
    let pid = ProcessInfo.processInfo.processIdentifier
    guard let before = R.snapshot() else {
        report("15C BLOCKED: before registration enumeration unavailable")
        return 2
    }
    let counts = Counts()
    defer { withExtendedLifetime(counts) {} }
    guard let port = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap,
        place: .tailAppendEventTap, options: .listenOnly, eventsOfInterest: mask,
        callback: { _, type, event, context in
            if let context {
                Unmanaged<Counts>.fromOpaque(context).takeUnretainedValue().receive(type)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(counts).toOpaque()) else {
        report("15C BLOCKED: tap creation failed")
        return 2
    }
    guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
        CFMachPortInvalidate(port)
        report("15C BLOCKED: source creation failed; portInvalidated=\(!CFMachPortIsValid(port))")
        return 2
    }
    let loop = CFRunLoopGetCurrent()
    CFRunLoopAddSource(loop, source, .defaultMode)
    CGEvent.tapEnable(tap: port, enable: true)
    let identity = R.identify(before: before, after: R.snapshot(), owner: pid)
    var id: UInt32?
    var observed = false
    var quiet = false
    var healthy = false
    if case .identity(let value) = identity {
        id = value
        func live() -> Bool {
            CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port) &&
                CFRunLoopContainsSource(loop, source, .defaultMode) &&
                counts.disabled == 0 && !evidenceFailed &&
                R.verify(rows: R.snapshot(), id: value, owner: pid) == .identity(value)
        }
        report("15C REGISTERED pid=\(pid) id=\(value) effectiveMaskComplete=true requestedMask=\(mask)")
        report("15C QUIET: hands off for 10 seconds")
        quiet = pump(until: ProcessInfo.processInfo.systemUptime + 10, check: live) && counts.total == 0
        report("15C QUIET END clean=\(quiet) \(counts.summary)")
        if quiet {
            let end = ProcessInfo.processInfo.systemUptime + 30
            report("15C INPUT: await Terminal witness READY; one lowercase q, no Return")
            healthy = pump(until: end, check: live)
            observed = counts.keyboard >= 2
            report("15C INPUT END healthy=\(healthy) keyboardCategoryThresholdMet=\(observed) \(counts.summary)")
        }
    } else {
        report("15C REGISTRATION REFUSED result=\(identity)")
    }
    // Always retire locally, even on failure. No retry or re-enable.
    CGEvent.tapEnable(tap: port, enable: false)
    CFRunLoopRemoveSource(loop, source, .defaultMode)
    CFMachPortInvalidate(port)
    let invalidated = !CFMachPortIsValid(port)
    let removed = !CFRunLoopContainsSource(loop, source, .defaultMode)
    var absent = false
    if let id {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.5
        repeat {
            absent = R.retirementObserved(rows: R.snapshot(), id: id,
                                         portInvalidated: invalidated, sourceRemoved: removed)
            if absent { break }
            Thread.sleep(forTimeInterval: 0.05)
        } while ProcessInfo.processInfo.systemUptime < deadline
    }
    report("15C RETIRED portInvalidated=\(invalidated) sourceRemoved=\(removed) registrationAbsent=\(absent)")
    if quiet && healthy && observed && invalidated && removed && absent && !evidenceFailed {
        report("15C PASS: registration and keyboard-category callback lifecycle only")
        return evidenceFailed ? 2 : 0
    }
    report("15C BLOCKED: lifecycle or stimulus evidence incomplete")
    return 2
}
exit(experiment())
