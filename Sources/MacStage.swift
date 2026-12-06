import AppKit
import ApplicationServices
import CoreFoundation
import Carbon.HIToolbox
import CoreGraphics
import Darwin

// Read-only live Unified Logging probe. It subscribes only to the
// WindowManagement stage-change marker and never requests private log data.
final class StageManagerLogProbe {
    // start/stop are called on the engine's serial queue. The pipe callback
    // runs independently; all of its state is protected by lock.
    private let lock = NSLock()
    private var process: Process?
    private var pipe: Pipe?
    private var framer = StageManagerLogFramer()
    private var onEvent: ((StageManagerLogEvent) -> Void)?
    private var onStatus: ((String) -> Void)?

    func start(onEvent: @escaping (StageManagerLogEvent) -> Void,
               onStatus: @escaping (String) -> Void) -> String {
        lock.lock()
        defer { lock.unlock() }
        if let previous = process {
            if previous.isRunning { return "unavailable:previousChildStillRunning pid=\(previous.processIdentifier)" }
            // A dead child retained by a prior bounded stop is safe to retire.
            // An unexpectedly closed live pipe must first be stopped by caller.
            guard pipe == nil else { return "unavailable:previousSessionNotStopped" }
            process = nil
        }

        let child = Process()
        let output = Pipe()
        // Read only when notified, and never block the callback on a partial
        // NDJSON record. Keep descriptor use under the same lock as retirement.
        let fd = output.fileHandleForReading.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else {
            return "unavailable:nonblockingPipe errno=\(errno)"
        }
        child.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        child.arguments = [
            "stream", "--style", "ndjson", "--level", "info",
            "--predicate",
            "subsystem == \"com.apple.windowmanagement\" AND eventMessage CONTAINS \"Stage windows did change\""
        ]
        child.standardOutput = output
        child.standardError = FileHandle.nullDevice
        child.standardInput = FileHandle.nullDevice
        do {
            try child.run()
        } catch {
            return "unavailable:\(error.localizedDescription)"
        }
        process = child
        pipe = output
        framer = StageManagerLogFramer()
        self.onEvent = onEvent
        self.onStatus = onStatus
        output.fileHandleForReading.readabilityHandler = { [weak self, weak child] _ in
            guard let child, let self else { return }
            self.readReady(child)
        }
        return "started pid=\(child.processIdentifier)"
    }

    private func readReady(_ child: Process) {
        lock.lock()
        // A late callback from a retired child must not read a closed descriptor,
        // alter a replacement buffer or be delivered to a newer generation.
        guard process === child, let output = pipe, let callback = onEvent else {
            lock.unlock()
            return
        }
        var bytes = [UInt8](repeating: 0, count: 64 * 1024)
        let fd = output.fileHandleForReading.fileDescriptor
        let count = bytes.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress, $0.count) }
        let readError = errno
        guard count > 0 else {
            lock.unlock()
            if count == 0 {
                finished(child, reason: "endOfStream")
            } else if readError != EAGAIN && readError != EWOULDBLOCK && readError != EINTR {
                finished(child, reason: "readError errno=\(readError)")
            }
            return
        }
        let data = Data(bytes.prefix(count))
        let framed = framer.append(data)
        let status = onStatus
        lock.unlock()

        if framed.dropped > 0 {
            status?("oversizedRecordsDiscarded count=\(framed.dropped) pid=\(child.processIdentifier)")
        }
        for line in framed.lines {
            guard let text = String(data: line, encoding: .utf8),
                  let event = StageManagerLogPolicy.parse(text) else { continue }
            callback(event)
        }
    }

    private func finished(_ child: Process, reason: String) {
        lock.lock()
        guard process === child, let output = pipe, onStatus != nil else {
            lock.unlock()
            return
        }
        let status = onStatus
        onEvent = nil
        onStatus = nil
        framer = StageManagerLogFramer()
        lock.unlock()
        // Retain the child and pipe until the engine explicitly stops them.
        // An EOF is not proof of process exit.
        output.fileHandleForReading.readabilityHandler = nil
        status?("\(reason) pid=\(child.processIdentifier) running=\(child.isRunning)")
    }

    // Returns a PID-specific cleanup observation. Never start a replacement
    // while a prior child is still running. No unbounded wait or forced kill.
    func stop() -> (status: String, confirmed: Bool) {
        lock.lock()
        let child = process
        let output = pipe
        pipe = nil
        framer = StageManagerLogFramer()
        onEvent = nil
        onStatus = nil
        lock.unlock()

        output?.fileHandleForReading.readabilityHandler = nil
        if child?.isRunning == true { child?.terminate() }
        try? output?.fileHandleForReading.close()
        guard let child else { return ("notRunning", true) }

        let deadline = ProcessInfo.processInfo.systemUptime + 0.75
        while child.isRunning && ProcessInfo.processInfo.systemUptime < deadline {
            Thread.sleep(forTimeInterval: 0.025)
        }
        if child.isRunning {
            return ("stopUnconfirmed pid=\(child.processIdentifier)", false)
        }
        lock.lock()
        if process === child { process = nil }
        lock.unlock()
        return ("stopped pid=\(child.processIdentifier)", true)
    }
}

struct StageContinuityEvidenceSample {
    let activeSpaceBefore: UInt64?
    let activeSpaceAfter: UInt64?
    let windows: [WindowID: WindowServerWindowEvidence]
    let started: TimeInterval
    let ended: TimeInterval
    let bracketMatches: Bool
    let truncated: Bool
}

struct StageButton {
    let ids: Set<WindowID>
    // Preserve the original numeric sequence for diagnostics only. Recovery
    // continues to use the same nonzero ID set, never this ordering.
    let orderedIDs: [WindowID]
    let element: AXUIElement
}

struct StageWindow {
    let id: WindowID
    let pid: pid_t
    let frame: CGRect
}

struct AXObservationIdentity: Equatable {
    let observer: UUID
    let inputBoundary: TimeInterval
}

// Metadata only: no titles, contents, screenshots or event payloads.
struct StripEvidenceCGWindow {
    let id: WindowID
    let pid: pid_t?
    let frame: WindowFrame?
    let layer: Int?
    let alpha: Double?
    let onScreen: Bool?

    var ownerRow: StageEvidenceCGOwnerRow {
        StageEvidenceCGOwnerRow(id: id, pid: pid, layer: layer, frame: frame,
                                alpha: alpha, onScreen: onScreen)
    }

    var diagnostics: String {
        let bounds = frame.map { [$0.x, $0.y, $0.width, $0.height] }
        return "id=\(id):pid=\(String(describing: pid)):frame=\(String(describing: bounds)):" +
            "layer=\(String(describing: layer)):alpha=\(String(describing: alpha)):onScreen=\(String(describing: onScreen))"
    }
}


struct StageEvidenceCGSnapshot {
    let rawRowsReturned: Int
    let rows: [StripEvidenceCGWindow]

    var materializedRows: Int { rows.count }
}

struct StripEvidenceAXWindow {
    let element: AXUIElement
    let numbered: Bool
    let mapping: String
    let frame: WindowFrame?
}

struct StripEvidenceSample {
    let rows: [StripEvidenceCGWindow]?
    let ax: [WindowID: StripEvidenceAXWindow]
    let processLaunch: [WindowID: Date]
    let tracked: Set<WindowID>
    let started: TimeInterval
    let ended: TimeInterval
    let observationClean: Bool
}

struct StripEvidenceCapture {
    let original: Snapshot
    let group: Set<WindowID>
    let observation: AXObservationIdentity
    let sample: StripEvidenceSample
    let beforeBracketMatches: Bool
    let controlElement: AXUIElement
    let controlID: WindowID
    let spiControlPassed: Bool
}

struct DragRestorationContext {
    let plan: DragRestorationPlan
    let sourceElements: [WindowID: AXUIElement]
    let destinationElement: AXUIElement

    // Derive subsets exclusively from the original captured objects/frames.
    func subset(_ group: Set<WindowID>, expectedVisible: Set<WindowID>) -> DragRestorationContext? {
        guard !group.isEmpty, group.isSubset(of: plan.group) else { return nil }
        let scoped = DragRestorationPlan(space: plan.space, group: group,
            expectedVisible: expectedVisible,
            originalWindows: plan.originalWindows.filter { group.contains($0.key) },
            destination: plan.destination)
        let elements = sourceElements.filter { group.contains($0.key) }
        guard DragRestorationPolicy.isValid(scoped), Set(elements.keys) == group else { return nil }
        return DragRestorationContext(plan: scoped, sourceElements: elements,
                                      destinationElement: destinationElement)
    }

    func restricted(to scope: RecoveryRestorationScope) -> DragRestorationContext? {
        let scoped = scope.plan
        guard scoped.group.union(scope.missing) == plan.group,
              scoped.group.isDisjoint(with: scope.missing),
              scoped.originalWindows == plan.originalWindows.filter({ scoped.group.contains($0.key) }),
              scoped.destination == plan.destination, scoped.space == plan.space else { return nil }
        let elements = sourceElements.filter { scoped.group.contains($0.key) }
        guard Set(elements.keys) == scoped.group else { return nil }
        return DragRestorationContext(plan: scoped, sourceElements: elements,
                                      destinationElement: destinationElement)
    }
}

struct DragMouseProbeSummary {
    let diagnostics: String
    let taggedCount: Int
    let untaggedCount: Int
    let disabledCount: Int
    let overflow: Int
    let enabledAtStop: Bool
}

struct DragRestorationResult {
    let restoredWindows: Set<WindowID>
    let failedWindows: Set<WindowID>
    let focusRestored: Bool
    let reason: String
    var windowDetails: [WindowID: String] = [:]

    var complete: Bool { failedWindows.isEmpty && !restoredWindows.isEmpty && focusRestored }

    var diagnostics: String {
        "restoredWindows=\(restoredWindows.sorted()) failedWindows=\(failedWindows.sorted()) " +
        "windowDetails=\(windowDetails) focusRestored=\(focusRestored) " +
        "complete=\(complete) reason=\(reason)"
    }
}

struct Reading {
    let snapshot: Snapshot
    let buttons: [StageButton]
    // CoreGraphics returns on-screen windows in front-to-back order. This is
    // metadata, not proof that a window has any unoccluded pixels.
    let windows: [StageWindow]
    let foregroundPID: pid_t?

    var stageEvidenceKey: StageEvidenceReadingKey {
        StageEvidenceReadingKey(snapshot: snapshot, orderedGroups: buttons.map(\.orderedIDs),
            frontToBack: windows.map(\.id), foregroundPID: foregroundPID,
            visibleOwners: windows.map { StageEvidenceWindowOwner(id: $0.id, pid: $0.pid) })
    }

    var diagnostics: String {
        let ordered = windows.map { w in
            "\(w.id):pid=\(w.pid):bounds=\(w.frame.origin.x),\(w.frame.origin.y),\(w.frame.width),\(w.frame.height)"
        }
        return "foregroundPID=\(foregroundPID.map { String($0) } ?? "unknown") frontToBack=\(ordered)"
    }
}

enum StripClickResult: String {
    case posted, stageChanged, inputBusy, thumbnailUnavailable, eventUnavailable, permissionRequired, cancelled
}

// Read-only private API. No Space, window, order or system state is changed.
final class SpaceReader {
    typealias Connection = @convention(c) () -> Int32
    typealias ActiveSpace = @convention(c) (Int32) -> UInt64
    typealias CopySpacesForWindows = @convention(c) (Int32, Int32, CFArray) -> Unmanaged<CFArray>?
    typealias WindowIsOrderedIn = @convention(c) (Int32, UInt32, UnsafeMutablePointer<UInt8>) -> Int32

    private let handle: UnsafeMutableRawPointer?
    private let coreGraphicsHandle: UnsafeMutableRawPointer?
    private let connection: Connection?
    private let active: ActiveSpace?
    private let copySpacesForWindows: CopySpacesForWindows?
    private let windowIsOrderedIn: WindowIsOrderedIn?
    private let copySpacesSymbol: String
    private let orderedInSymbol: String

    init() {
        let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL)
        let cg = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY | RTLD_LOCAL)
        handle = h
        coreGraphicsHandle = cg
        if let h = h, let c = dlsym(h, "SLSMainConnectionID") ?? dlsym(h, "CGSMainConnectionID") ?? cg.flatMap({ dlsym($0, "_CGSDefaultConnection") }) {
            connection = unsafeBitCast(c, to: Connection.self)
            if let a = dlsym(h, "SLSGetActiveSpace") ?? dlsym(h, "CGSGetActiveSpace") ?? cg.flatMap({ dlsym($0, "CGSGetActiveSpace") }) {
                active = unsafeBitCast(a, to: ActiveSpace.self)
            } else { active = nil }
            if let s = dlsym(h, "SLSCopySpacesForWindows") {
                copySpacesForWindows = unsafeBitCast(s, to: CopySpacesForWindows.self)
                copySpacesSymbol = "SLSCopySpacesForWindows"
            } else if let s = dlsym(h, "CGSCopySpacesForWindows") ?? cg.flatMap { dlsym($0, "CGSCopySpacesForWindows") } {
                copySpacesForWindows = unsafeBitCast(s, to: CopySpacesForWindows.self)
                copySpacesSymbol = "CGSCopySpacesForWindows"
            } else {
                copySpacesForWindows = nil
                copySpacesSymbol = "unavailable"
            }
            if let o = dlsym(h, "SLSWindowIsOrderedIn") {
                windowIsOrderedIn = unsafeBitCast(o, to: WindowIsOrderedIn.self)
                orderedInSymbol = "SLSWindowIsOrderedIn"
            } else if let o = dlsym(h, "CGSWindowIsOrderedIn") ?? cg.flatMap { dlsym($0, "CGSWindowIsOrderedIn") } {
                windowIsOrderedIn = unsafeBitCast(o, to: WindowIsOrderedIn.self)
                orderedInSymbol = "CGSWindowIsOrderedIn"
            } else {
                windowIsOrderedIn = nil
                orderedInSymbol = "unavailable"
            }
        } else {
            connection = nil
            active = nil
            copySpacesForWindows = nil
            windowIsOrderedIn = nil
            copySpacesSymbol = "unavailable"
            orderedInSymbol = "unavailable"
        }
    }

    deinit {
        if let h = handle { dlclose(h) }
        if let cg = coreGraphicsHandle { dlclose(cg) }
    }

    func current() -> UInt64? {
        guard let c = connection, let a = active else { return nil }
        let id = a(c()); return id == 0 ? nil : id
    }

    // The returned Space IDs are desktop Spaces, not Stage Manager stage IDs.
    // Empty and failed results remain distinct and are never interpreted as absence.
    func windowEvidence(_ id: WindowID) -> WindowServerWindowEvidence {
        guard let connection else {
            return WindowServerWindowEvidence(spaces: .unavailable("connectionSymbolUnavailable"),
                order: .unavailable("connectionSymbolUnavailable"),
                spacesSymbol: copySpacesSymbol, orderSymbol: orderedInSymbol)
        }
        let cid = connection()
        guard cid != 0 else {
            return WindowServerWindowEvidence(spaces: .unavailable("zeroConnection"),
                order: .unavailable("zeroConnection"),
                spacesSymbol: copySpacesSymbol, orderSymbol: orderedInSymbol)
        }

        let membership: WindowSpaceMembership
        if let copySpacesForWindows {
            let windowArray = unsafeBitCast(NSArray(object: NSNumber(value: id)), to: CFArray.self)
            if let raw = copySpacesForWindows(cid, 7, windowArray) {
                let result = raw.takeRetainedValue()
                if let numbers = result as? [NSNumber] {
                    let values = Set(numbers.map(\.uint64Value).filter { $0 != 0 })
                    membership = values.isEmpty ? .empty : .spaces(values)
                } else {
                    membership = .unavailable("unexpectedArrayElementType")
                }
            } else {
                membership = .unavailable("nullResult")
            }
        } else {
            membership = .unavailable("symbolUnavailable")
        }

        let order: WindowOrderMembership
        if let windowIsOrderedIn {
            var value: UInt8 = 0
            let status = windowIsOrderedIn(cid, id, &value)
            if status == 0 {
                order = value == 0 ? .orderedOut : .orderedIn
            } else {
                order = .unavailable("error:\(status)")
            }
        } else {
            order = .unavailable("symbolUnavailable")
        }

        return WindowServerWindowEvidence(spaces: membership, order: order,
            spacesSymbol: copySpacesSymbol, orderSymbol: orderedInSymbol)
    }
}

// All tap lifecycle operations and callbacks execute on the main run loop;
// the engine queue only passes the immutable tag and receives a final summary.
private final class DragMouseProbe {
    let tag = Int64.random(in: 1...Int64.max)
    let observationID = UUID()
    let veto = InputActivityVeto()
    private var trace: DragReceiptTrace
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private let recordFirstVeto: Bool
    private var firstVetoUptime: TimeInterval?
    private var firstVetoKind: String?
    private var requestedMask: CGEventMask = 0

    // Diagnostic only: CGEventTapCreate can strip disallowed bits.
    // Identify our own registration only if the list is unambiguous.
    private func registrationDiagnostics() -> String {
        let requested = "requestedMask=0x\(String(requestedMask, radix: 16))"
        var count: UInt32 = 0
        let first = CGGetEventTapList(0, nil, &count)
        guard first == .success, count > 0, count <= 4096 else {
            return "\(requested) tapListStatus=\(first.rawValue) tapListCount=\(count) effectiveMask=unknown"
        }
        var rows = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(count))
        let capacity = count
        let second = rows.withUnsafeMutableBufferPointer {
            CGGetEventTapList(capacity, $0.baseAddress, &count)
        }
        guard second == .success, count <= capacity else {
            return "\(requested) tapListStatus=\(second.rawValue) effectiveMask=unknown"
        }
        let own = rows.prefix(Int(count)).filter {
            $0.tappingProcess == ProcessInfo.processInfo.processIdentifier &&
            $0.tapPoint == .cgAnnotatedSessionEventTap &&
            $0.options == .listenOnly && $0.processBeingTapped == 0
        }
        let registered = own.map {
            "id=\($0.eventTapID):mask=0x\(String($0.eventsOfInterest, radix: 16)):enabled=\($0.enabled)"
        }
        let keyMask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        guard own.count == 1, let row = own.first else {
            return "\(requested) ownMatchingTaps=\(own.count) effectiveMask=unknown registrations=\(registered)"
        }
        return "\(requested) ownMatchingTaps=1 effectiveMask=0x\(String(row.eventsOfInterest, radix: 16)) " +
            "missingMask=0x\(String(requestedMask & ~row.eventsOfInterest, radix: 16)) " +
            "keyboardMaskComplete=\((row.eventsOfInterest & keyMask) == keyMask) registrations=\(registered)"
    }

    init(ownPID: pid_t, recordFirstVeto: Bool = false) {
        self.recordFirstVeto = recordFirstVeto
        trace = DragReceiptTrace(tag: tag, ownPID: Int64(ownPID))
    }

    // Main run loop only. In the explicit interruption test retain only
    // the first veto category and callback uptime, never keycodes or payloads.
    private func interrupt(kind: String) {
        veto.interrupt()
        if recordFirstVeto && firstVetoUptime == nil {
            firstVetoUptime = ProcessInfo.processInfo.systemUptime
            firstVetoKind = kind
        }
    }

    func start() -> String {
        guard CGPreflightListenEventAccess() else { return "listenPermissionRequired" }
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp,
            .rightMouseDown, .rightMouseDragged, .rightMouseUp,
            .otherMouseDown, .otherMouseDragged, .otherMouseUp, .mouseMoved,
            .tabletPointer, .tabletProximity, .keyDown, .keyUp, .flagsChanged, .scrollWheel
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
        requestedMask = mask
        guard let port = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap,
                                          place: .tailAppendEventTap, options: .listenOnly,
                                          eventsOfInterest: mask, callback: { _, type, event, context in
            if let context {
                Unmanaged<DragMouseProbe>.fromOpaque(context).takeUnretainedValue().receive(type, event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return "tapCreateFailed" }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
            CFMachPortInvalidate(port)
            return "runLoopSourceFailed"
        }
        tap = port
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        guard CGEvent.tapIsEnabled(tap: port) else {
            _ = stop()
            return "tapEnableFailed"
        }
        return "active"
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            interrupt(kind: "tapDisabled")
            trace.noteDisabled()
            return
        }
        let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
        if type == .leftMouseDown || type == .leftMouseDragged || type == .leftMouseUp {
            let observedTag = event.getIntegerValueField(.eventSourceUserData)
            if observedTag != tag || sourcePID != Int64(ProcessInfo.processInfo.processIdentifier) {
                interrupt(kind: "mouse")
            }
            trace.observe(tag: observedTag, sourcePID: sourcePID) {
                DragReceiptTrace.Sample(type: type.rawValue, timestamp: event.timestamp,
                                        receivedAt: ProcessInfo.processInfo.systemUptime,
                                        number: event.getIntegerValueField(.mouseEventNumber),
                                        x: Double(event.location.x), y: Double(event.location.y),
                                        flags: event.flags.rawValue,
                                        clickState: event.getIntegerValueField(.mouseEventClickState),
                                        sourcePID: sourcePID,
                                        targetPID: event.getIntegerValueField(.eventTargetUnixProcessID))
            }
        } else {
            let kind: String
            switch type {
            case .keyDown, .keyUp, .flagsChanged: kind = "keyboard"
            case .scrollWheel: kind = "scroll"
            default: kind = "pointerOrTablet"
            }
            interrupt(kind: kind)
            trace.noteUnmatchedInput(sourcePID: sourcePID)
        }
    }

    // Main run loop only. In AX mode no events are intentionally tagged.
    func quietActivityDiagnostics() -> String {
        let enabled = tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
        return "observerEnabled=\(enabled) untaggedCount=\(trace.untaggedCount) " +
            "taggedCount=\(trace.samples.count) disabledCount=\(trace.disabledCount) " +
            "overflow=\(trace.overflow) vetoClean=\(veto.isClean)" +
            (recordFirstVeto ? " firstVetoKind=\(firstVetoKind ?? "none") firstVetoUptime=\(String(describing: firstVetoUptime)) " +
                registrationDiagnostics() : "")
    }

    func isQuietForAX() -> Bool {
        guard let tap, CGEvent.tapIsEnabled(tap: tap) else { return false }
        return veto.isClean && trace.samples.isEmpty && trace.untaggedCount == 0 &&
            trace.disabledCount == 0 && trace.overflow == 0
    }

    func stop() -> DragMouseProbeSummary {
        let enabledAtStop = tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        tap = nil
        runLoopSource = nil
        let diagnostics = "observer=annotatedSession listenOnly=true enabledAtStop=\(enabledAtStop) " + trace.diagnostics
        return DragMouseProbeSummary(diagnostics: diagnostics, taggedCount: trace.samples.count,
                                     untaggedCount: trace.untaggedCount,
                                     disabledCount: trace.disabledCount, overflow: trace.overflow,
                                     enabledAtStop: enabledAtStop)
    }
}

final class MacStage {
    private let spaces = SpaceReader()
    private var cachedPID: pid_t?
    private var cachedRoot: AXUIElement?
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    // Accessed only by the engine's serial queue.
    private var dragNumbers = DragEventNumberAllocator()
    private var lastDragProbeClean = false
    private var lastDragInputBoundary: TimeInterval?
    // Engine queue only; the closure consults an independent generation.
    var canContinue: () -> Bool = { false }
    private var axObserver: DragMouseProbe?
    private var axInputSince: TimeInterval?
    private var detailedInputDiagnostics = false

    // Independent state-table counters and ages, not event-tap callbacks.
    // Only report keyboard/scroll categories; never query a specific key.
    private func inputStateDiagnostics() -> String {
        let before = ProcessInfo.processInfo.systemUptime
        let types: [(String, CGEventType)] = [
            ("down", .keyDown), ("up", .keyUp), ("flags", .flagsChanged), ("scroll", .scrollWheel)
        ]
        let states: [(String, CGEventSourceStateID)] = [
            ("session", .combinedSessionState), ("hid", .hidSystemState)
        ]
        let values = states.map { name, state in
            let readings = types.map { label, type in
                let counter = CGEventSource.counterForEventType(state, eventType: type)
                let age = CGEventSource.secondsSinceLastEventType(state, eventType: type)
                return "\(label):count=\(counter):age=\(age)"
            }
            return "\(name)State=[\(readings.joined(separator: ","))]"
        }.joined(separator: " ")
        return "stateSampleStartUptime=\(before) stateSampleEndUptime=\(ProcessInfo.processInfo.systemUptime) " + values
    }

    func beginAXObservation(continuingSince: TimeInterval? = nil, recordFirstVeto: Bool = false) -> String {
        let since = axInputSince ?? continuingSince ?? ProcessInfo.processInfo.systemUptime
        if axObserver != nil && !axObservationSafe() { return "interrupted" }
        endAXObservation()
        guard canContinue(), noInputSince(since) else { return "cancelledOrInputChanged" }
        let probe = DragMouseProbe(ownPID: ownPID, recordFirstVeto: recordFirstVeto)
        let status = DispatchQueue.main.sync { probe.start() }
        guard status == "active" else { return status }
        axObserver = probe
        axInputSince = since
        detailedInputDiagnostics = recordFirstVeto
        return status
    }

    // Take a continuous input boundary before handing over to synthetic input.
    func retireAXObservation() -> TimeInterval? {
        guard axObservationSafe(), let since = axInputSince else { return nil }
        endAXObservation()
        guard canContinue(), noInputSince(since) else { return nil }
        return since
    }

    func endAXObservation() {
        if let observer = axObserver {
            _ = DispatchQueue.main.sync { observer.stop() }
        }
        axObserver = nil
        axInputSince = nil
        detailedInputDiagnostics = false
    }

    func quietObservationDiagnostics() -> String {
        guard let observer = axObserver, let since = axInputSince else { return "observerUnavailable=true" }
        return DispatchQueue.main.sync { observer.quietActivityDiagnostics() } +
            " eventAgeClean=\(noInputSince(since)) cancellationClean=\(canContinue())" +
            " inputBoundaryUptime=\(since)" +
            (detailedInputDiagnostics ? " " + inputStateDiagnostics() : "")
    }

    // The engine may carry this boundary only while the same observer remains armed.
    func activeAXObservation() -> AXObservationIdentity? {
        guard axObservationSafe(), let observer = axObserver, let since = axInputSince else { return nil }
        return AXObservationIdentity(observer: observer.observationID, inputBoundary: since)
    }

    func axObservationSafe() -> Bool {
        guard canContinue(), let observer = axObserver, let since = axInputSince,
              observer.veto.isClean, noInputSince(since),
              DispatchQueue.main.sync(execute: { observer.isQuietForAX() }) else { return false }
        return canContinue() && observer.veto.isClean && noInputSince(since)
    }

    private func restorationInputSafe(_ postedAt: TimeInterval, viaAX: Bool) -> Bool {
        guard canContinue(), inputIsIdle() else { return false }
        if viaAX { return axObservationSafe() }
        guard lastDragProbeClean, let boundary = lastDragInputBoundary else { return false }
        return noInputSince(min(boundary, postedAt)) && canContinue()
    }

    // Let the activation click settle, but never accept new input after arming.
    func waitForAXIdle() -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + 0.6
        while axObservationSafe() {
            if inputIsIdle() { return axObservationSafe() }
            guard ProcessInfo.processInfo.systemUptime < deadline else { return false }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return false
    }

    func stageManagerEnabled() -> Bool {
        // Synchronize before checking so Control Center changes are reflected.
        let domain = "com.apple.WindowManager" as CFString
        CFPreferencesAppSynchronize(domain)
        return (CFPreferencesCopyAppValue("GloballyEnabled" as CFString, domain) as? NSNumber)?.boolValue == true
    }

    func displayCount() -> UInt32? {
        var count: UInt32 = 0
        return CGGetActiveDisplayList(0, nil, &count) == .success ? count : nil
    }

    private func root() -> AXUIElement? {
        if let pid = cachedPID, let app = NSRunningApplication(processIdentifier: pid),
           !app.isTerminated, let root = cachedRoot { return root }
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.WindowManager").first
            ?? NSWorkspace.shared.runningApplications.first { $0.localizedName == "WindowManager" }
        guard let pid = app?.processIdentifier else { return nil }
        let element = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(element, 0.20)
        cachedPID = pid; cachedRoot = element
        return element
    }

    private func attribute(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &value) == .success ? value : nil
    }

    // AXUIElement is a Core Foundation type: validate its runtime type ID
    // before casting, rather than using Swift's unsupported conditional cast.
    private func focusedWindow(_ app: AXUIElement) -> AXUIElement? {
        guard let value = attribute(app, "AXFocusedWindow"),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func orderedIDs(_ e: AXUIElement) -> [WindowID]? {
        guard let numbers = attribute(e, "AXWindowsIDs") as? [NSNumber] else { return nil }
        return numbers.map(\.uint32Value)
    }

    private func ids(_ e: AXUIElement) -> Set<WindowID>? {
        guard let ordered = orderedIDs(e) else { return nil }
        let ids = Set(ordered.filter { $0 != 0 })
        return ids.isEmpty ? nil : ids
    }

    private func actions(_ e: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(e, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    // No geometry guessing for Stage Manager membership. Require actual window IDs.
    private func strip() -> [StageButton]? {
        guard let root = root(),
              let children = attribute(root, "AXChildren") as? [AXUIElement] else { return nil }
        var stack = children.map { ($0, 1) }
        var seen = 0
        let deadline = ProcessInfo.processInfo.systemUptime + 0.7
        var buttons: [StageButton] = []
        while let (element, depth) = stack.popLast() {
            seen += 1
            guard seen <= 400, depth <= 16, ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            let role = attribute(element, "AXRole") as? String
            if role == "AXButton", actions(element).contains("AXAddToStage") {
                // Unknown or incomplete grouping is unsafe; do not act at all.
                guard let ordered = orderedIDs(element) else { return nil }
                let windowIDs = Set(ordered.filter { $0 != 0 })
                guard !windowIDs.isEmpty else { return nil }
                buttons.append(StageButton(ids: windowIDs, orderedIDs: ordered, element: element))
            }
            if let children = attribute(element, "AXChildren") as? [AXUIElement] {
                stack.append(contentsOf: children.map { ($0, depth + 1) })
            }
        }
        // Reject ambiguous overlapping group membership.
        var visited = Set<WindowID>()
        for button in buttons {
            guard visited.isDisjoint(with: button.ids) else { return nil }
            visited.formUnion(button.ids)
        }
        return buttons
    }

    // CGWindowList returns metadata only; no screenshots or window titles used.
    private func visibleWindows(excluding stripIDs: Set<WindowID>) -> [StageWindow]? {
        guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        let regularPIDs = Set(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && !$0.isHidden }.map(\.processIdentifier))
        let screen = CGDisplayBounds(CGMainDisplayID())
        var visible: [StageWindow] = []
        for w in windows {
            guard let id = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
                  !stripIDs.contains(id),
                  let pid = (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ownPID, regularPIDs.contains(pid),
                  (w[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  ((w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 0) > 0.05,
                  let b = w[kCGWindowBounds as String] as? [String: Any],
                  let x = (b["X"] as? NSNumber)?.doubleValue,
                  let y = (b["Y"] as? NSNumber)?.doubleValue,
                  let width = (b["Width"] as? NSNumber)?.doubleValue,
                  let height = (b["Height"] as? NSNumber)?.doubleValue,
                  width >= 100, height >= 80 else { continue }
            let frame = CGRect(x: x, y: y, width: width, height: height)
            let intersection = screen.intersection(frame)
            guard !intersection.isNull, intersection.width * intersection.height >= width * height * 0.55 else { continue }
            visible.append(StageWindow(id: id, pid: pid, frame: frame))
        }
        return visible
    }

    func read() -> Reading? {
        guard let before = spaces.current(), let buttons = strip(),
              let visible = visibleWindows(excluding: buttons.reduce(into: Set<WindowID>()) { $0.formUnion($1.ids) }),
              spaces.current() == before else { return nil }
        return Reading(snapshot: Snapshot(space: before, visible: Set(visible.map(\.id)),
                                           groups: Set(buttons.map(\.ids))), buttons: buttons,
                       windows: visible, foregroundPID: NSWorkspace.shared.frontmostApplication?.processIdentifier)
    }

    private func currentButton(_ ids: Set<WindowID>, expected: Snapshot,
                               foregroundPID: pid_t? = nil) -> StageButton? {
        guard stageManagerEnabled(), displayCount() == 1, spaces.current() == expected.space,
              let fresh = read(), fresh.snapshot == expected,
              let match = fresh.buttons.first(where: { $0.ids == ids }),
              spaces.current() == expected.space,
              foregroundPID.map({ NSWorkspace.shared.frontmostApplication?.processIdentifier == $0 }) ?? true else { return nil }
        return match
    }

    // Explicit opt-in measurement. CGWindowListCopyWindowInfo acquires the full
    // returned list and compactMap materializes every row with a window ID.
    // Any row limit is applied by downstream callers, after both operations.
    private func evidenceCGRows(options: CGWindowListOption = [.optionAll, .excludeDesktopElements]) -> StageEvidenceCGSnapshot? {
        guard let windows = CGWindowListCopyWindowInfo(options,
            kCGNullWindowID) as? [[String: Any]] else { return nil }
        let rows = windows.compactMap { w -> StripEvidenceCGWindow? in
            guard let id = (w[kCGWindowNumber as String] as? NSNumber)?.uint32Value else { return nil }
            let b = w[kCGWindowBounds as String] as? [String: Any]
            let frame: WindowFrame?
            if let x = (b?["X"] as? NSNumber)?.doubleValue,
               let y = (b?["Y"] as? NSNumber)?.doubleValue,
               let width = (b?["Width"] as? NSNumber)?.doubleValue,
               let height = (b?["Height"] as? NSNumber)?.doubleValue {
                frame = WindowFrame(CGRect(x: x, y: y, width: width, height: height))
            } else { frame = nil }
            return StripEvidenceCGWindow(id: id,
                pid: (w[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value, frame: frame,
                layer: (w[kCGWindowLayer as String] as? NSNumber)?.intValue,
                alpha: (w[kCGWindowAlpha as String] as? NSNumber)?.doubleValue,
                onScreen: (w[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue)
        }
        return StageEvidenceCGSnapshot(rawRowsReturned: windows.count, rows: rows)
    }

    // Read-only diagnostic correlation, using fresh CG lists separate from
    // the original reading. Do not change the ordinary visibility filter.
    func inspectForegroundEvidence(_ reading: Reading, phase: String, log: (String) -> Void) -> Bool {
        let start = ProcessInfo.processInfo.systemUptime
        let before = NSWorkspace.shared.frontmostApplication
        let pid = before?.processIdentifier
        let screen = CGDisplayBounds(CGMainDisplayID())
        let stripIDs = reading.snapshot.groups.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        let selectedIDs = reading.snapshot.visible
        log("Stage evidence foreground phase=\(phase) readingPID=\(String(describing: reading.foregroundPID)) " +
            "liveBeforePID=\(String(describing: pid)) bundleID=\(String(describing: before?.bundleIdentifier)) " +
            "hidden=\(String(describing: before?.isHidden)) startUptime=\(start) \(reading.diagnostics)")
        guard canContinue(), let before, let pid else {
            log("Stage evidence foreground summary phase=\(phase) status=unavailable foregroundBracketMatches=false authorizationUse=none")
            return false
        }

        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.20)
        var focusedID: WindowID?
        var focusStatus = "unavailable"
        if let focused = focusedWindow(app), canContinue() {
            let result = evidencePrivateNumber(focused)
            focusedID = result.0
            focusStatus = result.1
        }
        log("Stage evidence foreground focus phase=\(phase) pid=\(pid) " +
            "axFocusedWindowID=\(String(describing: focusedID)) mapping=\(focusStatus) authorizationUse=none")

        // Both CoreGraphics calls acquire their complete returned lists and
        // materialize all ID-bearing rows. The limits below apply only to
        // downstream scans; neither acquisition nor materialization is bounded.
        let onScreenSnapshot = canContinue()
            ? evidenceCGRows(options: [.optionOnScreenOnly, .excludeDesktopElements]) : nil
        let allSnapshot = canContinue() ? evidenceCGRows() : nil
        if let allSnapshot {
            let postCopyAttributionLimit = 2048
            let sampleLimit = 24
            let allRows = allSnapshot.rows
            let onScreenRows = onScreenSnapshot?.rows

            var candidates: [StripEvidenceCGWindow] = []
            var ownerRowsByID: [WindowID: [StageEvidenceCGOwnerRow]] = [:]
            var scannedRows = 0
            for row in allRows.prefix(postCopyAttributionLimit) {
                guard canContinue() else { break }
                scannedRows += 1
                if row.pid == pid || selectedIDs.contains(row.id) || row.id == focusedID {
                    candidates.append(row)
                }
                if stripIDs.contains(row.id) {
                    ownerRowsByID[row.id, default: []].append(row.ownerRow)
                }
            }
            let allAccounting = StageEvidenceCGSnapshotAccounting(
                rawRowsReturned: allSnapshot.rawRowsReturned,
                materializedRows: allSnapshot.materializedRows,
                scannedRows: scannedRows,
                postCopyProcessingLimit: postCopyAttributionLimit
            )

            let onScreenScannedRows = min(onScreenRows?.count ?? 0, postCopyAttributionLimit)
            let onScreenAccounting = onScreenSnapshot.map {
                StageEvidenceCGSnapshotAccounting(
                    rawRowsReturned: $0.rawRowsReturned,
                    materializedRows: $0.materializedRows,
                    scannedRows: onScreenScannedRows,
                    postCopyProcessingLimit: postCopyAttributionLimit
                )
            }

            if let onScreenRows, let onScreenAccounting {
                let onIDs = Set(onScreenRows.prefix(postCopyAttributionLimit).map(\.id))
                var candidateRowsLogged = 0
                for row in candidates.prefix(sampleLimit) {
                    guard canContinue() else { break }
                    candidateRowsLogged += 1
                    let onList = onIDs.contains(row.id)
                    var reasons: [String] = []
                    if !onList { reasons.append("notInFreshOnScreenPrefix") }
                    if stripIDs.contains(row.id) { reasons.append("representedInStrip") }
                    if row.pid == ownPID { reasons.append("ownPID") }
                    if row.pid == pid && (before.activationPolicy != .regular || before.isHidden) {
                        reasons.append("foregroundAppNotRegularOrHidden")
                    }
                    if row.layer != 0 { reasons.append("layerNotZeroOrUnknown") }
                    if (row.alpha ?? 0) <= 0.05 { reasons.append("alphaLowOrUnknown") }
                    if let frame = row.frame, frame.isUsable {
                        let intersection = screen.intersection(frame.rect)
                        if intersection.isNull || intersection.width * intersection.height < frame.width * frame.height * 0.55 {
                            reasons.append("insufficientMainDisplayIntersection")
                        }
                    } else { reasons.append("boundsTooSmallOrUnavailable") }
                    log("Stage evidence foreground row phase=\(phase) \(row.diagnostics) " +
                        "inFreshOnScreenPrefix=\(onList) inOriginalVisible=\(selectedIDs.contains(row.id)) " +
                        "inOriginalStrip=\(stripIDs.contains(row.id)) focusedIDMatch=\(focusedID == row.id) " +
                        "possibleExclusions=\(reasons) authorizationUse=none")
                }
                let candidateSampleTruncated = candidateRowsLogged < candidates.count
                log("Stage evidence foreground CG phase=\(phase) allSnapshot={\(allAccounting.diagnostic)} " +
                    "onScreenSnapshot={\(onScreenAccounting.diagnostic)} " +
                    "candidateRows=\(candidates.count) candidateRowsLogged=\(candidateRowsLogged) " +
                    "candidateSampleTruncated=\(candidateSampleTruncated) freshLists=true atomic=false authorizationUse=none")
            } else {
                log("Stage evidence foreground CG phase=\(phase) allSnapshot={\(allAccounting.diagnostic)} " +
                    "status=onScreenUnavailable freshLists=false atomic=false authorizationUse=none")
            }

            // Attribute every exact member ID exposed by AX, independently.
            // PID equality, bounds, visibility and Space are never membership evidence.
            let ownerRows = ownerRowsByID.values.flatMap { $0 }
            let ownerPIDs = Set(ownerRows.compactMap(\.pid))
            let processCandidates: [StageEvidenceProcessCandidate]
            if canContinue(), !ownerPIDs.isEmpty {
                processCandidates = NSWorkspace.shared.runningApplications
                    .filter { !$0.isTerminated && ownerPIDs.contains(Int32($0.processIdentifier)) }
                    .map {
                        StageEvidenceProcessCandidate(pid: Int32($0.processIdentifier),
                            bundleIdentifier: $0.bundleIdentifier, launchDate: $0.launchDate)
                    }
            } else {
                processCandidates = []
            }
            let launchDateFormatter = ISO8601DateFormatter()
            let ownerIDs = stripIDs.sorted()
            var mappedOwnerIDs = 0
            for id in ownerIDs {
                guard canContinue() else { break }
                mappedOwnerIDs += 1
                let matchingRows = ownerRowsByID[id] ?? []
                switch StageEvidencePolicy.ownerMatch(for: id, rows: matchingRows,
                                                      snapshotComplete: allAccounting.scanComplete) {
                case .missing:
                    log("Stage evidence strip owner phase=\(phase) id=\(id) mapping=noCGRow " +
                        "snapshot={\(allAccounting.diagnostic)} stageGroupContinuity=unproven authorizationUse=none")
                case .ambiguous(let matches):
                    log("Stage evidence strip owner phase=\(phase) id=\(id) mapping=ambiguousCGRows " +
                        "matches=\(matches) snapshot={\(allAccounting.diagnostic)} " +
                        "stageGroupContinuity=unproven authorizationUse=none")
                case .ownerPIDUnavailable(let row):
                    log("Stage evidence strip owner phase=\(phase) id=\(id) mapping=ownerPIDUnavailable " +
                        "\(row.diagnostics) snapshot={\(allAccounting.diagnostic)} " +
                        "stageGroupContinuity=unproven authorizationUse=none")
                case .incompleteSnapshot(let matches):
                    let observed = matchingRows.map(\.diagnostics).joined(separator: ";")
                    log("Stage evidence strip owner phase=\(phase) id=\(id) mapping=postCopyScanIncomplete " +
                        "observedMatches=\(matches) matchingRows=\(observed) snapshot={\(allAccounting.diagnostic)} " +
                        "stageGroupContinuity=unproven authorizationUse=none")
                case .unique(let row):
                    guard let ownerPID = row.pid else {
                        log("Stage evidence strip owner phase=\(phase) id=\(id) mapping=ownerPIDUnavailable " +
                            "\(row.diagnostics) snapshot={\(allAccounting.diagnostic)} " +
                            "stageGroupContinuity=unproven authorizationUse=none")
                        continue
                    }
                    let identity = StageEvidencePolicy.processIdentity(for: ownerPID, candidates: processCandidates)
                    let identityDescription: String
                    switch identity {
                    case .unresolved:
                        identityDescription = "processIdentity=unresolved"
                    case .resolved(let bundleIdentifier, let launchDate):
                        var fields = ["processIdentity=resolved"]
                        if let bundleIdentifier { fields.append("bundleID=\(bundleIdentifier)") }
                        if let launchDate {
                            fields.append("launchDate=\(launchDateFormatter.string(from: launchDate))")
                        }
                        identityDescription = fields.joined(separator: " ")
                    }
                    log("Stage evidence strip owner phase=\(phase) id=\(id) mapping=uniqueCGRow " +
                        "\(row.diagnostics) \(identityDescription) snapshot={\(allAccounting.diagnostic)} " +
                        "stageGroupContinuity=unproven authorizationUse=none")
                }
            }
            log("Stage evidence strip owner summary phase=\(phase) ids=\(ownerIDs) " +
                "mapped=\(mappedOwnerIDs) ownerIDReportingTruncated=\(mappedOwnerIDs != ownerIDs.count) " +
                "snapshot={\(allAccounting.diagnostic)} stageGroupContinuity=unproven authorizationUse=none")
        } else {
            log("Stage evidence foreground CG phase=\(phase) status=unavailable acquisitionBounded=false " +
                "materializationBounded=false authorizationUse=none")
            let ownerIDs = stripIDs.sorted()
            var reportedOwnerIDs = 0
            for id in ownerIDs {
                guard canContinue() else { break }
                reportedOwnerIDs += 1
                log("Stage evidence strip owner phase=\(phase) id=\(id) mapping=cgSnapshotUnavailable authorizationUse=none")
            }
            log("Stage evidence strip owner summary phase=\(phase) ids=\(ownerIDs) " +
                "reported=\(reportedOwnerIDs) ownerIDReportingTruncated=\(reportedOwnerIDs != ownerIDs.count) " +
                "cgSnapshotAvailable=false stageGroupContinuity=unproven authorizationUse=none")
        }
        let afterPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let matches = reading.foregroundPID == pid && afterPID == pid && canContinue()
        log("Stage evidence foreground summary phase=\(phase) readingPID=\(String(describing: reading.foregroundPID)) " +
            "liveBeforePID=\(pid) liveAfterPID=\(String(describing: afterPID)) foregroundBracketMatches=\(matches) " +
            "startUptime=\(start) endUptime=\(ProcessInfo.processInfo.systemUptime) atomic=false " +
            "stageGroupContinuity=unproven authorizationUse=none")
        return matches
    }

    // Private SPI, confined to opt-in evidence. Resolve lazily from the
    // already-linked ApplicationServices image; no hard link dependency.
    // The C ABI is AXError (int32), AXUIElementRef, CGWindowID*.
    private typealias EvidenceWindowNumberSPI = @convention(c) (UnsafeRawPointer, UnsafeMutablePointer<CGWindowID>) -> Int32
    private lazy var evidenceNumberSPI: EvidenceWindowNumberSPI? = {
        guard let handle = dlopen(nil, RTLD_LAZY) else { return nil }
        defer { dlclose(handle) }
        guard let symbol = dlsym(handle, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(symbol, to: EvidenceWindowNumberSPI.self)
    }()

    private func evidencePrivateNumber(_ element: AXUIElement) -> (WindowID?, String) {
        guard let function = evidenceNumberSPI else { return (nil, "symbolUnavailable") }
        var id: CGWindowID = 0
        let error = function(UnsafeRawPointer(Unmanaged.passUnretained(element).toOpaque()), &id)
        guard error == 0, id != 0 else { return (nil, "error:\(error):id:\(id)") }
        return (id, "success")
    }

    // A retained destination was independently identified by the ordinary
    // restoration preflight. Require its exact number as a positive control.
    private func evidenceSPIControl(element: AXUIElement, expected: WindowID,
                                    observation: AXObservationIdentity, space: UInt64,
                                    phase: String, log: (String) -> Void) -> Bool {
        guard spaces.current() == space, activeAXObservation() == observation else {
            log("Strip evidence SPI control phase=\(phase) status=authorizationUnavailable passed=false")
            return false
        }
        let (id, status) = evidencePrivateNumber(element)
        let passed = id == expected && spaces.current() == space &&
            activeAXObservation() == observation
        log("Strip evidence SPI control phase=\(phase) expected=\(expected) " +
            "actual=\(String(describing: id)) status=\(status) passed=\(passed)")
        return passed
    }

    // No writes to application state. AX messaging timeout is local to our
    // client element. Check the cooperative budget before every remote read.
    private func evidenceAXWindow(_ target: StripEvidenceCGWindow, all: [StripEvidenceCGWindow],
                                  useSPI: Bool, phase: String, log: (String) -> Void,
                                  safe: () -> Bool) -> (StripEvidenceAXWindow?, String) {
        guard let pid = target.pid, pid > 0, safe() else { return (nil, "ownerOrBudgetUnavailable") }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.10)
        var raw: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(app, "AXWindows" as CFString, &raw)
        guard error == .success, let windows = raw as? [AXUIElement] else {
            return (nil, "AXWindowsError:\(error.rawValue)")
        }
        guard windows.count <= 16 else { return (nil, "AXWindowCountLimit:\(windows.count)") }
        var numbered: [StripEvidenceAXWindow] = []
        var geometry: [StripEvidenceAXWindow] = []
        var incomplete = false
        var conflict = false
        for (index, element) in windows.enumerated() {
            guard safe() else { return (nil, "budgetOrAuthorization") }
            AXUIElementSetMessagingTimeout(element, 0.10)
            var value: CFTypeRef?
            let numberError = AXUIElementCopyAttributeValue(element, "AXWindowNumber" as CFString, &value)
            let attributeNumber = numberError == .success ? (value as? NSNumber)?.uint32Value : nil
            guard safe() else { return (nil, "budgetOrAuthorization") }
            let (spiNumber, spiStatus): (WindowID?, String) = useSPI
                ? evidencePrivateNumber(element) : (nil, "controlNotPassed")
            let resolved = StripEvidenceNumber.resolve(attribute: attributeNumber, spi: spiNumber)
            guard safe() else { return (nil, "budgetOrAuthorization") }
            var owner: pid_t = 0
            let ownerError = AXUIElementGetPid(element, &owner)
            let role = attribute(element, "AXRole") as? String
            guard safe() else { return (nil, "budgetOrAuthorization") }
            // Log each candidate, including failures. Do not compare titles or contents.
            let frame = role == "AXWindow" && ownerError == .success && owner == pid ? axFrame(element) : nil
            let bounds = frame.map { [$0.x, $0.y, $0.width, $0.height] }
            log("Strip evidence AX candidate phase=\(phase) target=\(target.id) index=\(index) " +
                "owner=\(owner) ownerError=\(ownerError.rawValue) role=\(String(describing: role)) " +
                "attributeNumber=\(String(describing: attributeNumber)) attributeError=\(numberError.rawValue) " +
                "spiNumber=\(String(describing: spiNumber)) spiStatus=\(spiStatus) " +
                "mapping=\(resolved.label) frame=\(String(describing: bounds))")
            if resolved == .conflict { conflict = true; continue }
            if let id = resolved.id, id != target.id { continue }
            if ownerError != .success || owner != pid || role == nil {
                incomplete = true; continue
            }
            if role != "AXWindow" {
                if resolved.id == target.id { incomplete = true }
                continue
            }
            if resolved.id == target.id {
                numbered.append(StripEvidenceAXWindow(element: element, numbered: true,
                    mapping: resolved.label, frame: frame))
            } else {
                if frame?.isUsable != true ||
                    (numberError != .success && numberError != .attributeUnsupported && numberError != .noValue) ||
                    (numberError == .success && (attributeNumber == nil || attributeNumber == 0)) {
                    incomplete = true
                }
                if let frame, let cg = target.frame, frame.approximatelyMatches(cg) {
                    geometry.append(StripEvidenceAXWindow(element: element, numbered: false,
                        mapping: "uniqueBidirectionalGeometry", frame: frame))
                }
            }
        }
        guard safe() else { return (nil, "budgetOrAuthorization") }
        guard !conflict else { return (nil, "conflictingWindowNumbers") }
        guard !incomplete else { return (nil, "AXEnumerationIncomplete") }
        if numbered.count == 1 { return (numbered[0], numbered[0].mapping) }
        if numbered.count > 1 { return (nil, "duplicateAXNumber") }
        guard geometry.count == 1, let frame = geometry.first?.frame,
              !all.contains(where: { $0.pid == pid && $0.frame == nil }),
              all.filter({ $0.pid == pid && ($0.frame?.approximatelyMatches(frame) ?? false) }).count == 1
        else { return (nil, "geometryMissingOrAmbiguous") }
        return (geometry[0], "uniqueBidirectionalGeometry")
    }

    // An omitted window may also disappear from the app's AXWindows list.
    // Probe the retained handle separately; never treat this as fresh
    // enumeration or substitute it for CFEqual against a newly mapped object.
    private func probeRetainedStripAX(_ old: StripEvidenceAXWindow, id: WindowID,
                                      expectedPID: pid_t?, useSPI: Bool, phase: String,
                                      safe: () -> Bool, log: (String) -> Void) {
        guard safe() else {
            log("Strip evidence retained AX phase=\(phase) id=\(id) status=budgetOrAuthorization")
            return
        }
        var owner: pid_t = 0
        let ownerError = AXUIElementGetPid(old.element, &owner)
        guard safe() else { return }
        let role = attribute(old.element, "AXRole") as? String
        guard safe() else { return }
        let (number, status): (WindowID?, String) = useSPI
            ? evidencePrivateNumber(old.element) : (nil, "controlNotPassed")
        guard safe() else { return }
        let frame = role == "AXWindow" && ownerError == .success && owner == expectedPID
            ? axFrame(old.element) : nil
        let bounds = frame.map { [$0.x, $0.y, $0.width, $0.height] }
        log("Strip evidence retained AX phase=\(phase) id=\(id) " +
            "owner=\(owner) ownerError=\(ownerError.rawValue) ownerMatches=\(ownerError == .success && owner == expectedPID) " +
            "role=\(String(describing: role)) spiNumber=\(String(describing: number)) spiStatus=\(status) " +
            "numberMatches=\(number == id) frame=\(String(describing: bounds)) " +
            "authorizationCleanAtEnd=\(safe()) freshEnumeration=false authorizationUse=none")
    }

    private func stripEvidenceSample(tracked: Set<WindowID>, observation: AXObservationIdentity,
                                     space: UInt64, phase: String, budget: TimeInterval,
                                     priority: Set<WindowID> = [], useSPI: Bool,
                                     retained: [WindowID: StripEvidenceAXWindow] = [:],
                                     log: (String) -> Void) -> StripEvidenceSample {
        let start = ProcessInfo.processInfo.systemUptime
        let deadline = start + budget
        func safe() -> Bool {
            ProcessInfo.processInfo.systemUptime < deadline && spaces.current() == space &&
                activeAXObservation() == observation
        }
        let snapshot = safe() ? evidenceCGRows() : nil
        let rows = snapshot?.rows.filter { tracked.contains($0.id) }
        let scannedRows = snapshot?.materializedRows ?? 0
        var ax: [WindowID: StripEvidenceAXWindow] = [:]
        var launch: [WindowID: Date] = [:]
        for id in tracked.intersection(priority).sorted() + tracked.subtracting(priority).sorted() {
            let matches = rows?.filter { $0.id == id } ?? []
            if matches.count == 1, let row = matches.first, let pid = row.pid {
                launch[id] = NSRunningApplication(processIdentifier: pid)?.launchDate
            }
            guard safe(), let snapshot, matches.count == 1, let row = matches.first else {
                log("Strip evidence AX phase=\(phase) id=\(id) status=CGOrBudgetOrAuthorizationUnavailable")
                continue
            }
            let (mapped, status) = evidenceAXWindow(row, all: snapshot.rows, useSPI: useSPI,
                                                    phase: phase, log: log, safe: safe)
            if let mapped { ax[id] = mapped }
            let frame = mapped?.frame.map { [$0.x, $0.y, $0.width, $0.height] }
            log("Strip evidence AX phase=\(phase) id=\(id) status=\(status) " +
                "frame=\(String(describing: frame)) processLaunch=\(String(describing: launch[id]))")
            if priority.contains(id), let old = retained[id] {
                probeRetainedStripAX(old, id: id, expectedPID: row.pid, useSPI: useSPI,
                                     phase: phase, safe: safe, log: log)
            }
        }
        let clean = spaces.current() == space && activeAXObservation() == observation
        let end = ProcessInfo.processInfo.systemUptime
        log("Strip evidence sample phase=\(phase) startUptime=\(start) endUptime=\(end) " +
            "elapsed=\(end-start) budget=\(budget) budgetExceeded=\(end > deadline) " +
            "observationClean=\(clean) tracked=\(tracked.sorted()) cgAvailable=\(rows != nil) " +
            "rawRowsReturned=\(snapshot?.rawRowsReturned.description ?? "unavailable") " +
            "materializedRows=\(snapshot?.materializedRows.description ?? "unavailable") " +
            "scannedRows=\(scannedRows) acquisitionBounded=false materializationBounded=false " +
            "downstreamTruncated=false CGrows=\(String(describing: rows?.map { $0.diagnostics }))")
        return StripEvidenceSample(rows: rows, ax: ax, processLaunch: launch, tracked: tracked,
                                   started: start, ended: end, observationClean: clean)
    }

    // Opt-in, read-only cross-layer evidence. SkyLight reports desktop Space
    // placement and order-in state; neither is Stage Manager group membership.
    func captureStageContinuityEvidence(ids: [WindowID], represented: Set<WindowID>,
                                        exposedGroups: Set<Set<WindowID>>,
                                        expectedSpace: UInt64, phase: String,
                                        log: (String) -> Void) -> StageContinuityEvidenceSample {
        let start = ProcessInfo.processInfo.systemUptime
        let activeBefore = spaces.current()
        let unique = Array(Set(ids).sorted())
        let selected = Array(unique.prefix(StageEvidencePolicy.maximumWindowIDs))
        let limitTruncated = unique.count > selected.count
        var windows: [WindowID: WindowServerWindowEvidence] = [:]
        for id in selected {
            guard canContinue(), spaces.current() == expectedSpace else { break }
            let evidence = spaces.windowEvidence(id)
            windows[id] = evidence
            let active = spaces.current()
            log("Stage evidence SkyLight phase=\(phase) id=\(id) " +
                "spaces=\(evidence.spaces.diagnostic) order=\(evidence.order.diagnostic) " +
                "spacesSymbol=\(evidence.spacesSymbol) spaceSelector=7 orderSymbol=\(evidence.orderSymbol) " +
                "activeSpace=\(String(describing: active)) stageGroupContinuity=unproven")
        }
        let activeAfterWindows = spaces.current()
        inspectStageEvidenceAXSchema(phase: phase, expectedSpace: expectedSpace,
            exposedGroups: exposedGroups, log: log)
        inspectWindowManagerCG(phase: phase, expectedSpace: expectedSpace, log: log)
        inspectUnrepresentedInventory(represented: represented, tracked: windows,
            phase: phase, expectedSpace: expectedSpace, log: log)
        let activeAfter = spaces.current()
        let truncated = limitTruncated || windows.count != selected.count
        let bracketMatches = activeBefore == expectedSpace && activeAfterWindows == expectedSpace &&
            activeAfter == expectedSpace && canContinue() && windows.count == selected.count
        log("Stage evidence SkyLight sample phase=\(phase) requested=\(unique.count) sampled=\(windows.count) " +
            "truncated=\(truncated) startUptime=\(start) endUptime=\(ProcessInfo.processInfo.systemUptime) " +
            "activeSpaceBefore=\(String(describing: activeBefore)) activeSpaceAfter=\(String(describing: activeAfter)) " +
            "bracketMatches=\(bracketMatches) stageGroupContinuity=unproven authorizationUse=none")
        return StageContinuityEvidenceSample(activeSpaceBefore: activeBefore, activeSpaceAfter: activeAfter,
            windows: windows, started: start, ended: ProcessInfo.processInfo.systemUptime,
            bracketMatches: bracketMatches, truncated: truncated)
    }

    // Independent CG metadata inventory, not a stage inventory. Include regular
    // apps even when hidden; exclude desktop/non-layer-zero/tiny or malformed
    // rows. An unrepresented candidate might be minimized, hidden, on another
    // Space, or simply absent from the actionable AX strip.
    private func inspectUnrepresentedInventory(represented: Set<WindowID>,
                                                tracked: [WindowID: WindowServerWindowEvidence],
                                                phase: String, expectedSpace: UInt64,
                                                log: (String) -> Void) {
        let start = ProcessInfo.processInfo.systemUptime
        let deadline = start + 0.8
        let activeBefore = spaces.current()
        guard canContinue(), activeBefore == expectedSpace, let snapshot = evidenceCGRows() else {
            log("Stage evidence inventory phase=\(phase) status=unavailable acquisitionBounded=false materializationBounded=false stageGroupContinuity=unproven authorizationUse=none")
            return
        }
        let postCopyInventoryLimit = 2048
        let rows = snapshot.rows
        let scannedRows = min(rows.count, postCopyInventoryLimit)
        let accounting = StageEvidenceCGSnapshotAccounting(
            rawRowsReturned: snapshot.rawRowsReturned,
            materializedRows: snapshot.materializedRows,
            scannedRows: scannedRows,
            postCopyProcessingLimit: postCopyInventoryLimit
        )
        let regularPIDs = Set(NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular
        }.map(\.processIdentifier))
        let eligible = rows.prefix(postCopyInventoryLimit).filter { row in
            guard let pid = row.pid, pid != ownPID, regularPIDs.contains(pid),
                  row.layer == 0, row.frame?.isUsable == true else { return false }
            return row.id != 0 && !represented.contains(row.id)
        }
        let grouped = Dictionary(grouping: eligible, by: \.id)
        let ambiguous = grouped.values.filter { $0.count != 1 }.count
        let unique = Set(grouped.keys.filter { grouped[$0]?.count == 1 })
        let selection = StageEvidencePolicy.inventorySelection(candidates: unique, represented: represented)
        var sampled: [WindowID] = []
        for id in selection.selected {
            guard canContinue(), spaces.current() == expectedSpace,
                  ProcessInfo.processInfo.systemUptime < deadline,
                  let row = grouped[id]?.first else { break }
            let evidence = tracked[id] ?? spaces.windowEvidence(id)
            sampled.append(id)
            log("Stage evidence inventory window phase=\(phase) \(row.diagnostics) " +
                "spaces=\(evidence.spaces.diagnostic) order=\(evidence.order.diagnostic) " +
                "spaceSampleSource=\(tracked[id] == nil ? "inventory" : "tracked") " +
                "classification=unrepresentedCGCandidate stageGroupContinuity=unproven authorizationUse=none")
        }
        let activeAfter = spaces.current()
        let bracketMatches = canContinue() && activeBefore == expectedSpace && activeAfter == expectedSpace
        let inventorySelectionTruncated = selection.truncated
        let inventorySampleTruncated = sampled.count != selection.selected.count
        let truncated = accounting.downstreamTruncated || inventorySelectionTruncated || inventorySampleTruncated
        log("Stage evidence inventory summary phase=\(phase) snapshot={\(accounting.diagnostic)} " +
            "represented=\(represented.sorted()) eligibleUnique=\(selection.total) ambiguousIDs=\(ambiguous) " +
            "selected=\(selection.selected) sampled=\(sampled) inventorySelectionTruncated=\(inventorySelectionTruncated) " +
            "inventorySampleTruncated=\(inventorySampleTruncated) truncated=\(truncated) bracketMatches=\(bracketMatches) " +
            "scope=regularLayerZeroUsableBounds metadataOnly=true stageGroupContinuity=unproven authorizationUse=none")
    }

    // WindowManager-owned windows may be thumbnail surfaces or unrelated UI.
    // Keep their metadata separate from app-window inventory and AX membership.
    // Do not infer an app window ID or group from preview geometry.
    private func inspectWindowManagerCG(phase: String, expectedSpace: UInt64,
                                        log: (String) -> Void) {
        let start = ProcessInfo.processInfo.systemUptime
        let deadline = start + 0.8
        guard canContinue(), spaces.current() == expectedSpace, root() != nil,
              let pid = cachedPID else {
            log("Stage evidence WM CG summary phase=\(phase) status=unavailable authorizationUse=none")
            return
        }
        guard let allSnapshot = evidenceCGRows(), canContinue(), spaces.current() == expectedSpace,
              ProcessInfo.processInfo.systemUptime < deadline,
              let onScreenSnapshot = evidenceCGRows(options: [.optionOnScreenOnly, .excludeDesktopElements]) else {
            log("Stage evidence WM CG summary phase=\(phase) status=unavailableOrBudget acquisitionBounded=false materializationBounded=false authorizationUse=none")
            return
        }
        let postCopyWindowManagerLimit = 2048
        let detailLimit = 48
        let allRows = allSnapshot.rows
        let onScreenRows = onScreenSnapshot.rows
        let allScannedRows = min(allRows.count, postCopyWindowManagerLimit)
        let onScreenScannedRows = min(onScreenRows.count, postCopyWindowManagerLimit)
        let allAccounting = StageEvidenceCGSnapshotAccounting(
            rawRowsReturned: allSnapshot.rawRowsReturned,
            materializedRows: allSnapshot.materializedRows,
            scannedRows: allScannedRows,
            postCopyProcessingLimit: postCopyWindowManagerLimit
        )
        let onScreenAccounting = StageEvidenceCGSnapshotAccounting(
            rawRowsReturned: onScreenSnapshot.rawRowsReturned,
            materializedRows: onScreenSnapshot.materializedRows,
            scannedRows: onScreenScannedRows,
            postCopyProcessingLimit: postCopyWindowManagerLimit
        )
        let candidates = allRows.prefix(postCopyWindowManagerLimit).filter { $0.pid == pid }
        let screenIDs = Set(onScreenRows.prefix(postCopyWindowManagerLimit).filter { $0.pid == pid }.map(\.id))
        var sampled = 0
        for row in candidates.prefix(detailLimit) {
            guard canContinue(), spaces.current() == expectedSpace,
                  ProcessInfo.processInfo.systemUptime < deadline else { break }
            sampled += 1
            log("Stage evidence WM CG row phase=\(phase) \(row.diagnostics) " +
                "inFreshOnScreenPrefix=\(screenIDs.contains(row.id)) " +
                "classification=windowManagerOwnedSurface groupAssociation=unknown authorizationUse=none")
        }
        let bracketMatches = canContinue() && spaces.current() == expectedSpace &&
            cachedPID == pid && NSRunningApplication(processIdentifier: pid)?.isTerminated == false
        let detailSampleTruncated = sampled < candidates.count
        let downstreamTruncated = allAccounting.downstreamTruncated || onScreenAccounting.downstreamTruncated
        log("Stage evidence WM CG summary phase=\(phase) pid=\(pid) allSnapshot={\(allAccounting.diagnostic)} " +
            "onScreenSnapshot={\(onScreenAccounting.diagnostic)} ownerCandidates=\(candidates.count) sampled=\(sampled) " +
            "detailSampleTruncated=\(detailSampleTruncated) downstreamTruncated=\(downstreamTruncated) " +
            "bracketMatches=\(bracketMatches) startUptime=\(start) endUptime=\(ProcessInfo.processInfo.systemUptime) " +
            "atomic=false groupAssociation=unknown stageGroupContinuity=unproven authorizationUse=none")
    }

    // Survey AX metadata names and alternate structural edges without reading
    // titles, descriptions or window contents. Only structural values are read; this is still AX data,
    // so it is separate from the independent SkyLight observations.
    private func inspectStageEvidenceAXSchema(phase: String, expectedSpace: UInt64,
                                              exposedGroups: Set<Set<WindowID>>,
                                              log: (String) -> Void) {
        let start = ProcessInfo.processInfo.systemUptime
        let deadline = start + 0.8
        guard let root = root() else {
            log("Stage evidence AX schema phase=\(phase) rootUnavailable=true stageGroupContinuity=unproven")
            return
        }
        let edges = ["AXChildren", "AXWindows", "AXContents", "AXRows", "AXVisibleChildren",
                     "AXSelectedChildren", "AXParent", "AXTopLevelUIElement", "AXWindow",
                     "AXFocusedUIElement", "AXFocusedWindow"]
        var stack: [(AXUIElement, Int, String, Int)] = [(root, 0, "application", 0)]
        var scheduled = 1
        var outsideStripRecords = 0
        var partialOverlapRecords = 0
        var actionableOutsideRecords = 0
        var foreignOwnerEdges = 0
        var seen: [AXUIElement] = []
        var visited = 0
        var failures = 0
        var truncated = false
        func safe() -> Bool {
            ProcessInfo.processInfo.systemUptime < deadline &&
                spaces.current() == expectedSpace && canContinue()
        }
        while let (element, depth, edge, parent) = stack.popLast() {
            guard visited < 80, depth <= 16, safe() else { truncated = true; break }
            if let previous = seen.firstIndex(where: { CFEqual($0, element) }) {
                log("Stage evidence AX edge phase=\(phase) from=\(parent) via=\(edge) to=\(previous + 1) reused=true")
                continue
            }
            // Do not traverse into other applications through focus links.
            var owner: pid_t = 0
            guard AXUIElementGetPid(element, &owner) == .success, owner == cachedPID else {
                foreignOwnerEdges += 1
                log("Stage evidence AX edge phase=\(phase) from=\(parent) via=\(edge) status=foreignOrUnknownOwner")
                continue
            }
            seen.append(element)
            visited += 1
            var rawAttributes: CFArray?
            let attributeError = AXUIElementCopyAttributeNames(element, &rawAttributes)
            let attributes = attributeError == .success ? (rawAttributes as? [String] ?? []) : []
            if attributeError != .success && attributeError != .attributeUnsupported && attributeError != .noValue { failures += 1 }
            guard safe() else { truncated = true; break }

            var rawParameterized: CFArray?
            let parameterizedError = AXUIElementCopyParameterizedAttributeNames(element, &rawParameterized)
            let parameterized = parameterizedError == .success ? (rawParameterized as? [String] ?? []) : []
            if parameterizedError != .success && parameterizedError != .attributeUnsupported && parameterizedError != .noValue { failures += 1 }
            guard safe() else { truncated = true; break }

            let role = attribute(element, "AXRole") as? String ?? "unknown"
            guard safe() else { truncated = true; break }
            let identifier = attribute(element, "AXIdentifier") as? String
            guard safe() else { truncated = true; break }
            var rawIDs: CFTypeRef?
            let idsError = AXUIElementCopyAttributeValue(element, "AXWindowsIDs" as CFString, &rawIDs)
            let numbers = idsError == .success ? (rawIDs as? [NSNumber]) : nil
            let ordered = numbers?.map(\.uint32Value)
            let groupIDs = ordered.map { Set($0.filter { $0 != 0 }).sorted() }
            let idsType: String
            if let rawIDs {
                idsType = CFGetTypeID(rawIDs) == CFArrayGetTypeID() ?
                    (numbers != nil ? "numberArray" : "otherArray") : "otherCFType:\(CFGetTypeID(rawIDs))"
            } else { idsType = "none" }
            guard safe() else { truncated = true; break }
            let actionNames = actions(element).sorted()
            guard safe() else { truncated = true; break }
            let actionable = role == "AXButton" && actionNames.contains("AXAddToStage")
            if let ordered {
                let record = StageEvidenceGroupRecord.classify(ordered, actionable: actionable,
                    exposedGroups: exposedGroups)
                if record == .actionableOutsideExposedGroups { actionableOutsideRecords += 1 }
                if record == .nonActionableOutsideStrip { outsideStripRecords += 1 }
                if record == .nonActionablePartialOverlap { partialOverlapRecords += 1 }
                log("Stage evidence AX groupRecord phase=\(phase) node=\(visited) ids=\(ordered) " +
                    "class=\(record.rawValue) actionable=\(actionable) authorizationUse=none stageGroupContinuity=unproven")
            }
            let frame = attributes.contains("AXPosition") && attributes.contains("AXSize") && safe() ?
                axFrame(element) : nil
            let bounds = frame.map { [$0.x, $0.y, $0.width, $0.height] }
            guard safe() else { truncated = true; break }
            let values = groupIDs.map { String(describing: $0) } ?? "none"
            log("Stage evidence AX edge phase=\(phase) from=\(parent) via=\(edge) to=\(visited) reused=false")
            log("Stage evidence AX schema phase=\(phase) node=\(visited) depth=\(depth) edge=\(edge) bounds=\(String(describing: bounds)) " +
                "role=\(role) identifier=\(String(describing: identifier)) windowsIDs=\(values) " +
                "orderedWindowsIDs=\(String(describing: ordered)) windowsIDsType=\(idsType) windowsIDsError=\(idsError.rawValue) " +
                "attributes=\(attributes.sorted()) parameterized=\(parameterized.sorted()) actions=\(actionNames)")
            guard safe() else { truncated = true; break }

            for name in edges.reversed() where attributes.contains(name) {
                var raw: CFTypeRef?
                let error = AXUIElementCopyAttributeValue(element, name as CFString, &raw)
                guard safe() else { truncated = true; break }
                if error == .success, let raw {
                    let children: [AXUIElement]
                    if CFGetTypeID(raw) == AXUIElementGetTypeID() {
                        children = [raw as! AXUIElement]
                    } else {
                        children = (raw as? [AXUIElement]) ?? []
                    }
                    let remaining = max(0, 160 - scheduled)
                    let accepted = Array(children.prefix(min(32, remaining)))
                    if accepted.count < children.count { truncated = true }
                    stack.append(contentsOf: accepted.map { ($0, depth + 1, name, visited) })
                    scheduled += accepted.count
                } else if error != .attributeUnsupported && error != .noValue {
                    failures += 1
                }
            }
            if truncated { break }
        }
        log("Stage evidence AX schema summary phase=\(phase) visited=\(visited) truncated=\(truncated) " +
            "failures=\(failures) scheduled=\(scheduled) nonActionableOutsideStrip=\(outsideStripRecords) " +
            "nonActionablePartialOverlap=\(partialOverlapRecords) actionableOutsideExposedGroups=\(actionableOutsideRecords) " +
            "foreignOrUnknownOwnerEdges=\(foreignOwnerEdges) startUptime=\(start) endUptime=\(ProcessInfo.processInfo.systemUptime) " +
            "stageGroupContinuity=unproven authorizationUse=none")
    }

    func captureStripEvidence(original: Snapshot, group: Set<WindowID>,
                              observation: AXObservationIdentity, context: DragRestorationContext,
                              log: (String) -> Void) -> StripEvidenceCapture? {
        let tracked = original.groups.subtracting([group]).reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        guard !tracked.isEmpty, tracked.count <= 8 else {
            log("Strip evidence before skipped trackedCount=\(tracked.count) limit=8")
            return nil
        }
        log("Strip evidence begin observerID=\(observation.observer) inputBoundaryUptime=\(observation.inputBoundary) " +
            "source=\(group.sorted()) unrelated=\(original.groups.subtracting([group]).map { $0.sorted() })")
        let before = read()
        let control = evidenceSPIControl(element: context.destinationElement, expected: context.plan.destination.id,
            observation: observation, space: original.space, phase: "beforeAX", log: log)
        let sample = stripEvidenceSample(tracked: tracked, observation: observation, space: original.space,
                                        phase: "beforeAX", budget: 0.8, useSPI: control, log: log)
        let after = read()
        let bracketMatches = before?.snapshot == original && after?.snapshot == original
        log("Strip evidence before bracketMatchesOriginal=\(bracketMatches) " +
            "beforeReadAvailable=\(before != nil) afterReadAvailable=\(after != nil)")
        return StripEvidenceCapture(original: original, group: group, observation: observation,
                                    sample: sample, beforeBracketMatches: bracketMatches,
                                    controlElement: context.destinationElement,
                                    controlID: context.plan.destination.id, spiControlPassed: control)
    }

    func finishStripEvidence(_ capture: StripEvidenceCapture, refused: Snapshot, log: (String) -> Void) {
        let originalUnrelated = capture.original.groups.subtracting([capture.group])
        let removed = originalUnrelated.subtracting(refused.groups)
        let priority = removed.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        let before = read()
        let control = evidenceSPIControl(element: capture.controlElement, expected: capture.controlID,
            observation: capture.observation, space: capture.original.space, phase: "afterRefusal", log: log)
        let sample = stripEvidenceSample(tracked: capture.sample.tracked, observation: capture.observation,
                                        space: capture.original.space, phase: "afterRefusal", budget: 1.2,
                                        priority: priority, useSPI: capture.spiControlPassed && control,
                                        retained: capture.sample.ax, log: log)
        let after = read()
        let bracketMatches = before?.snapshot == refused && after?.snapshot == refused
        let clean = capture.sample.observationClean && sample.observationClean &&
            activeAXObservation() == capture.observation
        log("Strip evidence comparison observerID=\(capture.observation.observer) " +
            "beforeBracketMatches=\(capture.beforeBracketMatches) bracketMatchesRefusal=\(bracketMatches) observationClean=\(clean) " +
            "spiControlBefore=\(capture.spiControlPassed) spiControlAfter=\(control) " +
            "removedGroups=\(removed.map { $0.sorted() }) authorizationUse=none")
        for id in capture.sample.tracked.sorted() {
            let oldRows = capture.sample.rows?.filter { $0.id == id }
            let newRows = sample.rows?.filter { $0.id == id }
            let oldPID = oldRows?.first?.pid, newPID = newRows?.first?.pid
            let ownerMatches = oldPID.flatMap { old in newPID.map { old == $0 } }
            let processMatches = capture.sample.processLaunch[id].flatMap { old in
                sample.processLaunch[id].map { old == $0 }
            }
            let oldAX = capture.sample.ax[id], newAX = sample.ax[id]
            let axMatches = oldAX.flatMap { old in newAX.map { CFEqual(old.element, $0.element) } }
            let identity = StripEvidenceIdentity.classify(beforeCount: oldRows?.count, afterCount: newRows?.count,
                ownerMatches: ownerMatches, processMatches: processMatches, axMatches: axMatches,
                numberedBoth: oldAX?.numbered == true && newAX?.numbered == true)
            let oldFrame = oldRows?.first?.frame
            let newFrame = newRows?.first?.frame
            let frameMatches = oldFrame.flatMap { old in newFrame.map { old.approximatelyMatches($0) } }
            log("Strip evidence identity id=\(id) status=\(identity.rawValue) " +
                "inRefusedVisible=\(refused.visible.contains(id)) " +
                "inRefusedStrip=\(refused.groups.contains { $0.contains(id) }) " +
                "beforePID=\(String(describing: oldPID)) afterPID=\(String(describing: newPID)) " +
                "processMatches=\(String(describing: processMatches)) axCFEqual=\(String(describing: axMatches)) " +
                "beforeMapping=\(oldAX?.mapping ?? "unavailable") afterMapping=\(newAX?.mapping ?? "unavailable") " +
                "cgFrameMatches=\(String(describing: frameMatches)) beforeBracketMatches=\(capture.beforeBracketMatches) bracketMatches=\(bracketMatches) " +
                "observationClean=\(clean) stageGroupContinuity=unproven")
        }
        inspectStripEvidenceTree(observation: capture.observation, space: capture.original.space, log: log)
    }

    // Best-effort AX inventory beyond recognized actionable strip buttons.
    // An incomplete scan, or absence of an ID, is never proof of absence.
    private func inspectStripEvidenceTree(observation: AXObservationIdentity, space: UInt64,
                                          log: (String) -> Void) {
        let start = ProcessInfo.processInfo.systemUptime
        let deadline = start + 0.8
        guard let root = root() else { log("Strip evidence AX tree rootUnavailable=true"); return }
        var stack: [(AXUIElement, Int)] = [(root, 0)]
        var visited = 0
        var found: [String] = []
        var childrenFailures = 0
        var idReadFailures = 0
        var truncated = false
        func safe() -> Bool {
            ProcessInfo.processInfo.systemUptime < deadline && spaces.current() == space &&
                activeAXObservation() == observation
        }
        while let (element, depth) = stack.popLast() {
            guard visited < 80, depth <= 16, safe() else { truncated = true; break }
            visited += 1
            var raw: CFTypeRef?
            let error = AXUIElementCopyAttributeValue(element, "AXWindowsIDs" as CFString, &raw)
            if error == .success, let values = raw as? [NSNumber] {
                let group = Set(values.map(\.uint32Value).filter { $0 != 0 })
                if !group.isEmpty {
                    guard safe() else { truncated = true; break }
                    let role = attribute(element, "AXRole") as? String ?? "unknown"
                    guard safe() else { truncated = true; break }
                    let actionable = actions(element).contains("AXAddToStage")
                    found.append("depth=\(depth):role=\(role):addToStage=\(actionable):ids=\(group.sorted())")
                }
            } else if error != .attributeUnsupported && error != .noValue { idReadFailures += 1 }
            guard safe() else { truncated = true; break }
            var children: CFTypeRef?
            let childError = AXUIElementCopyAttributeValue(element, "AXChildren" as CFString, &children)
            if childError == .success, let elements = children as? [AXUIElement] {
                stack.append(contentsOf: elements.map { ($0, depth + 1) })
            } else if childError != .attributeUnsupported && childError != .noValue { childrenFailures += 1 }
        }
        log("Strip evidence AX tree visited=\(visited) truncated=\(truncated) " +
            "childrenFailures=\(childrenFailures) idReadFailures=\(idReadFailures) " +
            "startUptime=\(start) endUptime=\(ProcessInfo.processInfo.systemUptime) " +
            "observedIDNodes=\(found) fullStageInventory=unproven authorizationUse=none")
    }

    func add(_ ids: Set<WindowID>, expected: Snapshot,
             context: DragRestorationContext,
             preserving: DragRestorationContext? = nil,
             originalObservation: AXObservationIdentity? = nil) -> AXError? {
        let pid = pid_t(context.plan.destination.pid)
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.20)
        guard let focused = focusedWindow(app), CFEqual(focused, context.destinationElement),
              let fresh = read(), fresh.snapshot == expected,
              contextMatches(context, reading: fresh, sourcesVisible: false),
              preservedGeometryMatches(preserving, reading: fresh),
              let match = currentButton(ids, expected: expected, foregroundPID: pid),
              let focusBeforeAdd = focusedWindow(app), CFEqual(focusBeforeAdd, context.destinationElement),
              axObservationSafe(), inputIsIdle(), canContinue(),
              let since = axInputSince,
              originalObservation.map({ identity in
                  axObserver?.observationID == identity.observer &&
                      identity.inputBoundary == since
              }) ?? true,
              ProcessInfo.processInfo.systemUptime - since <= ResidualAXPolicy.requestAge,
              spaces.current() == expected.space,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
              canContinue() else { return nil }
        return AXUIElementPerformAction(match.element, "AXAddToStage" as CFString)
    }

    // Re-resolve PID/window/frame mapping and compare the retained AX element.
    // Read-only revalidation of members repaired in an earlier AX step.
    // Both CG and AX geometry must still match the original captured frame.
    private func preservedGeometryMatches(_ context: DragRestorationContext?,
                                          reading: Reading) -> Bool {
        guard let context else { return true }
        guard reading.snapshot.space == context.plan.space,
              contextMatches(context, reading: reading, sourcesVisible: true) else { return false }
        for target in context.plan.originalWindows.values {
            let rows = reading.windows.filter { $0.id == target.id }
            guard rows.count == 1, rows[0].pid == target.pid,
                  WindowFrame(rows[0].frame).approximatelyMatches(target.frame),
                  let element = context.sourceElements[target.id],
                  let frame = axFrame(element), frame.approximatelyMatches(target.frame)
            else { return false }
        }
        return true
    }

    private func contextMatches(_ context: DragRestorationContext, reading: Reading,
                                sourcesVisible: Bool) -> Bool {
        let plan = context.plan
        let target = plan.destination
        let dest = reading.windows.filter { $0.id == target.id }
        guard dest.count == 1, dest[0].pid == target.pid,
              WindowFrame(dest[0].frame).approximatelyMatches(target.frame),
              let destination = resolveAXWindow(pid: target.pid, id: target.id, frame: dest[0].frame),
              CFEqual(destination, context.destinationElement) else { return false }
        for id in plan.group {
            guard let source = plan.originalWindows[id], let captured = context.sourceElements[id] else { return false }
            let candidates = reading.windows.filter { $0.id == id }
            if sourcesVisible {
                guard candidates.count == 1, candidates[0].pid == source.pid else { return false }
            } else if !candidates.isEmpty { return false }
            let frame = sourcesVisible ? candidates[0].frame : source.frame.rect
            guard let element = resolveAXWindow(pid: source.pid, id: id, frame: frame),
                  CFEqual(element, captured) else { return false }
            if sourcesVisible && stageWindow(for: element, pid: source.pid, among: reading.windows)?.id != id {
                return false
            }
        }
        return true
    }


    private func axFrame(_ element: AXUIElement) -> WindowFrame? {
        guard let position = attribute(element, "AXPosition"),
              CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(element, "AXSize"),
              CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent) else { return nil }
        return WindowFrame(CGRect(origin: origin, size: extent))
    }

    private func axWindowNumber(_ element: AXUIElement) -> WindowID? {
        (attribute(element, "AXWindowNumber") as? NSNumber)?.uint32Value
    }

    private func isSettable(_ element: AXUIElement, _ name: String) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(element, name as CFString, &settable) == .success
            && settable.boolValue
    }

    private func resolveAXWindow(pid: pid_t, id: WindowID, frame: CGRect) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.20)
        guard let windows = attribute(app, "AXWindows") as? [AXUIElement] else { return nil }
        let target = WindowFrame(frame)
        let evidence = windows.map { element -> AXWindowIdentityEvidence in
            let number = axWindowNumber(element)
            guard number == nil || number == id else {
                return AXWindowIdentityEvidence(number: number, frame: nil, validOwnerAndRole: false)
            }
            var owner: pid_t = 0
            let valid = AXUIElementGetPid(element, &owner) == .success && owner == pid &&
                attribute(element, "AXRole") as? String == "AXWindow"
            return AXWindowIdentityEvidence(number: number, frame: valid ? axFrame(element) : nil,
                                            validOwnerAndRole: valid)
        }
        guard let index = AXWindowIdentityPolicy.uniqueIndex(id: id, frame: target, candidates: evidence)
        else { return nil }
        return windows[index]
    }

    private func stageWindow(for element: AXUIElement, pid: pid_t,
                             among windows: [StageWindow]) -> StageWindow? {
        var owner: pid_t = 0
        guard AXUIElementGetPid(element, &owner) == .success, owner == pid,
              attribute(element, "AXRole") as? String == "AXWindow" else { return nil }
        if let number = axWindowNumber(element) {
            let numbered = windows.filter { $0.pid == pid && $0.id == number }
            if numbered.count == 1 {
                guard let frame = axFrame(element),
                      WindowFrame(numbered[0].frame).approximatelyMatches(frame, tolerance: 2) else { return nil }
                return numbered[0]
            }
            return nil
        }
        guard let frame = axFrame(element) else { return nil }
        let matching = windows.filter {
            $0.pid == pid && WindowFrame($0.frame).approximatelyMatches(frame, tolerance: 2)
        }
        return matching.count == 1 ? matching[0] : nil
    }

    // Capture exact pre-drag geometry and the destination's actual AX-focused
    // window. If either identity is ambiguous or non-restorable, refuse the
    // drag rather than knowingly sacrificing placement or focus.
    func captureDragRestoration(group: Set<WindowID>, previous: Reading?,
                                current: Reading) -> DragRestorationContext? {
        guard let previous, previous.snapshot.space == current.snapshot.space,
              group.isSubset(of: previous.snapshot.visible),
              let foregroundPID = current.foregroundPID,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == foregroundPID,
              let app = NSRunningApplication(processIdentifier: foregroundPID),
              !app.isTerminated, !app.isHidden else { return nil }

        let appElement = AXUIElementCreateApplication(foregroundPID)
        AXUIElementSetMessagingTimeout(appElement, 0.20)
        guard let focused = focusedWindow(appElement),
              attribute(focused, "AXRole") as? String == "AXWindow",
              actions(focused).contains("AXRaise"),
              let destination = stageWindow(for: focused, pid: foregroundPID, among: current.windows),
              let destinationAXFrame = axFrame(focused),
              destinationAXFrame.approximatelyMatches(WindowFrame(destination.frame), tolerance: 2),
              current.snapshot.visible.contains(destination.id),
              !group.contains(destination.id) else { return nil }

        let sourceWindows = previous.windows.filter { group.contains($0.id) }
        guard sourceWindows.count == group.count else { return nil }
        var original = [WindowID: WindowGeometry]()
        var sourceElements = [WindowID: AXUIElement]()
        for window in sourceWindows {
            guard let element = resolveAXWindow(pid: window.pid, id: window.id, frame: window.frame),
                  stageWindow(for: element, pid: window.pid, among: previous.windows)?.id == window.id,
                  isSettable(element, "AXPosition"), isSettable(element, "AXSize"),
                  let axOriginal = axFrame(element),
                  axOriginal.approximatelyMatches(WindowFrame(window.frame), tolerance: 2) else {
                return nil
            }
            original[window.id] = WindowGeometry(id: window.id, pid: Int32(window.pid),
                                                  frame: WindowFrame(window.frame))
            sourceElements[window.id] = element
        }
        let plan = DragRestorationPlan(
            space: previous.snapshot.space,
            group: group,
            expectedVisible: current.snapshot.visible.union(group),
            originalWindows: original,
            destination: WindowGeometry(id: destination.id, pid: Int32(destination.pid),
                                        frame: WindowFrame(destination.frame)))
        guard DragRestorationPolicy.isValid(plan),
              Set(sourceElements.keys) == group,
              sourceElements.values.allSatisfy({ !CFEqual($0, focused) }) else { return nil }
        let elements = Array(sourceElements.values)
        for i in elements.indices {
            for j in elements.indices where j > i {
                guard !CFEqual(elements[i], elements[j]) else { return nil }
            }
        }
        return DragRestorationContext(plan: plan, sourceElements: sourceElements,
                                      destinationElement: focused)
    }

    private func noInputSince(_ uptime: TimeInterval) -> Bool {
        let elapsed = ProcessInfo.processInfo.systemUptime - uptime
        guard elapsed >= 0 else { return false }
        let input: CGEventSourceStateID = .combinedSessionState
        let types: [CGEventType] = [
            .mouseMoved, .leftMouseDown, .leftMouseUp, .leftMouseDragged,
            .rightMouseDown, .rightMouseUp, .rightMouseDragged,
            .otherMouseDown, .otherMouseUp, .otherMouseDragged,
            .tabletPointer, .tabletProximity, .keyDown, .keyUp, .flagsChanged, .scrollWheel
        ]
        return types.allSatisfy {
            CGEventSource.secondsSinceLastEventType(input, eventType: $0) >= elapsed
        }
    }

    // One bounded, post-membership AX restoration. No synthetic input is
    // generated. A short age limit, unchanged stage, idle input and no-input-
    // since-post checks prevent delayed restoration from overriding the user.
    func restoreAfterDrag(_ context: DragRestorationContext, current: Reading,
                          postedAt: TimeInterval, viaAX: Bool = false,
                          preserving: DragRestorationContext? = nil,
                          absoluteDeadline: TimeInterval = .infinity,
                          log: (String) -> Void) -> DragRestorationResult {
        let plan = context.plan
        let failedAll = plan.group
        let foregroundPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let now = ProcessInfo.processInfo.systemUptime
        let inputSafe = restorationInputSafe(postedAt, viaAX: viaAX)
        let observerSafe = viaAX ? axObservationSafe() : lastDragProbeClean
        let policySafe = DragRestorationPolicy.canRestore(plan, current: current.snapshot,
                  foregroundPID: foregroundPID, now: now, postedAt: postedAt,
                  maxAge: 3, inputIdle: inputSafe && observerSafe)
        let managerSafe = stageManagerEnabled()
        let displaySafe = displayCount() == 1
        let spaceSafe = spaces.current() == plan.space
        let fresh = read()
        guard policySafe, now <= absoluteDeadline, managerSafe, displaySafe, spaceSafe,
              let fresh, fresh.snapshot.space == plan.space,
              fresh.snapshot == current.snapshot,
              fresh.snapshot.visible == plan.expectedVisible else {
            let failures = [
                policySafe ? nil : "policyForegroundDeadlineOrInput",
                inputSafe ? nil : "inputNotIdleOrChangedSincePost",
                observerSafe ? nil : "receiptObserverNotClean",
                managerSafe ? nil : "stageManagerOff",
                displaySafe ? nil : "displayCount",
                spaceSafe ? nil : "spaceChanged",
                fresh == nil ? "stageReadUnavailable" : nil,
                fresh?.snapshot.space == plan.space ? nil : "freshSpaceChanged",
                fresh?.snapshot.visible == plan.expectedVisible ? nil : "membershipChanged"
            ].compactMap { $0 }.joined(separator: ",")
            return DragRestorationResult(restoredWindows: [], failedWindows: failedAll,
                                         focusRestored: false, reason: "preflightRefused:\(failures)")
        }

        guard contextMatches(context, reading: fresh, sourcesVisible: true),
              preservedGeometryMatches(preserving, reading: fresh),
              restorationInputSafe(postedAt, viaAX: viaAX) else {
            return DragRestorationResult(restoredWindows: [], failedWindows: failedAll,
                                         focusRestored: false, reason: "identityOrInputChanged")
        }
        let currentByID = Dictionary(uniqueKeysWithValues: fresh.windows.map { ($0.id, $0) })
        guard let destinationNow = currentByID[plan.destination.id],
              Int32(destinationNow.pid) == plan.destination.pid,
              WindowFrame(destinationNow.frame).approximatelyMatches(plan.destination.frame, tolerance: 2) else {
            return DragRestorationResult(restoredWindows: [], failedWindows: failedAll,
                                         focusRestored: false, reason: "destinationWindowChanged")
        }

        let allowedPIDs = Set(plan.originalWindows.values.map(\.pid)).union([plan.destination.pid])
        // Fresh identity/Space/membership check before each write, then check
        // input and the independent cancellation generation again after AX reads.
        func mutationSafe(target: WindowGeometry, element: AXUIElement) -> Bool {
            guard canContinue(), restorationInputSafe(postedAt, viaAX: viaAX),
                  stageManagerEnabled(), displayCount() == 1,
                  let latest = read(), latest.snapshot == current.snapshot,
                  preservedGeometryMatches(preserving, reading: latest),
                  let destination = latest.windows.first(where: { $0.id == plan.destination.id && $0.pid == plan.destination.pid }),
                  WindowFrame(destination.frame).approximatelyMatches(plan.destination.frame),
                  let exactDestination = resolveAXWindow(pid: plan.destination.pid, id: plan.destination.id, frame: destination.frame),
                  CFEqual(exactDestination, context.destinationElement) else { return false }
            let identitiesSafe = (Array(plan.originalWindows.values) + [plan.destination]).allSatisfy { original in
                let windows = latest.windows.filter { $0.id == original.id }
                return windows.count == 1 && windows[0].pid == original.pid
            }
            let matches = latest.windows.filter { $0.id == target.id }
            guard identitiesSafe, matches.count == 1, matches[0].pid == target.pid,
                  let exact = resolveAXWindow(pid: target.pid, id: target.id, frame: matches[0].frame),
                  CFEqual(exact, element),
                  stageWindow(for: exact, pid: target.pid, among: latest.windows)?.id == target.id,
                  allowedPIDs.contains(Int32(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1)),
                  spaces.current() == plan.space,
                  restorationInputSafe(postedAt, viaAX: viaAX),
                  ProcessInfo.processInfo.systemUptime <= min(postedAt + 3, absoluteDeadline),
                  canContinue() else { return false }
            return true
        }

        var restored = Set<WindowID>()
        var failed = Set<WindowID>()
        var windowDetails = [WindowID: String]()
        for id in plan.group.sorted() {
            guard let original = plan.originalWindows[id],
                  let currentWindow = currentByID[id],
                  Int32(currentWindow.pid) == original.pid,
                  let element = context.sourceElements[id],
                  attribute(element, "AXRole") as? String == "AXWindow",
                  let before = axFrame(element),
                  before.approximatelyMatches(WindowFrame(currentWindow.frame), tolerance: 2),
                  isSettable(element, "AXPosition"), isSettable(element, "AXSize"),
                  spaces.current() == plan.space, restorationInputSafe(postedAt, viaAX: viaAX),
                  ProcessInfo.processInfo.systemUptime <= min(postedAt + 3, absoluteDeadline) else {
                failed.insert(id)
                windowDetails[id] = "identityOrSafetyPreflightFailed"
                continue
            }

            var succeeded = true
            var detail = "alreadyAtOriginalFrame"
            if !before.approximatelyMatches(original.frame) {
                var point = CGPoint(x: original.frame.x, y: original.frame.y)
                if let value = AXValueCreate(.cgPoint, &point),
                   mutationSafe(target: original, element: element) {
                    let error = AXUIElementSetAttributeValue(element, "AXPosition" as CFString, value)
                    succeeded = error == .success
                    detail = "positionAXError=\(error.rawValue)"
                } else {
                    succeeded = false
                    detail = "positionValueOrSafetyCheckFailed"
                }
            }
            if succeeded && (abs(before.width - original.frame.width) > 2
                             || abs(before.height - original.frame.height) > 2) {
                guard restorationInputSafe(postedAt, viaAX: viaAX), spaces.current() == plan.space,
                      ProcessInfo.processInfo.systemUptime <= min(postedAt + 3, absoluteDeadline) else {
                    succeeded = false
                    detail += " sizeSafetyCheckFailed"
                    if !succeeded { failed.insert(id) }
                    windowDetails[id] = detail
                    continue
                }
                var size = CGSize(width: original.frame.width, height: original.frame.height)
                if let value = AXValueCreate(.cgSize, &size),
                   mutationSafe(target: original, element: element) {
                    let error = AXUIElementSetAttributeValue(element, "AXSize" as CFString, value)
                    succeeded = error == .success
                    detail += " sizeAXError=\(error.rawValue)"
                } else {
                    succeeded = false
                    detail += " sizeValueOrSafetyCheckFailed"
                }
            }
            let after = axFrame(element)
            let actualAX = after.map { [$0.x, $0.y, $0.width, $0.height] }
            let target = original.frame
            detail += " target=\([target.x, target.y, target.width, target.height]) axReadback=\(String(describing: actualAX))"
            if succeeded, let after, after.approximatelyMatches(original.frame, tolerance: 2) {
                restored.insert(id)
                windowDetails[id] = detail + " readback=verified"
            } else {
                failed.insert(id)
                windowDetails[id] = detail + " readback=mismatch"
            }
        }

        let axVerified = restored
        guard let afterGeometry = read(), afterGeometry.snapshot == current.snapshot else {
            return DragRestorationResult(restoredWindows: [], failedWindows: failedAll,
                                         focusRestored: false, reason: "stageChangedAfterGeometry",
                                         windowDetails: windowDetails)
        }
        // First CG sample is diagnostic only. Do not latch a transient mismatch.
        for id in plan.group.sorted() {
            let original = plan.originalWindows[id]
            let window = afterGeometry.windows.first { $0.id == id }
            let frame = window.map { WindowFrame($0.frame) }
            let matches = original.map { target in
                window?.pid == target.pid &&
                (frame?.approximatelyMatches(target.frame) ?? false)
            } ?? false
            windowDetails[id] = (windowDetails[id] ?? "") +
                " firstCG=\(String(describing: frame.map { [$0.x, $0.y, $0.width, $0.height] })) firstCGMatches=\(matches)"
        }
        log("Drag restoration firstCG group=\(plan.group.sorted()) details=\(windowDetails) \(afterGeometry.diagnostics)")

        let firstIdentitiesSafe = (Array(plan.originalWindows.values) + [plan.destination]).allSatisfy { target in
            let windows = afterGeometry.windows.filter { $0.id == target.id }
            return windows.count == 1 && windows[0].pid == target.pid
        }
        guard firstIdentitiesSafe,
              let destinationAfterGeometry = afterGeometry.windows.first(where: { $0.id == plan.destination.id }),
              WindowFrame(destinationAfterGeometry.frame).approximatelyMatches(plan.destination.frame) else {
            return DragRestorationResult(restoredWindows: [], failedWindows: failedAll,
                                         focusRestored: false, reason: "identityOrDestinationChangedAfterGeometry",
                                         windowDetails: windowDetails)
        }

        var focusRestored = false
        var focusAttempted = false
        var focusReason = "focusPreflightRefused"
        let currentForeground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if allowedPIDs.contains(Int32(currentForeground ?? -1)),
           restorationInputSafe(postedAt, viaAX: viaAX), spaces.current() == plan.space,
           ProcessInfo.processInfo.systemUptime <= min(postedAt + 3, absoluteDeadline),
           let destinationAXFrame = axFrame(context.destinationElement),
           destinationAXFrame.approximatelyMatches(plan.destination.frame, tolerance: 2),
           let destinationApp = NSRunningApplication(processIdentifier: pid_t(plan.destination.pid)),
           !destinationApp.isTerminated, !destinationApp.isHidden {
            let appElement = AXUIElementCreateApplication(pid_t(plan.destination.pid))
            AXUIElementSetMessagingTimeout(appElement, 0.20)
            guard mutationSafe(target: plan.destination, element: context.destinationElement) else {
                return DragRestorationResult(restoredWindows: [], failedWindows: failedAll,
                                             focusRestored: false, reason: "cancelledBeforeActivation",
                                             windowDetails: windowDetails)
            }
            let activated = destinationApp.activate(options: [.activateIgnoringOtherApps])
            if restorationInputSafe(postedAt, viaAX: viaAX), spaces.current() == plan.space,
               ProcessInfo.processInfo.systemUptime <= min(postedAt + 3, absoluteDeadline),
               let beforeRaise = read(), beforeRaise.snapshot == current.snapshot,
               let destinationBeforeRaise = beforeRaise.windows.first(where: { $0.id == plan.destination.id }),
               Int32(destinationBeforeRaise.pid) == plan.destination.pid,
               WindowFrame(destinationBeforeRaise.frame).approximatelyMatches(plan.destination.frame, tolerance: 2),
               restorationInputSafe(postedAt, viaAX: viaAX), spaces.current() == plan.space,
               ProcessInfo.processInfo.systemUptime <= min(postedAt + 3, absoluteDeadline),
               allowedPIDs.contains(Int32(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1)) {
                guard mutationSafe(target: plan.destination, element: context.destinationElement) else {
                    return DragRestorationResult(restoredWindows: [], failedWindows: failedAll,
                                                 focusRestored: false, reason: "cancelledBeforeRaise",
                                                 windowDetails: windowDetails)
                }
                focusAttempted = true
                let raised = AXUIElementPerformAction(context.destinationElement, "AXRaise" as CFString)
                if let finalReading = read(), finalReading.snapshot.space == plan.space,
                   finalReading.snapshot.visible == plan.expectedVisible,
                   let finalDestination = finalReading.windows.first(where: { $0.id == plan.destination.id }),
                   Int32(finalDestination.pid) == plan.destination.pid,
                   WindowFrame(finalDestination.frame).approximatelyMatches(plan.destination.frame, tolerance: 2),
                   let focused = focusedWindow(appElement),
                   let focusedWindow = stageWindow(for: focused, pid: pid_t(plan.destination.pid),
                                                   among: finalReading.windows),
                   focusedWindow.id == plan.destination.id,
                   NSWorkspace.shared.frontmostApplication?.processIdentifier == pid_t(plan.destination.pid) {
                    focusRestored = true
                    focusReason = "activated=\(activated) raiseError=\(raised.rawValue)"
                } else {
                    focusReason = "activated=\(activated) raiseError=\(raised.rawValue) verificationFailed"
                }
            } else {
                focusReason = "activated=\(activated) preRaiseSafetyCheckFailed"
            }
        }

        log("Drag restoration immediateFocus group=\(plan.group.sorted()) verified=\(focusRestored) reason=\(focusReason)")
        // No more writes below this line. The existing three-second mutation
        // deadline remains unchanged. Allow at most 1.2 seconds of read-only
        // settling, capped by the existing four-second post-drag window.
        let settleDeadline = min(absoluteDeadline, min(postedAt + 4, ProcessInfo.processInfo.systemUptime + 1.2))
        var verifier = DragSettlingVerifier(expected: plan.group, deadline: settleDeadline)
        let appElement = AXUIElementCreateApplication(pid_t(plan.destination.pid))
        AXUIElementSetMessagingTimeout(appElement, 0.20)
        func safeNow() -> Bool {
            stageManagerEnabled() && displayCount() == 1 &&
                spaces.current() == plan.space && restorationInputSafe(postedAt, viaAX: viaAX) &&
                allowedPIDs.contains(Int32(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1))
        }
        while verifier.status == .waiting {
            let beforeRead = ProcessInfo.processInfo.systemUptime
            guard beforeRead <= settleDeadline, safeNow(),
                  let sample = read(), sample.snapshot == current.snapshot else {
                let now = ProcessInfo.processInfo.systemUptime
                verifier.observe(now: now, safe: beforeRead > settleDeadline,
                                 matches: [], focusMatches: false)
                log("Drag restoration settle stopped status=\(verifier.status.rawValue) " +
                    "reason=\(beforeRead > settleDeadline ? "deadline" : "inputOrStageReadChanged") uptime=\(now)")
                break
            }
            let identities = plan.originalWindows.values.allSatisfy { target in
                let windows = sample.windows.filter { $0.id == target.id }
                return windows.count == 1 && windows[0].pid == target.pid
            }
            let destination = sample.windows.first { $0.id == plan.destination.id && $0.pid == plan.destination.pid }
            let destinationSafe = sample.windows.filter { $0.id == plan.destination.id }.count == 1 &&
                (destination.map {
                    WindowFrame($0.frame).approximatelyMatches(plan.destination.frame)
                } ?? false)
            let matches = Set(plan.group.filter { id in
                guard axVerified.contains(id), let target = plan.originalWindows[id],
                      let window = sample.windows.first(where: { $0.id == id && $0.pid == target.pid })
                else { return false }
                return WindowFrame(window.frame).approximatelyMatches(target.frame)
            })
            let focused = focusAttempted ? focusedWindow(appElement) : nil
            let focusMatches = focused.map {
                CFEqual($0, context.destinationElement) &&
                    stageWindow(for: $0, pid: pid_t(plan.destination.pid), among: sample.windows)?.id == plan.destination.id
            } ?? false
            let safe = identities && destinationSafe &&
                preservedGeometryMatches(preserving, reading: sample) && safeNow()
            let foregroundMatches = NSWorkspace.shared.frontmostApplication?.processIdentifier == plan.destination.pid
            let now = ProcessInfo.processInfo.systemUptime
            verifier.observe(now: now, safe: safe, matches: matches,
                             focusMatches: focusMatches && foregroundMatches)
            log("Drag restoration settle sample=\(verifier.samples) uptime=\(now) " +
                "safe=\(safe) matches=\(matches.sorted()) focusMatches=\(focusMatches && foregroundMatches) " +
                "verifiedWindows=\(verifier.verifiedWindows.sorted()) focusVerified=\(verifier.focusVerified) " +
                "status=\(verifier.status.rawValue) \(sample.diagnostics)")
            if verifier.status == .waiting {
                Thread.sleep(forTimeInterval: min(0.10, max(0, settleDeadline - ProcessInfo.processInfo.systemUptime)))
            }
        }
        restored = verifier.verifiedWindows
        for id in plan.group {
            windowDetails[id] = (windowDetails[id] ?? "") +
                " settledCG=\(restored.contains(id) ? "verified" : "unverified")"
        }
        return DragRestorationResult(restoredWindows: restored,
                                     failedWindows: plan.group.subtracting(restored),
                                     focusRestored: verifier.focusVerified,
                                     reason: focusReason + " settle=\(verifier.status.rawValue) samples=\(verifier.samples)",
                                     windowDetails: windowDetails)
    }

    // Reconcile the engine's final outcome read with the settled result.
    // This is read-only, including when it refuses a previously verified result.
    func finalRestorationStillMatches(_ context: DragRestorationContext,
                                      result: DragRestorationResult, reading: Reading,
                                      postedAt: TimeInterval, viaAX: Bool = false,
                                      preserving: DragRestorationContext? = nil,
                                      absoluteDeadline: TimeInterval = .infinity) -> Bool {
        let plan = context.plan
        let allowedPIDs = Set(plan.originalWindows.values.map(\.pid)).union([plan.destination.pid])
        func safe() -> Bool {
            ProcessInfo.processInfo.systemUptime <= absoluteDeadline &&
                stageManagerEnabled() && displayCount() == 1 &&
                spaces.current() == plan.space && restorationInputSafe(postedAt, viaAX: viaAX) &&
                allowedPIDs.contains(Int32(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? -1))
        }
        guard safe(), reading.snapshot.space == plan.space,
              reading.snapshot.visible == plan.expectedVisible else { return false }
        for target in Array(plan.originalWindows.values) + [plan.destination] {
            let windows = reading.windows.filter { $0.id == target.id }
            guard windows.count == 1, windows[0].pid == target.pid else { return false }
            if target.id == plan.destination.id || result.restoredWindows.contains(target.id) {
                guard WindowFrame(windows[0].frame).approximatelyMatches(target.frame) else { return false }
            }
        }
        if result.focusRestored {
            let app = AXUIElementCreateApplication(pid_t(plan.destination.pid))
            AXUIElementSetMessagingTimeout(app, 0.20)
            guard let focused = focusedWindow(app), CFEqual(focused, context.destinationElement),
                  stageWindow(for: focused, pid: pid_t(plan.destination.pid), among: reading.windows)?.id == plan.destination.id,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == plan.destination.pid
            else { return false }
        }
        guard preservedGeometryMatches(preserving, reading: reading) else { return false }
        if result.complete && !contextMatches(context, reading: reading, sourcesVisible: true) {
            return false
        }
        return safe()
    }

    private func inputIsIdle() -> Bool {
        let input: CGEventSourceStateID = .combinedSessionState
        let modifiers: CGEventFlags = [.maskShift, .maskControl, .maskAlternate, .maskCommand]
        let mouseButtons: [CGMouseButton] = [.left, .right, .center]
        return CGEventSource.flagsState(input).intersection(modifiers).isEmpty
            && mouseButtons.allSatisfy { !CGEventSource.buttonState(input, button: $0) }
            && CGEventSource.secondsSinceLastEventType(input, eventType: .mouseMoved) >= 0.6
            && CGEventSource.secondsSinceLastEventType(input, eventType: .keyDown) >= 0.6
            && CGEventSource.secondsSinceLastEventType(input, eventType: .keyUp) >= 0.6
            && CGEventSource.secondsSinceLastEventType(input, eventType: .flagsChanged) >= 0.6
            && CGEventSource.secondsSinceLastEventType(input, eventType: .scrollWheel) >= 0.6
            && CGEventSource.secondsSinceLastEventType(input, eventType: .leftMouseDown) >= 0.6
            && CGEventSource.secondsSinceLastEventType(input, eventType: .rightMouseDown) >= 0.6
            && CGEventSource.secondsSinceLastEventType(input, eventType: .otherMouseDown) >= 0.6
    }

    private func stripRevealPoint() -> CGPoint {
        let screen = CGDisplayBounds(CGMainDisplayID())
        // Native Stage Manager reveal gesture; avoid hot corners and the Dock.
        return CGPoint(x: screen.minX, y: screen.midY)
    }

    // Only move the pointer, never resize, move, minimize or raise a window.
    // A posted move is not evidence that WindowManager revealed the strip.
    func revealStrip(_ ids: Set<WindowID>, expected: Snapshot, foregroundPID: pid_t,
                     inputBoundary: TimeInterval? = nil) -> StripClickResult {
        guard CGPreflightPostEventAccess() else { return .permissionRequired }
        guard currentButton(ids, expected: expected, foregroundPID: foregroundPID) != nil else { return .stageChanged }
        guard inputIsIdle() else { return .inputBusy }
        guard spaces.current() == expected.space,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == foregroundPID else { return .stageChanged }
        guard let source = CGEventSource(stateID: .privateState),
              let move = CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                                 mouseCursorPosition: stripRevealPoint(), mouseButton: .left) else {
            return .eventUnavailable
        }
        move.flags = []
        guard canContinue(), inputIsIdle(),
              inputBoundary.map({ noInputSince($0) }) ?? true else { return .cancelled }
        move.post(tap: .cghidEventTap)
        return .posted
    }

    // The drag mode never posts a keyboard event or sets Shift. A fresh exact
    // thumbnail hit is required for both gestures; no coordinate-only fallback.
    func gesture(_ ids: Set<WindowID>, expected: Snapshot, foregroundPID: pid_t,
                 drag: Bool, afterReveal: Bool = false,
                 revealedAt: TimeInterval? = nil, inputBoundary: TimeInterval? = nil,
                 restorationContext: DragRestorationContext? = nil,
                 log: (String) -> Void) -> StripClickResult {
        let preparationStarted = inputBoundary ?? ProcessInfo.processInfo.systemUptime
        guard canContinue(), noInputSince(preparationStarted) else { return .cancelled }
        guard CGPreflightPostEventAccess() else { return .permissionRequired }
        guard let button = currentButton(ids, expected: expected, foregroundPID: foregroundPID),
              let root = root() else { return .stageChanged }
        guard let position = attribute(button.element, "AXPosition"), CFGetTypeID(position) == AXValueGetTypeID(),
              let size = attribute(button.element, "AXSize"), CFGetTypeID(size) == AXValueGetTypeID() else {
            return .thumbnailUnavailable
        }
        var origin = CGPoint.zero
        var extent = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &origin),
              AXValueGetValue(size as! AXValue, .cgSize, &extent),
              extent.width >= 12, extent.height >= 12 else { return .thumbnailUnavailable }
        let frame = CGRect(origin: origin, size: extent)
        let target = CGPoint(x: frame.midX, y: frame.midY)
        let screen = CGDisplayBounds(CGMainDisplayID())
        var hit: AXUIElement?
        guard screen.contains(frame),
              AXUIElementCopyElementAtPosition(root, Float(target.x), Float(target.y), &hit) == .success,
              let hit, CFEqual(hit, button.element) else { return .thumbnailUnavailable }

        guard inputIsIdle() else { return .inputBusy }
        if afterReveal {
            // Do not act if the pointer left the edge or keyboard/button/scroll
            // input occurred during the reveal wait, even if it is idle again.
            let edge = stripRevealPoint()
            guard let revealedAt, let location = CGEvent(source: nil)?.location,
                  abs(location.x - edge.x) <= 2, abs(location.y - edge.y) <= 2 else { return .inputBusy }
            let elapsed = ProcessInfo.processInfo.systemUptime - revealedAt
            let input: CGEventSourceStateID = .combinedSessionState
            let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .scrollWheel,
                                        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                        .otherMouseDown, .otherMouseUp]
            guard types.allSatisfy({
                CGEventSource.secondsSinceLastEventType(input, eventType: $0) >= elapsed
            }) else { return .inputBusy }
        }
        guard spaces.current() == expected.space,
              NSWorkspace.shared.frontmostApplication?.processIdentifier == foregroundPID else { return .stageChanged }
        if drag {
            // The app-specific hit test can see an AX element that is covered.
            // For a drag, also require the actual system-wide hit to be that
            // exact button. Never begin a drag on an application window.
            var globalHit: AXUIElement?
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, 0.20)
            guard AXUIElementCopyElementAtPosition(system, Float(target.x), Float(target.y), &globalHit) == .success,
                  let globalHit, CFEqual(globalHit, button.element) else { return .thumbnailUnavailable }
            let destination = CGPoint(x: screen.midX, y: screen.midY)
            guard destination.x - target.x >= 80,
                  let fresh = read(), fresh.snapshot == expected,
                  let context = restorationContext,
                  context.plan.group == ids, context.plan.destination.pid == foregroundPID,
                  contextMatches(context, reading: fresh, sourcesVisible: false),
                  fresh.windows.contains(where: { $0.frame.contains(destination) }),
                  spaces.current() == expected.space,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == foregroundPID,
                  inputIsIdle() else { return .stageChanged }
            // Install the passive probe before the final hit and idle checks.
            // It is optional for ordinary drag behavior, but a failed probe
            // must never be interpreted as evidence that events were lost.
            let probe = DragMouseProbe(ownPID: ownPID)
            let probeStatus = DispatchQueue.main.sync { probe.start() }
            lastDragProbeClean = false
            lastDragInputBoundary = nil
            var dragSubmitted = false
            defer {
                if probeStatus == "active" {
                    // Brief bounded drain after mouse-up, never while held.
                    if dragSubmitted { Thread.sleep(forTimeInterval: 0.25) }
                    // Include teardown/logging/return time in the event-age
                    // check; do not leave an unobserved gap before postedAt.
                    lastDragInputBoundary = ProcessInfo.processInfo.systemUptime
                    let summary = DispatchQueue.main.sync { probe.stop() }
                    lastDragProbeClean = dragSubmitted && probe.veto.isClean && summary.enabledAtStop &&
                        summary.taggedCount > 0 &&
                        summary.untaggedCount == 0 && summary.disabledCount == 0 && summary.overflow == 0
                    log("Drag receipt group=\(ids.sorted()) status=active submitted=\(dragSubmitted) " +
                        "restorationObserverClean=\(lastDragProbeClean) " + summary.diagnostics)
                } else {
                    lastDragProbeClean = false
                    log("Drag receipt group=\(ids.sorted()) status=\(probeStatus) submitted=\(dragSubmitted) restorationObserverClean=false")
                }
            }
            // Repeat both hit tests immediately before generating events.
            var finalHit: AXUIElement?
            var finalGlobalHit: AXUIElement?
            guard AXUIElementCopyElementAtPosition(root, Float(target.x), Float(target.y), &finalHit) == .success,
                  let finalHit, CFEqual(finalHit, button.element),
                  AXUIElementCopyElementAtPosition(system, Float(target.x), Float(target.y), &finalGlobalHit) == .success,
                  let finalGlobalHit, CFEqual(finalGlobalHit, button.element),
                  ids == self.ids(button.element), inputIsIdle(),
                  spaces.current() == expected.space,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == foregroundPID else { return .stageChanged }
            if afterReveal {
                // Repeat the pointer check after the additional AX round trips.
                let edge = stripRevealPoint()
                guard let location = CGEvent(source: nil)?.location,
                      abs(location.x - edge.x) <= 2, abs(location.y - edge.y) <= 2 else { return .inputBusy }
            }
            guard probeStatus == "active", probe.veto.isClean, canContinue(),
                  noInputSince(preparationStarted) else { return .cancelled }
            let result = dragThumbnail(ids, from: target, to: destination,
                                       receiptTag: probe.tag, veto: probe.veto,
                                       inputBoundary: preparationStarted, log: log)
            dragSubmitted = result == .posted
            return result
        }
        // Keep the synthetic Shift flag in its own event source rather than the hardware state table.
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: target, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: target, mouseButton: .left),
              let release = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_Shift), keyDown: false) else {
            return .eventUnavailable
        }
        down.flags = .maskShift
        up.flags = .maskShift
        down.setIntegerValueField(.mouseEventClickState, value: 1)
        up.setIntegerValueField(.mouseEventClickState, value: 1)
        // WindowServer can retain the mouse events' Shift flag after mouse-up.
        release.type = .flagsChanged
        release.flags = []
        guard canContinue(), inputIsIdle(), noInputSince(preparationStarted) else { return .cancelled }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        release.post(tap: .cghidEventTap)
        return .posted
    }

    private func dragThumbnail(_ ids: Set<WindowID>, from start: CGPoint, to end: CGPoint,
                               receiptTag: Int64?, veto: InputActivityVeto,
                               inputBoundary: TimeInterval, log: (String) -> Void) -> StripClickResult {
        guard let source = CGEventSource(stateID: .privateState),
              let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown,
                                 mouseCursorPosition: start, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp,
                               mouseCursorPosition: end, mouseButton: .left) else { return .eventUnavailable }
        // Allocate the whole sequence before pressing the button. A short
        // uninterrupted gesture avoids leaving a synthetic button held while
        // waiting on AX or a later timer tick.
        var events: [CGEvent] = [down]
        for i in 1...12 {
            let f = CGFloat(i) / 12
            let point = CGPoint(x: start.x + (end.x - start.x) * f,
                                y: start.y + (end.y - start.y) * f)
            guard let event = CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged,
                                      mouseCursorPosition: point, mouseButton: .left) else { return .eventUnavailable }
            events.append(event)
        }
        events.append(up)
        guard inputIsIdle() else { return .inputBusy }
        for event in events {
            event.flags = []
            event.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        if let receiptTag {
            for event in events { event.setIntegerValueField(.eventSourceUserData, value: receiptTag) }
            guard events.allSatisfy({ $0.getIntegerValueField(.eventSourceUserData) == receiptTag }) else {
                log("Drag plan group=\(ids.sorted()) result=receiptTagMismatch")
                return .eventUnavailable
            }
        }
        guard let assignment = dragNumbers.assign(to: events,
            read: { $0.getIntegerValueField(.mouseEventNumber) },
            write: { $0.setIntegerValueField(.mouseEventNumber, value: $1) }) else {
            return .eventUnavailable
        }
        let plan = "Drag plan group=\(ids.sorted()) source=(\(start.x),\(start.y)) " +
            "destination=(\(end.x),\(end.y)) eventTap=cgSession eventSource=privateState " +
            "eventTypes=\(events.map { $0.type.rawValue }) originalEventNumbers=\(assignment.originalNumbers) " +
            "assignedEventNumber=\(assignment.number) readBackEventNumbers=\(assignment.readBackNumbers) " +
            "clickStates=\(events.map { $0.getIntegerValueField(.mouseEventClickState) }) " +
            "flags=\(events.map { $0.flags.rawValue }) prePostTimestampsNs=\(events.map { $0.timestamp }) " +
            "receiptTag=\(receiptTag.map { String($0) } ?? "none") plannedDurationMs=144"
        guard assignment.isConsistent else {
            log(plan + " result=eventNumberMismatch")
            return .eventUnavailable
        }
        // Avoid diagnostic I/O between the final idle check and mouse-down.
        guard inputIsIdle() else {
            log(plan + " result=inputBusy")
            return .inputBusy
        }
        // Experiment B: use the session posting location for the complete
        // drag. Keep the source, geometry, event numbers, timestamps and
        // intended spacing unchanged to isolate the posting location.
        var trace = DragSubmissionTrace()
        let now = { ProcessInfo.processInfo.systemUptime }
        let timestamp: (CGEvent) -> UInt64 = { $0.timestamp }
        let post: (CGEvent) -> Void = { $0.post(tap: .cgSessionEventTap) }
        guard canContinue(), veto.isClean, inputIsIdle(), noInputSince(inputBoundary) else { return .cancelled }
        let startedAt = now()
        var lastPoint = start
        var submittedTypes: [UInt32] = [down.type.rawValue]
        var interrupted = false
        trace.submit(down, now: now, timestamp: timestamp, post: post)
        // Always submit mouse-up before writing diagnostics. Submission does
        // not establish delivery or native Stage Manager grouping.
        defer {
            // Cleanup bypasses cancellation, but never jump to an unvisited drop point.
            if interrupted { up.location = lastPoint }
            trace.submit(up, now: now, timestamp: timestamp, post: post)
            submittedTypes.append(up.type.rawValue)
            let durationMs = (now() - startedAt) * 1000
            log(plan + " result=\(interrupted ? "cancelledAfterDown" : "submitted") durationMs=\(durationMs) mouseUpSubmitted=true " +
                "submittedEventCount=\(trace.samples.count) submittedEventTypes=\(submittedTypes) " +
                "submittedMouseUpCount=1 submitTimestampsNs=\(trace.samples.map { $0.beforeTimestamp }) " +
                "localAfterPostTimestampsNs=\(trace.samples.map { $0.afterTimestamp }) " +
                "postCallDurationsMs=\(trace.callDurationsMs) interPostGapsMs=\(trace.interCallGapsMs)")
        }
        for event in events.dropFirst().dropLast() {
            Thread.sleep(forTimeInterval: 0.012)
            guard canContinue(), veto.isClean else {
                interrupted = true
                return .cancelled
            }
            trace.submit(event, now: now, timestamp: timestamp, post: post)
            lastPoint = event.location
            submittedTypes.append(event.type.rawValue)
        }
        if !canContinue() || !veto.isClean {
            interrupted = true
            return .cancelled
        }
        return .posted
    }
}
