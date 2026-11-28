import AppKit
import ApplicationServices
import Carbon.HIToolbox
import CoreGraphics
import Darwin

struct StageButton {
    let ids: Set<WindowID>
    let element: AXUIElement
}

struct StageWindow {
    let id: WindowID
    let pid: pid_t
    let frame: CGRect
}

struct Reading {
    let snapshot: Snapshot
    let buttons: [StageButton]
    // CoreGraphics returns on-screen windows in front-to-back order. This is
    // metadata, not proof that a window has any unoccluded pixels.
    let windows: [StageWindow]
    let foregroundPID: pid_t?

    var diagnostics: String {
        let ordered = windows.map { w in
            "\(w.id):pid=\(w.pid):bounds=\(w.frame.origin.x),\(w.frame.origin.y),\(w.frame.width),\(w.frame.height)"
        }
        return "foregroundPID=\(foregroundPID.map { String($0) } ?? "unknown") frontToBack=\(ordered)"
    }
}

enum StripClickResult: String {
    case posted, stageChanged, inputBusy, thumbnailUnavailable, eventUnavailable, permissionRequired
}

// Read-only private API. We never change a Space, window level, or system setting.
final class SpaceReader {
    typealias Connection = @convention(c) () -> Int32
    typealias ActiveSpace = @convention(c) (Int32) -> UInt64
    private let handle: UnsafeMutableRawPointer?
    private let connection: Connection?
    private let active: ActiveSpace?

    init() {
        let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL)
        handle = h
        if let h = h, let c = dlsym(h, "SLSMainConnectionID") ?? dlsym(h, "CGSMainConnectionID"),
           let a = dlsym(h, "SLSGetActiveSpace") {
            connection = unsafeBitCast(c, to: Connection.self)
            active = unsafeBitCast(a, to: ActiveSpace.self)
        } else { connection = nil; active = nil }
    }
    deinit { if let h = handle { dlclose(h) } }
    func current() -> UInt64? {
        guard let c = connection, let a = active else { return nil }
        let id = a(c()); return id == 0 ? nil : id
    }
}

// All tap lifecycle operations and callbacks execute on the main run loop;
// the engine queue only passes the immutable tag and receives a final summary.
private final class DragMouseProbe {
    let tag = Int64.random(in: 1...Int64.max)
    private var trace: DragReceiptTrace
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    init(ownPID: pid_t) {
        trace = DragReceiptTrace(tag: tag, ownPID: Int64(ownPID))
    }

    func start() -> String {
        guard CGPreflightListenEventAccess() else { return "listenPermissionRequired" }
        let types: [CGEventType] = [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << $1.rawValue) }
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
            trace.noteDisabled()
            return
        }
        guard type == .leftMouseDown || type == .leftMouseDragged || type == .leftMouseUp else { return }
        let observedTag = event.getIntegerValueField(.eventSourceUserData)
        let sourcePID = event.getIntegerValueField(.eventSourceUnixProcessID)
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
    }

    func stop() -> String {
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
        return "observer=annotatedSession listenOnly=true enabledAtStop=\(enabledAtStop) " + trace.diagnostics
    }
}

final class MacStage {
    private let spaces = SpaceReader()
    private var cachedPID: pid_t?
    private var cachedRoot: AXUIElement?
    private let ownPID = ProcessInfo.processInfo.processIdentifier
    // Accessed only by the engine's serial queue.
    private var dragNumbers = DragEventNumberAllocator()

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

    private func ids(_ e: AXUIElement) -> Set<WindowID>? {
        guard let numbers = attribute(e, "AXWindowsIDs") as? [NSNumber] else { return nil }
        let ids = Set(numbers.map(\.uint32Value).filter { $0 != 0 })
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
                guard let windowIDs = ids(element) else { return nil }
                buttons.append(StageButton(ids: windowIDs, element: element))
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

    func add(_ ids: Set<WindowID>, expected: Snapshot) -> AXError? {
        guard let match = currentButton(ids, expected: expected) else { return nil }
        return AXUIElementPerformAction(match.element, "AXAddToStage" as CFString)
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
    func revealStrip(_ ids: Set<WindowID>, expected: Snapshot, foregroundPID: pid_t) -> StripClickResult {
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
        move.post(tap: .cghidEventTap)
        return .posted
    }

    // The drag mode never posts a keyboard event or sets Shift. A fresh exact
    // thumbnail hit is required for both gestures; no coordinate-only fallback.
    func gesture(_ ids: Set<WindowID>, expected: Snapshot, foregroundPID: pid_t,
                 drag: Bool, afterReveal: Bool = false,
                 revealedAt: TimeInterval? = nil, log: (String) -> Void) -> StripClickResult {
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
                  fresh.windows.contains(where: { $0.frame.contains(destination) }),
                  spaces.current() == expected.space,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == foregroundPID,
                  inputIsIdle() else { return .stageChanged }
            // Install the passive probe before the final hit and idle checks.
            // It is optional for ordinary drag behavior, but a failed probe
            // must never be interpreted as evidence that events were lost.
            let probe = DragMouseProbe(ownPID: ownPID)
            let probeStatus = DispatchQueue.main.sync { probe.start() }
            var dragSubmitted = false
            defer {
                if probeStatus == "active" {
                    // Brief bounded drain after mouse-up, never while held.
                    if dragSubmitted { Thread.sleep(forTimeInterval: 0.25) }
                    let summary = DispatchQueue.main.sync { probe.stop() }
                    log("Drag receipt group=\(ids.sorted()) status=active submitted=\(dragSubmitted) " + summary)
                } else {
                    log("Drag receipt group=\(ids.sorted()) status=\(probeStatus) submitted=\(dragSubmitted)")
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
            let result = dragThumbnail(ids, from: target, to: destination,
                                       receiptTag: probeStatus == "active" ? probe.tag : nil, log: log)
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
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        release.post(tap: .cghidEventTap)
        return .posted
    }

    private func dragThumbnail(_ ids: Set<WindowID>, from start: CGPoint, to end: CGPoint,
                               receiptTag: Int64?, log: (String) -> Void) -> StripClickResult {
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
        let startedAt = now()
        trace.submit(down, now: now, timestamp: timestamp, post: post)
        // Always submit mouse-up before writing diagnostics. Submission does
        // not establish delivery or native Stage Manager grouping.
        defer {
            trace.submit(up, now: now, timestamp: timestamp, post: post)
            let durationMs = (now() - startedAt) * 1000
            log(plan + " result=submitted durationMs=\(durationMs) mouseUpSubmitted=true " +
                "submitTimestampsNs=\(trace.samples.map { $0.beforeTimestamp }) " +
                "localAfterPostTimestampsNs=\(trace.samples.map { $0.afterTimestamp }) " +
                "postCallDurationsMs=\(trace.callDurationsMs) interPostGapsMs=\(trace.interCallGapsMs)")
        }
        for event in events.dropFirst().dropLast() {
            Thread.sleep(forTimeInterval: 0.012)
            trace.submit(event, now: now, timestamp: timestamp, post: post)
        }
        return .posted
    }
}
