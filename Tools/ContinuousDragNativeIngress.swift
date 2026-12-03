import Foundation
import CoreGraphics
import CoreFoundation

// Experimental native bridge; not linked into StageGuard.
// Caller creates a single listen-only port/source, attaches to the declared main run-loop mode
// or common-mode set, and takes a registration snapshot before creation. Caller owns cleanup
// until init succeeds; after success this object owns retirement.
// CG registration rows cannot independently bind a registration ID to a port.
// Caller must establish that association by serialized creation, and keep
// this instance alive until retirement. No queue, event posting or authorization.
final class ContinuousDragNativeIngress {
    typealias P = ContinuousDragObservationPolicy
    typealias I = ContinuousDragIngress
    typealias R = ContinuousDragRegistration

    struct Retirement {
        let portInvalidated: Bool
        let sourceRemoved: Bool
        let registrationAbsent: Bool
    }

    private let port: CFMachPort
    private let source: CFRunLoopSource
    private let loop: CFRunLoop
    private let attachmentMode: CFRunLoopMode
    private let requiredModes: [CFRunLoopMode]
    private let id: UInt32
    private let owner: Int32
    private let lifetime: UUID
    private var ordinal: UInt64 = 1
    private var ingress: I
    private(set) var retirement: Retirement?
    var failure: P.Failure? { ingress.policy.failure }
    var phase: P.Phase { ingress.policy.phase }
    var evidenceComplete: Bool { ingress.evidenceComplete }
    var cleanupConfirmed: Bool { ingress.policy.cleanupConfirmed }

    init?(port: CFMachPort, source: CFRunLoopSource, before: [R.Row]?,
          generation: UInt64, tag: Int64, deadline: TimeInterval, drainDuration: TimeInterval,
          attachmentMode: CFRunLoopMode = .defaultMode, requiredModes: [CFRunLoopMode] = [.defaultMode]) {
        precondition(Thread.isMainThread)
        let loop = CFRunLoopGetMain()!
        let owner = ProcessInfo.processInfo.processIdentifier
        guard !requiredModes.isEmpty, !requiredModes.contains(.commonModes),
              requiredModes.contains(.defaultMode),
              (attachmentMode == .commonModes || requiredModes.allSatisfy({ $0 == attachmentMode })),
              CFMachPortIsValid(port), CGEvent.tapIsEnabled(tap: port),
              CFRunLoopContainsSource(loop, source, attachmentMode),
              requiredModes.allSatisfy({ CFRunLoopContainsSource(loop, source, $0) }),
              let rows = R.snapshot(),
              case .identity(let id) = R.identify(before: before, after: rows, owner: owner),
              let row = rows.first(where: { $0.id == id }) else { return nil }
        let lifetime = UUID()
        let start = ProcessInfo.processInfo.systemUptime
        let sample = I.Sample(lifetime: lifetime,
            observation: P.Observation(id: UInt64(id), generation: generation,
                                       effectiveMask: row.mask, enabled: row.enabled),
            portValid: true, sourceAttached: true)
        self.port = port
        self.source = source
        self.loop = loop
        self.attachmentMode = attachmentMode
        self.requiredModes = requiredModes
        self.id = id
        self.owner = owner
        self.lifetime = lifetime
        ingress = I(sample: sample, tag: tag, pid: Int64(owner), start: start,
                    deadline: deadline, drainDuration: drainDuration)
    }

    // A missing or ambiguous registration is an unusable sample, not a
    // fabricated enabled row. Re-evaluate every ingress; no continuity claim
    // for time between samples or callbacks never delivered to the caller.
    private func sample(generation: UInt64) -> I.Sample {
        let valid = CFMachPortIsValid(port)
        let attached = CFRunLoopContainsSource(loop, source, attachmentMode) &&
            requiredModes.allSatisfy { CFRunLoopContainsSource(loop, source, $0) }
        let rows = R.snapshot()
        let verified = R.verify(rows: rows, id: id, owner: owner) == .identity(id)
        let row = verified ? rows?.first(where: { $0.id == id }) : nil
        return I.Sample(lifetime: lifetime,
            observation: P.Observation(id: UInt64(id), generation: generation,
                                       effectiveMask: row?.mask ?? 0,
                                       enabled: valid && CGEvent.tapIsEnabled(tap: port) && (row?.enabled ?? false)),
            portValid: valid && verified, sourceAttached: attached)
    }

    private func nextOrdinal() -> UInt64 {
        let n = ordinal
        if ordinal < UInt64.max { ordinal += 1 }
        return n
    }

    // Synchronous main-loop dispatch only. Assign ordinal before sampling.
    private func submit(_ event: P.Event, generation: UInt64) {
        precondition(Thread.isMainThread)
        guard retirement == nil else { return }
        let n = nextOrdinal()
        let current = sample(generation: generation)
        ingress.ingest(event, ordinal: n, sample: current, at: ProcessInfo.processInfo.systemUptime)
    }

    // Only explicit native callback entry can deliver receipt events.
    // Invalid control injection rejects the evidence rather than accepting it.
    func control(_ event: P.Event, generation: UInt64) {
        switch event {
        case .receipt, .cleanup:
            submit(.gap, generation: generation)
        default:
            submit(event, generation: generation)
        }
    }

    // Native callback classification, factored for unposted in-memory fixtures.
    // Never retain an event, keycode, coordinates, or payload.
    static func classify(_ type: CGEventType, event: CGEvent) -> P.Event {
        let kind: P.Mouse
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput: return .disabled
        case .leftMouseDown: kind = .down
        case .leftMouseDragged: kind = .drag
        case .leftMouseUp: kind = .up
        default: return .unmatchedInput
        }
        return .receipt(kind,
            tag: event.getIntegerValueField(.eventSourceUserData),
            pid: event.getIntegerValueField(.eventSourceUnixProcessID))
    }

    func callback(_ type: CGEventType, event: CGEvent, generation: UInt64) {
        precondition(Thread.isMainThread)
        submit(Self.classify(type, event: event), generation: generation)
    }

    // Explicit teardown only, not inferred from the registration list.
    // Never rearm or retry a retired port. A failed proof stays rejected.
    @discardableResult
    func retire(generation: UInt64) -> Retirement {
        precondition(Thread.isMainThread)
        if let retirement { return retirement }
        let n = nextOrdinal()
        let before = sample(generation: generation)
        CGEvent.tapEnable(tap: port, enable: false)
        CFRunLoopRemoveSource(loop, source, attachmentMode)
        CFMachPortInvalidate(port)
        let invalidated = !CFMachPortIsValid(port)
        let removed = !CFRunLoopContainsSource(loop, source, attachmentMode) &&
            requiredModes.allSatisfy { !CFRunLoopContainsSource(loop, source, $0) }
        var absent = false
        let end = ProcessInfo.processInfo.systemUptime + 0.5
        repeat {
            absent = R.retirementObserved(rows: R.snapshot(), id: id,
                                         portInvalidated: invalidated, sourceRemoved: removed)
            if absent { break }
            Thread.sleep(forTimeInterval: 0.05)
        } while ProcessInfo.processInfo.systemUptime < end
        let result = Retirement(portInvalidated: invalidated, sourceRemoved: removed,
                                registrationAbsent: absent)
        ingress.retire(ordinal: n, before: before, at: ProcessInfo.processInfo.systemUptime,
                       portInvalidated: invalidated, sourceRemoved: removed, registrationAbsent: absent)
        retirement = result
        return result
    }
}
