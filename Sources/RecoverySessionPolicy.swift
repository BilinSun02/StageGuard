import Foundation

// Shared cancellation and recovery-session policy. Production provider uses challenges.
// The isolated test approval entry point is not an IPC operation. This type does
// not authenticate humans, perform native operations, or persist credentials.
final class RecoverySessionPolicy {
    struct Request: Equatable {
        let instance: UUID
        let pid: Int32
        let revision: String
        let generation: UInt64
        let mode: String
        let id: UUID
    }
    enum Result: Equatable {
        case committed(UInt64), historical(UInt64), refused
    }
    private let lock = NSLock()
    private let instance: UUID
    private let pid: Int32
    private let revision: String
    private let modes: Set<String>
    private let clock: () -> TimeInterval
    private var generation: UInt64
    private let expiryQueue = DispatchQueue(label: "local.stageguard.policy.expiry")
    private var expiryTimer: DispatchSourceTimer?
    struct Expiry: Equatable {
        let request: Request
        let expiredGeneration: UInt64
        let cancelledGeneration: UInt64
    }
    private var onExpiry: (Expiry) -> Void
    private var challenge: (Request, TimeInterval)?
    private var approval: (Request, TimeInterval)?
    private var session: (Request, TimeInterval)?
    private var results: [UUID: (Request, UInt64)] = [:]
    private var accountingFault = false
    private var inFlight: UUID?
    private enum OperationPhase { case ordinary, pressAdmitted, releaseRequired }
    private var phase: OperationPhase = .ordinary

    init(instance: UUID = UUID(), pid: Int32, revision: String,
         generation: UInt64, modes: Set<String>,
         clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         onExpiry: @escaping (Expiry) -> Void = { _ in }) {
        self.instance = instance
        self.pid = pid
        self.revision = revision
        self.generation = generation
        self.modes = modes
        self.clock = clock
        self.onExpiry = onExpiry
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock(); defer { lock.unlock() }
        return body()
    }

    func setExpiryHandler(_ handler: @escaping (Expiry) -> Void) {
        locked { onExpiry = handler }
    }

    #if RECOVERY_POLICY_TESTS
    // Legacy mode admission exists only in the standalone regression binary.
    // This is cancellation admission, not human authorization.
    func admitLegacy(generation expected: UInt64, requiresCleanup: Bool = false) -> UUID? {
        locked {
            expire(clock())
            guard !accountingFault, generation == expected, session == nil, inFlight == nil else { return nil }
            let token = UUID()
            inFlight = token
            phase = requiresCleanup ? .pressAdmitted : .ordinary
            return token
        }
    }

    #endif

    private func matches(_ r: Request) -> Bool {
        r.instance == instance && r.pid == pid && r.revision == revision &&
        r.generation == generation && modes.contains(r.mode)
    }

    private func expire(_ now: TimeInterval) {
        if let c = challenge, now >= c.1 { challenge = nil }
        if let a = approval, now >= a.1 { approval = nil }
        if let s = session, now >= s.1 {
            session = nil
            approval = nil
            let expired = generation
            generation += 1
            let notice = Expiry(request: s.0, expiredGeneration: expired, cancelledGeneration: generation)
            let callback = onExpiry
            expiryQueue.async { callback(notice) }
        }
    }

    private func scheduleExpiry(_ deadline: TimeInterval) {
        expiryTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: expiryQueue)
        timer.schedule(deadline: .now() + max(0, deadline - clock()))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.locked {
                self.expire(self.clock())
                if let next = self.session?.1 ?? self.approval?.1 {
                    self.scheduleExpiry(next)
                } else {
                    self.expiryTimer?.cancel()
                    self.expiryTimer = nil
                }
            }
        }
        expiryTimer = timer
        timer.resume()
    }

    deinit { expiryTimer?.cancel() }

    // Mint a single, mode-bound challenge before invoking the trusted OS provider.
    // The challenge lifetime starts before authentication, not at its callback.
    func beginApprovalChallenge(mode: String, generation expected: UInt64) -> Request? {
        locked {
            let now = clock(); expire(now)
            guard !accountingFault, generation == expected, modes.contains(mode), challenge == nil,
                  approval == nil, session == nil, inFlight == nil, results.count < 1024 else { return nil }
            let request = Request(instance: instance, pid: pid, revision: revision,
                                  generation: generation, mode: mode, id: UUID())
            challenge = (request, now + 30)
            return request
        }
    }

    // Only a trusted in-process authentication callback may invoke this method.
    // Never expose the authenticated boolean on IPC or derive it from a GUI click.
    func completeApprovalChallenge(_ request: Request, authenticated: Bool) -> Bool {
        locked {
            let now = clock(); expire(now)
            guard let pending = challenge, pending.0 == request else { return false }
            challenge = nil
            guard authenticated, !accountingFault, matches(request), approval == nil,
                  session == nil, inFlight == nil, results[request.id] == nil else { return false }
            let deadline = min(pending.1, now + 5)
            approval = (request, deadline)
            scheduleExpiry(deadline)
            return true
        }
    }

    #if RECOVERY_POLICY_TESTS
    // Isolated policy test boundary; production authentication uses the challenge path.
    func approve(_ r: Request, lifetime: TimeInterval) -> Bool {
        locked {
            let now = clock(); expire(now)
            guard !accountingFault, matches(r), session == nil, inFlight == nil, approval == nil,
                  challenge == nil, results[r.id] == nil, results.count < 1024,
                  lifetime.isFinite, lifetime > 0, lifetime <= 30 else { return false }
            approval = (r, now + lifetime)
            scheduleExpiry(now + lifetime)
            return true
        }
    }

    #endif

    func activate(_ r: Request, lifetime: TimeInterval) -> Result {
        locked {
            let now = clock(); expire(now)
            if let old = results[r.id] {
                return old.0 == r ? .historical(old.1) : .refused
            }
            guard let a = approval else { return .refused }
            approval = nil
            guard !accountingFault, a.0 == r, matches(r), session == nil, inFlight == nil,
                  lifetime.isFinite, lifetime > 0, lifetime <= 300 else { return .refused }
            generation += 1
            session = (r, now + lifetime)
            scheduleExpiry(now + lifetime)
            results[r.id] = (r, generation)
            acknowledgments[r.id] = Acknowledgment(request: r, committedGeneration: generation, sessionDeadline: now + lifetime)
            return .committed(generation)
        }
    }

    // Status observation must not depend on permission to mutate.
    struct ControlState: Equatable {
        let generation: UInt64
        let accountingFault: Bool
        let operationInFlight: Bool
        let activeSession: Acknowledgment?
        let approvalPending: Bool
    }

    func controlState() -> ControlState {
        locked {
            expire(clock())
            return ControlState(generation: generation, accountingFault: accountingFault,
                                operationInFlight: inFlight != nil,
                                activeSession: session.flatMap { acknowledgments[$0.0.id] },
                                approvalPending: challenge != nil || approval != nil)
        }
    }

    // Engine integration must use this gate as its sole generation owner.
    func permits(_ expected: UInt64) -> Bool {
        locked { expire(clock()); return !accountingFault && generation == expected }
    }

    // Engine invalidation and mode selection use the same lock and counter.
    @discardableResult
    func cancel() -> UInt64 {
        locked {
            challenge = nil
            approval = nil
            session = nil
            generation += 1
            return generation
        }
    }

    func pause() {
        locked {
            if challenge != nil || approval != nil || session != nil { generation += 1 }
            challenge = nil
            approval = nil
            session = nil
        }
    }

    // Admission is the linearization point, not proof that the OS call began.
    func admit(generation expected: UInt64, requiresCleanup: Bool = false) -> UUID? {
        locked {
            expire(clock())
            guard !accountingFault, session != nil, generation == expected, inFlight == nil else { return nil }
            let token = UUID()
            inFlight = token
            phase = requiresCleanup ? .pressAdmitted : .ordinary
            return token
        }
    }

    // Called immediately before the admitted press is submitted. Once this
    // succeeds the caller owes a release even if cancellation races posting.
    func beginPress(_ token: UUID, generation expected: UInt64) -> Bool {
        locked {
            expire(clock())
            guard !accountingFault, inFlight == token, phase == .pressAdmitted,
                  generation == expected else { return false }
            phase = .releaseRequired
            return true
        }
    }

    func permitsGestureProgress(_ token: UUID, generation expected: UInt64) -> Bool {
        locked {
            expire(clock())
            return !accountingFault && inFlight == token && phase == .releaseRequired &&
                generation == expected
        }
    }

    // Caller must perform only the mandatory release for an admitted gesture.
    // No new operation is admitted during draining.
    func complete(_ token: UUID, cleanupSubmitted: Bool = false) -> Bool {
        locked {
            guard inFlight == token, phase != .releaseRequired || cleanupSubmitted else {
                accountingFault = true
                challenge = nil
                approval = nil
                session = nil
                generation += 1
                return false
            }
            inFlight = nil
            phase = .ordinary
            return true
        }
    }

    struct Acknowledgment: Equatable {
        let request: Request
        let committedGeneration: UInt64
        let sessionDeadline: TimeInterval
    }

    func acknowledgment(for id: UUID) -> Acknowledgment? {
        locked { acknowledgments[id] }
    }

    private var acknowledgments: [UUID: Acknowledgment] = [:]

    func snapshot() -> (generation: UInt64, active: Bool, draining: Bool, approved: Bool) {
        locked {
            expire(clock())
            return (generation, session != nil, session == nil && inFlight != nil, approval != nil)
        }
    }
}
