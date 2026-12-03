import Foundation

// Isolated, caller-serialized bridge. No taps, posting, mutation or authorization.
// Ordinals must be assigned at ingress, before any queue that could lose work.
// Caller owns a unique local lifetime token, actual sampling and teardown.
// No claim of coverage between samples or of unreported ingress loss.
struct ContinuousDragIngress {
    typealias Policy = ContinuousDragObservationPolicy
    struct Sample {
        let lifetime: UUID
        let observation: Policy.Observation
        let portValid: Bool
        let sourceAttached: Bool
    }
    private let lifetime: UUID
    private let initial: Policy.Observation
    private var next: UInt64 = 1
    private(set) var policy: Policy
    var evidenceComplete: Bool { policy.evidenceComplete }

    init(sample: Sample, tag: Int64, pid: Int64, start: TimeInterval,
         deadline: TimeInterval, drainDuration: TimeInterval) {
        lifetime = sample.lifetime
        initial = sample.observation
        policy = Policy(observation: sample.observation, tag: tag, pid: pid,
                        start: start, deadline: deadline, drainDuration: drainDuration)
        if !sample.portValid || !sample.sourceAttached {
            policy.step(.gap, at: start, observation: sample.observation)
        }
    }

    // A discontinuous ordinal or changed local lifetime is never repaired.
    // No queued envelope can impersonate owner-side cleanup.
    private mutating func validateIngress(_ ordinal: UInt64, sample: Sample, at now: TimeInterval) -> Bool {
        guard policy.phase != .terminal, policy.failure == nil else { return false }
        guard ordinal == next, next < UInt64.max,
              sample.lifetime == lifetime, sample.portValid, sample.sourceAttached else {
            policy.step(.gap, at: now, observation: initial)
            return false
        }
        next += 1
        return true
    }

    mutating func ingest(_ event: Policy.Event, ordinal: UInt64, sample: Sample, at now: TimeInterval) {
        guard validateIngress(ordinal, sample: sample, at: now) else { return }
        if case .cleanup = event {
            policy.step(.gap, at: now, observation: initial)
            return
        }
        policy.step(event, at: now, observation: sample.observation)
    }

    // Owner-only call after actual disable/remove/invalidate and registration check.
    // A mismatched owner must not claim cleanup even after rejection.
    // A failed prior proof stays rejected; actual cleanup remains possible.
    mutating func retire(ordinal: UInt64, before: Sample, at now: TimeInterval,
                         portInvalidated: Bool, sourceRemoved: Bool, registrationAbsent: Bool) {
        guard policy.phase != .terminal else { return }
        let sameOwner = before.lifetime == lifetime
        if policy.failure == nil {
            _ = validateIngress(ordinal, sample: before, at: now)
        }
        let retired = sameOwner && portInvalidated && sourceRemoved && registrationAbsent
        policy.step(.cleanup(retired: retired), at: now, observation: before.observation)
    }
}
