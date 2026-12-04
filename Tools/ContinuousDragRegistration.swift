import Foundation
import CoreGraphics

// Read-only registration evidence. This does not create, enable, disable,
// rearm or retire a tap. Shared by the isolated tests and production drag adapter. Caller must
// serialize snapshots with the real tap owner and attest actual lifecycle.
enum ContinuousDragRegistration {
    struct Row: Equatable {
        let id: UInt32
        let owner: Int32
        let target: Int32
        let annotated: Bool
        let listenOnly: Bool
        let mask: UInt64
        let enabled: Bool

        func matchesRole(owner pid: Int32) -> Bool {
            owner == pid && target == 0 && annotated && listenOnly
        }
    }

    enum Result: Equatable {
        case identity(UInt32), unavailable, ambiguous, changed, incompleteMask, disabled
    }

    // Never treat a failed or truncated enumeration as an empty list.
    static func snapshot() -> [Row]? {
        var count: UInt32 = 0
        guard CGGetEventTapList(0, nil, &count) == .success, count <= 4096 else { return nil }
        // Query even when the first count is zero; the second call must
        // establish a complete result within the allocated capacity.
        let capacity = max(count, 1)
        var rows = [CGEventTapInformation](repeating: CGEventTapInformation(), count: Int(capacity))
        count = capacity
        let result = rows.withUnsafeMutableBufferPointer {
            CGGetEventTapList(capacity, $0.baseAddress, &count)
        }
        guard result == .success, count <= capacity else { return nil }
        let snapshot = rows.prefix(Int(count)).map {
            Row(id: $0.eventTapID, owner: $0.tappingProcess, target: $0.processBeingTapped,
                annotated: $0.tapPoint == .cgAnnotatedSessionEventTap,
                listenOnly: $0.options == .listenOnly, mask: $0.eventsOfInterest, enabled: $0.enabled)
        }
        return unique(snapshot) ? snapshot : nil
    }

    private static func unique(_ rows: [Row]) -> Bool {
        Set(rows.map(\.id)).count == rows.count
    }

    // Prefer the ID of exactly one newly registered tap rather than assuming
    // that an arbitrary tap in the same process belongs to the transaction.
    // Concurrent changes among existing role-matched registrations refuse.
    static func identify(before: [Row]?, after: [Row]?, owner: Int32) -> Result {
        guard owner > 0, let before, let after else { return .unavailable }
        guard unique(before), unique(after) else { return .ambiguous }
        let prior = before.filter { $0.matchesRole(owner: owner) }
        let current = after.filter { $0.matchesRole(owner: owner) }
        let allPriorIDs = Set(before.map(\.id))
        let added = current.filter { !allPriorIDs.contains($0.id) }
        guard added.count == 1, let candidate = added.first else { return .ambiguous }
        guard prior.allSatisfy({ current.contains($0) }),
              current.count == prior.count + 1 else { return .changed }
        return verify(rows: after, id: candidate.id, owner: owner)
    }

    static func verify(rows: [Row]?, id: UInt32, owner: Int32) -> Result {
        guard owner > 0, id > 0, let rows else { return .unavailable }
        guard unique(rows) else { return .ambiguous }
        guard let row = rows.first(where: { $0.id == id }),
              row.matchesRole(owner: owner) else { return .changed }
        guard row.enabled else { return .disabled }
        let required = ContinuousDragObservationPolicy.requiredMask
        guard row.mask & required == required else { return .incompleteMask }
        return .identity(id)
    }

    // Absence is corroborating evidence only. It must never stand in for
    // actual owner-side port invalidation and run-loop-source removal.
    static func retirementObserved(rows: [Row]?, id: UInt32,
                                   portInvalidated: Bool, sourceRemoved: Bool) -> Bool {
        guard id > 0, portInvalidated, sourceRemoved, let rows, unique(rows) else { return false }
        return !rows.contains(where: { $0.id == id })
    }
}
