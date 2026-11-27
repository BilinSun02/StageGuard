import Foundation

typealias WindowID = UInt32

struct Snapshot: Equatable {
    let space: UInt64
    let visible: Set<WindowID>
    let groups: Set<Set<WindowID>>
}

// All decisions are pure and can be tested without macOS.
struct MergePolicy {
    static func stripTemporarilyUnavailable(previous: Snapshot, current: Snapshot) -> Bool {
        guard previous.space == current.space, current.groups.isEmpty,
              previous.visible.isSubset(of: current.visible) else { return false }
        let previousStrip = previous.groups.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        // An overlay can hide the entire AX strip while CoreGraphics reports some
        // of its thumbnails as on-screen windows. Keep the last coherent baseline.
        return !previousStrip.isDisjoint(with: current.visible)
            && !previousStrip.isSubset(of: current.visible)
    }

    static func candidates(previous: Snapshot, current: Snapshot) -> [Set<WindowID>] {
        guard previous.space == current.space,
              !previous.visible.isEmpty,
              !current.visible.subtracting(previous.visible).isEmpty else { return [] }
        let lost = previous.visible.subtracting(current.visible)
        // Never merge a group containing a window that wasn't previously on stage.
        return current.groups.filter { !$0.isEmpty && $0.isSubset(of: lost) }
            .sorted { $0.sorted().lexicographicallyPrecedes($1.sorted()) }
    }

    static func next(remaining: Set<WindowID>, anchor: Set<WindowID>,
                     space: UInt64, current: Snapshot) -> Set<WindowID>? {
        guard current.space == space, !anchor.isEmpty,
              anchor.isSubset(of: current.visible) else { return nil }
        let lost = remaining.subtracting(current.visible)
        return current.groups.filter { !$0.isEmpty && $0.isSubset(of: lost) }
            .sorted { $0.sorted().lexicographicallyPrecedes($1.sorted()) }.first
    }
}

// Require two consecutive identical readings; animations produce transient sets.
struct Stabilizer {
    private var last: Snapshot?
    private var count = 0
    mutating func reset() { last = nil; count = 0 }
    mutating func ingest(_ value: Snapshot) -> Bool {
        if last == value { count += 1 } else { last = value; count = 1 }
        return count >= 2
    }
}
