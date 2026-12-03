import Foundation
import CoreGraphics
import CoreFoundation
import AppKit
import Darwin

// Creation-only contrast. No input payload retention, run-loop source,
// event posting, permission requests, or target other than this PID.
private let pid = ProcessInfo.processInfo.processIdentifier
private let mask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    .reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
private typealias R = ContinuousDragRegistration
private var evidence: FileHandle?
private var failed = false
private func report(_ line: String) {
    guard let evidence else { failed = true; return }
    do { try evidence.write(contentsOf: Data((line + "\n").utf8)) }
    catch { failed = true }
}
private let passive: CGEventTapCallBack = { _, _, event, _ in
    // No event fields read, no modification. No source is attached.
    Unmanaged.passUnretained(event)
}
private func ownRows() -> [R.Row]? {
    R.snapshot()?.filter { $0.owner == pid }
}
private func sameRows(_ a: [R.Row], _ b: [R.Row]) -> Bool {
    a.sorted { $0.id < $1.id } == b.sorted { $0.id < $1.id }
}
// Each condition is attempted once; retire before the next condition.
private func contrast(_ label: String, session: Bool) -> Bool {
    guard !failed, let before = ownRows(), before.isEmpty else {
        report("15X BLOCKED \(label): owner baseline unavailable or nonempty")
        return false
    }
    let port: CFMachPort?
    if session {
        port = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap,
            place: .tailAppendEventTap, options: .listenOnly,
            eventsOfInterest: mask, callback: passive, userInfo: nil)
    } else {
        port = CGEvent.tapCreateForPid(pid: pid, place: .tailAppendEventTap,
            options: .listenOnly, eventsOfInterest: mask, callback: passive, userInfo: nil)
    }
    guard let port else {
        let unchanged = ownRows().map { sameRows(before, $0) } ?? false
        report("15X CREATE \(label) port=false ownerRowsUnchanged=\(unchanged)")
        return unchanged && !failed
    }
    let valid = CFMachPortIsValid(port)
    let rows = ownRows()
    let candidate = rows?.count == 1 ? rows?.first : nil
    let identity = candidate.map {
        $0.owner == pid && $0.target == (session ? 0 : pid) &&
            $0.listenOnly && (!session || $0.annotated) &&
            $0.mask & mask == mask && $0.enabled
    } ?? false
    // No source ever created/attached. Explicit invalidation, corroborate
    // removal of all owner rows rather than inventing a source-removal fact.
    CGEvent.tapEnable(tap: port, enable: false)
    CFMachPortInvalidate(port)
    let invalidated = !CFMachPortIsValid(port)
    var restored = false
    let end = ProcessInfo.processInfo.systemUptime + 0.5
    repeat {
        restored = ownRows().map { sameRows(before, $0) } ?? false
        if restored { break }
        Thread.sleep(forTimeInterval: 0.05)
    } while ProcessInfo.processInfo.systemUptime < end
    report("15X CREATE \(label) port=true valid=\(valid) registrationMatched=\(identity) id=\(candidate.map { String($0.id) } ?? "none")")
    report("15X RETIRE \(label) portInvalidated=\(invalidated) ownerRowsRestored=\(restored) sourceCreated=false")
    return valid && identity && invalidated && restored && !failed
}
private func experiment() -> Int32 {
    guard Bundle.main.bundleIdentifier == "local.stageguard.tapcontrast", Thread.isMainThread else { return 2 }
    let work = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("sg15x-preparation")
    var dir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: work.appendingPathComponent("runtime-arm").path, isDirectory: &dir), dir.boolValue else { return 2 }
    let fd = Darwin.open(work.appendingPathComponent("lifecycle.log").path,
        O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, mode_t(0o600))
    guard fd >= 0 else { return 2 }
    evidence = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? evidence?.close() }
    let listen = CGPreflightListenEventAccess()
    report("15X START pid=\(pid) listen=\(listen) post=\(CGPreflightPostEventAccess()) mask=\(mask) noPosting=true")
    guard listen, contrast("processBeforeAppKit", session: false) else {
        report("15X BLOCKED: pre-AppKit gate or cleanup"); return 2
    }
    let app = NSApplication.shared
    guard app.setActivationPolicy(.prohibited) else {
        report("15X BLOCKED: prohibited activation policy refused"); return 2
    }
    app.finishLaunching()
    let initialized = app.activationPolicy() == .prohibited && app.windows.isEmpty
    report("15X APPKIT initialized=\(initialized) windows=\(app.windows.count)")
    guard initialized, CGPreflightListenEventAccess(),
          contrast("processAfterAppKit", session: false),
          contrast("annotatedSessionControl", session: true) else {
        report("15X BLOCKED: post-AppKit gate or cleanup"); return 2
    }
    report("15X COMPLETE: creation contrast only; nil results are observations, no posting")
    return failed ? 2 : 0
}
exit(experiment())
