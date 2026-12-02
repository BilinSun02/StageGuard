import Foundation

// Isolated evidence model. No event taps, native writes or recovery authorization.
// Adapter obligations (not implemented): serialize every event, report any observation
// gap, validate effective registration, and attest actual retirement. Samples alone
// cannot prove continuity between checkpoints. All times are monotonic uptime.
struct ContinuousDragObservationPolicy {
    enum Phase: Equatable { case pending, submitting, draining, verifying, restoring, closing, terminal }
    enum Failure: Equatable {
        case configuration, clock, deadline, observerChanged, generationChanged, maskIncomplete
        case disabled, gap, input, cancelled, overflow, receipt, order, drain, verification, cleanup
    }
    enum Mouse: Equatable { case down, drag, up }
    struct Observation: Equatable {
        let id: UInt64
        let generation: UInt64
        let effectiveMask: UInt64
        let enabled: Bool
    }
    enum Event {
        case checkpoint, beginSubmission, post(Mouse), receipt(Mouse, tag: Int64, pid: Int64)
        case finishSubmission, closeDrain, membershipVerified(Bool), restorationVerified(Bool)
        case gap, disabled, unmatchedInput, overflow, cancel, cleanup(retired: Bool)
    }
    // CGEventType raw values: left/right/other buttons and drags, mouse moved,
    // tablet pointer/proximity, key down/up/flags, scroll. Registration must include all.
    static let requiredMask: UInt64 = [1, 2, 3, 4, 5, 6, 7, 10, 11, 12, 22, 23, 24, 25, 26, 27]
        .reduce(0) { $0 | (UInt64(1) << $1) }
    static let sequence: [Mouse] = [.down] + Array(repeating: .drag, count: 12) + [.up]
    private let initial: Observation
    private let tag: Int64
    private let pid: Int64
    private let deadline: TimeInterval
    private let drainDuration: TimeInterval
    private var lastTime: TimeInterval
    private var drainUntil: TimeInterval?
    private(set) var phase: Phase = .pending
    private(set) var failure: Failure?
    private(set) var posted = 0
    private(set) var received = 0
    private(set) var cleanupConfirmed = false
    private var restored = false
    var evidenceComplete: Bool { phase == .terminal && cleanupConfirmed && restored && failure == nil }

    init(observation: Observation, tag: Int64, pid: Int64, start: TimeInterval,
         deadline: TimeInterval, drainDuration: TimeInterval) {
        initial = observation; self.tag = tag; self.pid = pid
        lastTime = start; self.deadline = deadline; self.drainDuration = drainDuration
        if observation.id == 0 || tag <= 0 || pid <= 0 || !start.isFinite || start < 0 ||
            !deadline.isFinite || deadline <= start || !drainDuration.isFinite || drainDuration <= 0 {
            reject(.configuration)
        } else if !observation.enabled { reject(.disabled) }
        else if observation.effectiveMask & Self.requiredMask != Self.requiredMask { reject(.maskIncomplete) }
    }

    private mutating func reject(_ reason: Failure) {
        if failure == nil { failure = reason }
        phase = .closing
    }

    private mutating func validate(_ observation: Observation, at now: TimeInterval) -> Bool {
        guard now.isFinite, now >= lastTime else { reject(.clock); return false }
        lastTime = now
        guard now < deadline else { reject(.deadline); return false }
        guard observation.id == initial.id else { reject(.observerChanged); return false }
        guard observation.generation == initial.generation else { reject(.generationChanged); return false }
        guard observation.enabled else { reject(.disabled); return false }
        guard observation.effectiveMask & Self.requiredMask == Self.requiredMask else { reject(.maskIncomplete); return false }
        return true
    }

    // Cleanup never depends on successful evidence or an unexpired deadline.
    // For a successful close, the sample must describe the live observer just
    // before retirement; retired must describe the actual cleanup result.
    mutating func step(_ event: Event, at now: TimeInterval, observation: Observation) {
        guard phase != .terminal else { return }
        if case .cleanup(let retired) = event {
            if failure == nil {
                if phase != .closing || !restored { reject(.order) }
                else { _ = validate(observation, at: now) }
            }
            guard retired else { reject(.cleanup); return }
            cleanupConfirmed = true; phase = .terminal
            return
        }
        guard failure == nil, validate(observation, at: now) else { return }
        switch event {
        case .gap: reject(.gap)
        case .disabled: reject(.disabled)
        case .unmatchedInput: reject(.input)
        case .overflow: reject(.overflow)
        case .cancel: reject(.cancelled)
        case .checkpoint: break
        case .beginSubmission:
            guard phase == .pending else { reject(.order); return }
            phase = .submitting
        case .post(let kind):
            guard phase == .submitting, posted < Self.sequence.count,
                  kind == Self.sequence[posted] else { reject(.order); return }
            posted += 1
        case .receipt(let kind, let observedTag, let observedPID):
            guard observedTag == tag, observedPID == pid else { reject(.input); return }
            guard phase == .submitting || phase == .draining else { reject(.receipt); return }
            if phase == .draining, let until = drainUntil, now >= until { reject(.drain); return }
            guard received < posted, received < Self.sequence.count,
                  kind == Self.sequence[received] else { reject(.receipt); return }
            received += 1
        case .finishSubmission:
            guard phase == .submitting, posted == Self.sequence.count else { reject(.order); return }
            let until = now + drainDuration
            guard until.isFinite, until > now, until < deadline else { reject(.deadline); return }
            drainUntil = until; phase = .draining
        case .closeDrain:
            guard phase == .draining, let until = drainUntil, now >= until,
                  received == Self.sequence.count else { reject(.drain); return }
            phase = .verifying
        case .membershipVerified(let exact):
            guard phase == .verifying else { reject(.order); return }
            guard exact else { reject(.verification); return }
            phase = .restoring
        case .restorationVerified(let exact):
            guard phase == .restoring else { reject(.order); return }
            guard exact else { reject(.verification); return }
            restored = true; phase = .closing
        case .cleanup: break // handled above
        }
    }
}
