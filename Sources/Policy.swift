import Foundation

// Testbench transport is deliberately limited to non-mutating selections.
enum TestControlCommand: String {
    case status, observe, pause
}

enum TestControlInvocation: Equatable {
    case normalLaunch, testLaunch, command(TestControlCommand), invalid

    static func parse(_ arguments: [String]) -> Self {
        let args = arguments.filter { !$0.hasPrefix("-psn_") }
        if args.isEmpty { return .normalLaunch }
        if args == ["--test-controls"] { return .testLaunch }
        if args.count == 2, args[0] == "--control",
           let command = TestControlCommand(rawValue: args[1]) {
            return .command(command)
        }
        return .invalid
    }
}

struct TestControlRequest {
    let id: UUID
    let command: TestControlCommand
    let deadline: TimeInterval

    static let timeout: TimeInterval = 5

    static func parse(id: String, command: String, deadline: TimeInterval,
                      now: TimeInterval) -> Self? {
        guard let id = UUID(uuidString: id),
              let command = TestControlCommand(rawValue: command),
              deadline.isFinite, now.isFinite,
              deadline > now, deadline - now <= timeout else { return nil }
        return Self(id: id, command: command, deadline: deadline)
    }
}

// A directly executed CLI need not have an application-shaped Bundle.main.
// Derive the enclosing bundle from the actual executable path and validate
// its on-disk metadata. File identity also handles case aliases on APFS.
struct TestControlBundleIdentity {
    static let identifier = "local.stageguard"
    let bundleURL: URL
    let executableURL: URL

    static func sameFile(_ lhs: URL, _ rhs: URL) -> Bool {
        let fm = FileManager.default
        guard let a = try? fm.attributesOfItem(atPath: lhs.resolvingSymlinksInPath().path),
              let b = try? fm.attributesOfItem(atPath: rhs.resolvingSymlinksInPath().path),
              let ad = a[.systemNumber] as? NSNumber, let bd = b[.systemNumber] as? NSNumber,
              let ai = a[.systemFileNumber] as? NSNumber, let bi = b[.systemFileNumber] as? NSNumber
        else { return false }
        return ad == bd && ai == bi
    }

    static func resolve(executableURL: URL) -> Self? {
        guard executableURL.isFileURL else { return nil }
        let executable = executableURL.standardizedFileURL.resolvingSymlinksInPath()
        let macOS = executable.deletingLastPathComponent()
        let contents = macOS.deletingLastPathComponent()
        let bundle = contents.deletingLastPathComponent()
        guard macOS.lastPathComponent.lowercased() == "macos",
              contents.lastPathComponent.lowercased() == "contents",
              bundle.pathExtension.lowercased() == "app",
              let data = try? Data(contentsOf: contents.appendingPathComponent("Info.plist")),
              let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
              plist["CFBundleIdentifier"] as? String == identifier,
              plist["CFBundlePackageType"] as? String == "APPL",
              plist["CFBundleExecutable"] as? String == "StageGuard",
              sameFile(executable, macOS.appendingPathComponent("StageGuard"))
        else { return nil }
        return Self(bundleURL: bundle, executableURL: executable)
    }

    func matches(bundle: URL?, executable: URL?) -> Bool {
        guard let bundle, let executable else { return false }
        return Self.sameFile(bundleURL, bundle) && Self.sameFile(executableURL, executable)
    }
}

// Independent cancellation signal; only the engine applies a new generation.
final class CancellationGeneration {
    private let lock = NSLock()
    private var generation: UInt64 = 0

    func cancel() -> UInt64 {
        lock.lock(); defer { lock.unlock() }
        generation &+= 1
        return generation
    }

    func permits(_ value: UInt64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return generation == value
    }
}

// Queue-confined authorization for the standard drag-only diagnostic.
// A generation is granted only by explicit mode selection. Per-transition
// resets and invalidation may end a session, but never replenish its allowance.
struct DragDiagnosticSession {
    enum Phase: String { case inactive, awaitingBaseline, armed, consumed, terminal }
    private(set) var phase: Phase = .inactive
    private(set) var generation: UInt64?

    var isActive: Bool {
        phase == .awaitingBaseline || phase == .armed || phase == .consumed
    }

    mutating func select(generation: UInt64?) {
        self.generation = generation
        phase = generation == nil ? .inactive : .awaitingBaseline
    }

    mutating func establishBaseline(generation: UInt64) -> Bool {
        guard self.generation == generation, phase == .awaitingBaseline else { return false }
        phase = .armed
        return true
    }

    mutating func consume(generation: UInt64) -> Bool {
        guard self.generation == generation, phase == .armed else { return false }
        phase = .consumed
        return true
    }

    @discardableResult
    mutating func terminate() -> Bool {
        guard isActive else { return false }
        phase = .terminal
        return true
    }
}

// Sticky input veto. No input payload is stored.
final class InputActivityVeto {
    private let lock = NSLock()
    private var interrupted = false

    func interrupt() {
        lock.lock(); defer { lock.unlock() }
        interrupted = true
    }

    var isClean: Bool {
        lock.lock(); defer { lock.unlock() }
        return !interrupted
    }
}

typealias WindowID = UInt32

struct Snapshot: Equatable {
    let space: UInt64
    let visible: Set<WindowID>
    let groups: Set<Set<WindowID>>
}

// Independent WindowServer space/order observations. These are not Stage Manager
// stage identifiers: shared desktop-Space membership never proves shared stage.
enum WindowSpaceMembership: Equatable {
    case spaces(Set<UInt64>)
    case empty
    case unavailable(String)

    var diagnostic: String {
        switch self {
        case .spaces(let values): return "spaces:\(values.sorted())"
        case .empty: return "emptyAmbiguous"
        case .unavailable(let reason): return "unavailable:\(reason)"
        }
    }
}

enum WindowOrderMembership: Equatable {
    case orderedIn
    case orderedOut
    case unavailable(String)

    var diagnostic: String {
        switch self {
        case .orderedIn: return "orderedIn"
        case .orderedOut: return "orderedOut"
        case .unavailable(let reason): return "unavailable:\(reason)"
        }
    }
}

struct WindowServerWindowEvidence: Equatable {
    let spaces: WindowSpaceMembership
    let order: WindowOrderMembership
    let spacesSymbol: String
    let orderSymbol: String
}

enum WindowSpaceComparison: String {
    case unchanged = "spaceSetUnchanged"
    case changed = "spaceSetChanged"
    case emptyAmbiguous
    case unavailable
}

enum WindowSpaceRelation: String {
    case overlap
    case disjoint
    case emptyAmbiguous
    case unavailable
}

// Diagnostic-only identity of a reading. Button order is AX traversal order,
// not a claim about thumbnail geometry; window order is CG metadata.
struct StageEvidenceWindowOwner: Equatable {
    let id: WindowID
    let pid: Int32
}

struct StageEvidenceReadingKey: Equatable {
    let snapshot: Snapshot
    let orderedGroups: [[WindowID]]
    let frontToBack: [WindowID]
    let foregroundPID: Int32?
    let visibleOwners: [StageEvidenceWindowOwner]
}

struct StageEvidenceSettleGate {
    static let minimumDwell: TimeInterval = 0.6
    private var last: StageEvidenceReadingKey?
    private var firstSeen: TimeInterval = 0
    private var observations = 0

    mutating func reset() {
        last = nil
        firstSeen = 0
        observations = 0
    }

    mutating func ingest(_ reading: StageEvidenceReadingKey, now: TimeInterval) -> Bool {
        if last != reading || now < firstSeen {
            last = reading
            firstSeen = now
            observations = 1
        } else {
            observations = min(observations + 1, 2)
        }
        return observations >= 2 && now - firstSeen >= Self.minimumDwell
    }
}

struct StageEvidenceInventorySelection: Equatable {
    let total: Int
    let selected: [WindowID]
    var truncated: Bool { selected.count < total }
}

// Diagnostic classification only. An alternate AX record is still AX, not an
// independent native group identifier. Never use it for recovery authorization.
enum StageEvidenceGroupRecord: String {
    case actionable, actionableOutsideExposedGroups, nonActionableMatchesStrip, nonActionableOutsideStrip
    case nonActionablePartialOverlap, malformed, empty

    static func classify(_ orderedIDs: [WindowID], actionable: Bool,
                         exposedGroups: Set<Set<WindowID>>) -> Self {
        if orderedIDs.isEmpty { return .empty }
        let ids = Set(orderedIDs)
        guard !ids.contains(0), ids.count == orderedIDs.count else { return .malformed }
        if actionable { return exposedGroups.contains(ids) ? .actionable : .actionableOutsideExposedGroups }
        if exposedGroups.contains(ids) { return .nonActionableMatchesStrip }
        let exposed = exposedGroups.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        return ids.isDisjoint(with: exposed) ? .nonActionableOutsideStrip : .nonActionablePartialOverlap
    }
}

// Diagnostic-only comparison of observed projections, not native group identity.
// "Unrepresented" means absent from both observed sets, not closed or overflow.
struct StageEvidenceProjectionDelta: Equatable {
    let visibleToStrip: Set<WindowID>
    let stripToVisible: Set<WindowID>
    let becameUnrepresented: Set<WindowID>
    let becameRepresented: Set<WindowID>
    let removedExposedGroups: Set<Set<WindowID>>
    let addedExposedGroups: Set<Set<WindowID>>

    static func compare(before: Snapshot, after: Snapshot) -> Self? {
        guard before.space == after.space else { return nil }
        func stripIDs(_ snapshot: Snapshot) -> Set<WindowID>? {
            var seen = Set<WindowID>()
            guard !snapshot.visible.contains(0) else { return nil }
            for group in snapshot.groups {
                guard !group.isEmpty, !group.contains(0),
                      seen.isDisjoint(with: group),
                      snapshot.visible.isDisjoint(with: group) else { return nil }
                seen.formUnion(group)
            }
            return seen
        }
        guard let oldStrip = stripIDs(before), let newStrip = stripIDs(after) else { return nil }
        let oldRepresented = before.visible.union(oldStrip)
        let newRepresented = after.visible.union(newStrip)
        return Self(visibleToStrip: before.visible.intersection(newStrip),
                    stripToVisible: oldStrip.intersection(after.visible),
                    becameUnrepresented: oldRepresented.subtracting(newRepresented),
                    becameRepresented: newRepresented.subtracting(oldRepresented),
                    removedExposedGroups: before.groups.subtracting(after.groups),
                    addedExposedGroups: after.groups.subtracting(before.groups))
    }

    var diagnostic: String {
        func ordered(_ groups: Set<Set<WindowID>>) -> [[WindowID]] {
            groups.map { $0.sorted() }.sorted { $0.lexicographicallyPrecedes($1) }
        }
        return "visibleToStrip=\(visibleToStrip.sorted()) stripToVisible=\(stripToVisible.sorted()) " +
            "becameUnrepresented=\(becameUnrepresented.sorted()) becameRepresented=\(becameRepresented.sorted()) " +
            "removedExposedGroups=\(ordered(removedExposedGroups)) addedExposedGroups=\(ordered(addedExposedGroups)) " +
            "nativeGroupContinuity=unproven authorizationUse=none"
    }
}

enum StageEvidencePolicy {
    static let maximumWindowIDs = 16
    static let maximumInventoryIDs = 16

    // These are unrepresented CG candidates, not inferred stage groups.
    // The independent budget cannot displace ordinary tracked-window samples.
    static func inventorySelection(candidates: Set<WindowID>,
                                   represented: Set<WindowID>) -> StageEvidenceInventorySelection {
        let ids = candidates.subtracting(represented).filter { $0 != 0 }.sorted()
        return StageEvidenceInventorySelection(total: ids.count,
            selected: Array(ids.prefix(maximumInventoryIDs)))
    }
    static let stageGroupContinuity = "unproven"

    static func allTrackedIDs(_ snapshot: Snapshot, additional: Set<WindowID> = []) -> [WindowID] {
        let strip = snapshot.groups.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        return snapshot.visible.union(strip).union(additional).sorted()
    }

    static func allTrackedIDs(previous: Snapshot, current: Snapshot) -> [WindowID] {
        Array(Set(allTrackedIDs(previous)).union(allTrackedIDs(current)).sorted())
    }

    static func trackedIDs(_ snapshot: Snapshot, additional: Set<WindowID> = []) -> [WindowID] {
        Array(allTrackedIDs(snapshot, additional: additional).prefix(maximumWindowIDs))
    }

    static func trackedIDs(previous: Snapshot, current: Snapshot) -> [WindowID] {
        Array(allTrackedIDs(previous: previous, current: current).prefix(maximumWindowIDs))
    }

    static func compare(_ before: WindowSpaceMembership?, _ after: WindowSpaceMembership?) -> WindowSpaceComparison {
        guard let before, let after else { return .unavailable }
        switch (before, after) {
        case let (.spaces(a), .spaces(b)):
            guard !a.isEmpty, !b.isEmpty else { return .emptyAmbiguous }
            return a == b ? .unchanged : .changed
        case (.unavailable, _), (_, .unavailable): return .unavailable
        case (.empty, _), (_, .empty): return .emptyAmbiguous
        }
    }

    static func relation(_ lhs: WindowSpaceMembership?, _ rhs: WindowSpaceMembership?) -> WindowSpaceRelation {
        guard let lhs, let rhs else { return .unavailable }
        switch (lhs, rhs) {
        case let (.spaces(a), .spaces(b)):
            guard !a.isEmpty, !b.isEmpty else { return .emptyAmbiguous }
            return a.isDisjoint(with: b) ? .disjoint : .overlap
        case (.unavailable, _), (_, .unavailable): return .unavailable
        case (.empty, _), (_, .empty): return .emptyAmbiguous
        }
    }
}


struct WindowFrame: Equatable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    init(_ rect: CGRect) {
        x = rect.origin.x
        y = rect.origin.y
        width = rect.size.width
        height = rect.size.height
    }

    var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    var isUsable: Bool {
        [x, y, width, height].allSatisfy(\.isFinite) && width >= 100 && height >= 80
    }

    func approximatelyMatches(_ other: WindowFrame, tolerance: Double = 2) -> Bool {
        tolerance.isFinite && tolerance >= 0 &&
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance &&
        abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}

// AXWindowNumber, when present, is authoritative. A missing number may use
// a unique geometry match, but a contradictory number must never do so.
struct AXWindowIdentityEvidence {
    let number: WindowID?
    let frame: WindowFrame?
    let validOwnerAndRole: Bool
}

enum AXWindowIdentityPolicy {
    static func uniqueIndex(id: WindowID, frame: WindowFrame,
                            candidates: [AXWindowIdentityEvidence]) -> Int? {
        guard frame.isUsable else { return nil }
        let numbered = candidates.indices.filter { candidates[$0].number == id }
        if numbered.count > 1 { return nil }
        func matches(_ index: Int) -> Bool {
            let candidate = candidates[index]
            return candidate.validOwnerAndRole &&
                (candidate.frame?.approximatelyMatches(frame) ?? false)
        }
        if let index = numbered.first { return matches(index) ? index : nil }
        let unnumbered = candidates.indices.filter {
            candidates[$0].number == nil && matches($0)
        }
        return unnumbered.count == 1 ? unnumbered[0] : nil
    }
}

struct WindowGeometry: Equatable {
    let id: WindowID
    let pid: Int32
    let frame: WindowFrame
}

struct DragRestorationPlan: Equatable {
    let space: UInt64
    let group: Set<WindowID>
    let expectedVisible: Set<WindowID>
    let originalWindows: [WindowID: WindowGeometry]
    let destination: WindowGeometry
}

enum DragRestorationPolicy {
    static func isValid(_ plan: DragRestorationPlan) -> Bool {
        guard !plan.group.isEmpty, plan.group.count <= 16,
              Set(plan.originalWindows.keys) == plan.group,
              plan.group.isSubset(of: plan.expectedVisible),
              plan.expectedVisible.contains(plan.destination.id),
              !plan.group.contains(plan.destination.id),
              plan.destination.pid > 0, plan.destination.frame.isUsable else { return false }
        return plan.originalWindows.allSatisfy { id, window in
            id == window.id && window.pid > 0 && window.frame.isUsable
        }
    }

    static func canRestore(_ plan: DragRestorationPlan, current: Snapshot,
                           foregroundPID: Int32?, now: TimeInterval,
                           postedAt: TimeInterval, maxAge: TimeInterval = 3,
                           inputIdle: Bool) -> Bool {
        guard isValid(plan), current.space == plan.space,
              current.visible == plan.expectedVisible,
              let foregroundPID, now.isFinite, postedAt.isFinite,
              maxAge.isFinite, maxAge > 0, now >= postedAt,
              now - postedAt <= maxAge, inputIdle else { return false }
        let sourcePIDs = Set(plan.originalWindows.values.map(\.pid))
        return foregroundPID == plan.destination.pid || sourcePIDs.contains(foregroundPID)
    }
}


// Scope restoration to proven returned members without changing the
// original transaction's membership expectation.
struct RecoveryRestorationScope {
    let plan: DragRestorationPlan
    let missing: Set<WindowID>

    var isPartial: Bool { !missing.isEmpty }

    static func select(original: DragRestorationPlan, started: Snapshot,
                       current: Snapshot) -> RecoveryRestorationScope? {
        guard DragRestorationPolicy.isValid(original),
              started.space == original.space, current.space == original.space,
              started.groups.contains(original.group),
              started.visible.isDisjoint(with: original.group),
              original.expectedVisible == started.visible.union(original.group),
              started.visible.isSubset(of: current.visible),
              current.visible.isSubset(of: original.expectedVisible) else { return nil }
        let returned = original.group.intersection(current.visible)
        let missing = original.group.subtracting(returned)
        guard !returned.isEmpty else { return nil }
        var seen = Set<WindowID>()
        for group in current.groups {
            guard !group.isEmpty, group.isDisjoint(with: current.visible),
                  seen.isDisjoint(with: group) else { return nil }
            seen.formUnion(group)
            if !group.isDisjoint(with: missing) && !group.isSubset(of: missing) { return nil }
        }
        guard missing.isSubset(of: seen) else { return nil }
        let scoped = DragRestorationPlan(space: original.space, group: returned,
            expectedVisible: current.visible,
            originalWindows: original.originalWindows.filter { returned.contains($0.key) },
            destination: original.destination)
        guard DragRestorationPolicy.isValid(scoped) else { return nil }
        return RecoveryRestorationScope(plan: scoped, missing: missing)
    }
}

// Residual AX recovery is limited to descendants of the first exact group.
// The original expectation and already verified members never shrink.
// Two independent read-only window-number sources. A contradictory number
// is not eligible for geometry fallback, even in evidence-only collection.
enum StripEvidenceNumber: Equatable {
    case publicNumber(WindowID), privateNumber(WindowID), bothNumbers(WindowID)
    case unavailable, conflict

    static func resolve(attribute: WindowID?, spi: WindowID?) -> Self {
        let a = attribute.flatMap { $0 == 0 ? nil : $0 }
        let b = spi.flatMap { $0 == 0 ? nil : $0 }
        switch (a, b) {
        case let (a?, b?): return a == b ? .bothNumbers(a) : .conflict
        case let (a?, nil): return .publicNumber(a)
        case let (nil, b?): return .privateNumber(b)
        case (nil, nil): return .unavailable
        }
    }

    var id: WindowID? {
        switch self {
        case .publicNumber(let id), .privateNumber(let id), .bothNumbers(let id): return id
        case .unavailable, .conflict: return nil
        }
    }

    var label: String {
        switch self {
        case .publicNumber: return "AXWindowNumber"
        case .privateNumber: return "privateSPI"
        case .bothNumbers: return "bothNumbers"
        case .unavailable: return "unavailable"
        case .conflict: return "conflict"
        }
    }
}

// Diagnostic classifications only. Never consumed by recovery authorization.
enum StripEvidenceIdentity: String {
    case sameNumberedAX, sameGeometryMappedAX, sameCGOwnerOnly
    case cgUnavailable, cgMissing, cgAmbiguous, ownerChanged, processChanged, axIdentityChanged

    static func classify(beforeCount: Int?, afterCount: Int?, ownerMatches: Bool?,
                         processMatches: Bool?, axMatches: Bool?, numberedBoth: Bool) -> Self {
        guard let beforeCount, let afterCount else { return .cgUnavailable }
        if beforeCount == 0 || afterCount == 0 { return .cgMissing }
        guard beforeCount == 1, afterCount == 1 else { return .cgAmbiguous }
        guard let ownerMatches else { return .cgUnavailable }
        guard ownerMatches else { return .ownerChanged }
        if processMatches == false { return .processChanged }
        if axMatches == false { return .axIdentityChanged }
        if axMatches == true { return numberedBoth ? .sameNumberedAX : .sameGeometryMappedAX }
        return .sameCGOwnerOnly
    }
}

enum ResidualAXPolicy {
    static let requestLimit = 4
    static let requestAge: TimeInterval = 6
    static let verificationAge: TimeInterval = 10

    enum Progress: String {
        case strict, terminalUnrelatedStripDelta
        case invalidOriginal, changedSpace, invalidReturnedMembers, changedVisible
        case ambiguousStrip, mixedResidual, unaccountedMissing, unrelatedStripChanged

        var permitsRepair: Bool { self == .strict || self == .terminalUnrelatedStripDelta }
    }

    // A terminal repair is not authorization for another grouping request.
    // Permit only a fully returned original group and a whole-group strip
    // availability delta. Never tolerate regrouping of shared unrelated IDs.
    static func progress(original: DragRestorationPlan, started: Snapshot,
                         current: Snapshot, verified: Set<WindowID>,
                         returned: Set<WindowID>, pending: Set<WindowID>) -> Progress {
        guard DragRestorationPolicy.isValid(original), started.space == original.space,
              started.groups.contains(original.group), started.visible.isDisjoint(with: original.group),
              original.expectedVisible == started.visible.union(original.group) else { return .invalidOriginal }
        guard current.space == original.space else { return .changedSpace }
        guard verified.isSubset(of: original.group), !verified.isEmpty,
              !pending.isEmpty, pending.isSubset(of: original.group.subtracting(verified)),
              !returned.isEmpty, returned.isSubset(of: pending) else { return .invalidReturnedMembers }
        let present = verified.union(returned)
        guard current.visible == started.visible.union(present) else { return .changedVisible }
        let missing = original.group.subtracting(present)
        let unrelatedBefore = started.groups.subtracting([original.group])
        var residual = Set<Set<WindowID>>()
        var seen = Set<WindowID>()
        for group in current.groups {
            guard !group.isEmpty, group.isDisjoint(with: current.visible),
                  seen.isDisjoint(with: group) else { return .ambiguousStrip }
            seen.formUnion(group)
            if !group.isDisjoint(with: original.group) {
                guard group.isSubset(of: missing) else { return .mixedResidual }
                residual.insert(group)
            }
        }
        let accounted = residual.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        guard accounted == missing else { return .unaccountedMissing }
        let unrelatedNow = current.groups.subtracting(residual)
        if unrelatedNow == unrelatedBefore { return .strict }
        guard missing.isEmpty else { return .unrelatedStripChanged }
        let removed = unrelatedBefore.subtracting(unrelatedNow)
        let added = unrelatedNow.subtracting(unrelatedBefore)
        let removedIDs = removed.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        let addedIDs = added.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        guard removedIDs.isDisjoint(with: addedIDs) else { return .unrelatedStripChanged }
        return .terminalUnrelatedStripDelta
    }

    enum Consistency: String {
        case exact, invalidOriginal, changedSpace, invalidVerified, changedVisible
        case ambiguousStrip, mixedResidual, unrelatedStripChanged, unaccountedMissing
    }

    static func consistency(original: DragRestorationPlan, started: Snapshot,
                            current: Snapshot, verified: Set<WindowID>) -> Consistency {
        guard DragRestorationPolicy.isValid(original), started.space == original.space,
              started.groups.contains(original.group), started.visible.isDisjoint(with: original.group),
              original.expectedVisible == started.visible.union(original.group) else { return .invalidOriginal }
        guard current.space == original.space else { return .changedSpace }
        guard verified.isSubset(of: original.group) else { return .invalidVerified }
        guard current.visible == started.visible.union(verified) else { return .changedVisible }
        let missing = original.group.subtracting(verified)
        let unrelated = started.groups.subtracting([original.group])
        var residual = Set<Set<WindowID>>()
        var seen = Set<WindowID>()
        for group in current.groups {
            guard !group.isEmpty, group.isDisjoint(with: current.visible),
                  seen.isDisjoint(with: group) else { return .ambiguousStrip }
            seen.formUnion(group)
            if !group.isDisjoint(with: original.group) {
                guard group.isSubset(of: missing) else { return .mixedResidual }
                residual.insert(group)
            }
        }
        guard current.groups.subtracting(residual) == unrelated else { return .unrelatedStripChanged }
        let accounted = residual.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        return accounted == missing ? .exact : .unaccountedMissing
    }

    static func consistent(original: DragRestorationPlan, started: Snapshot,
                           current: Snapshot, verified: Set<WindowID>) -> Bool {
        consistency(original: original, started: started, current: current, verified: verified) == .exact
    }

    struct Decision {
        let group: Set<WindowID>?
        let reasons: [String]
        let scope: Consistency
        let eligible: Set<Set<WindowID>>
        let unattempted: Set<Set<WindowID>>
    }

    // Report independent failures from the same inputs that authorize a request.
    // No failure can be masked by another earlier guard.
    static func decision(original: DragRestorationPlan, started: Snapshot,
                         current: Snapshot, verified: Set<WindowID>,
                         attempted: Set<Set<WindowID>>, now: TimeInterval,
                         inputBoundary: TimeInterval, safe: Bool) -> Decision {
        let scope = consistency(original: original, started: started, current: current, verified: verified)
        let missing = original.group.subtracting(verified)
        let eligible = current.groups.filter { !$0.isEmpty && $0.isSubset(of: missing) }
        let unattempted = eligible.subtracting(attempted)
        var reasons: [String] = []
        if !safe { reasons.append("authorizationUnsafe") }
        if !now.isFinite || !inputBoundary.isFinite || now < inputBoundary {
            reasons.append("invalidClock")
        } else if now - inputBoundary >= requestAge {
            reasons.append("requestAgeExceeded")
        }
        if verified.isEmpty { reasons.append("noVerifiedProgress") }
        if verified == original.group { reasons.append("originalGroupComplete") }
        if !attempted.contains(original.group) { reasons.append("originalNotAttempted") }
        if attempted.count >= requestLimit { reasons.append("requestLimit") }
        if scope != .exact { reasons.append(scope.rawValue) }
        if unattempted.isEmpty {
            reasons.append(eligible.isEmpty ? "noExactResidualGroup" : "allResidualGroupsAttempted")
        }
        let selected = reasons.isEmpty ? unattempted.min {
            $0.sorted().lexicographicallyPrecedes($1.sorted())
        } : nil
        return Decision(group: selected, reasons: reasons, scope: scope,
                        eligible: eligible, unattempted: unattempted)
    }

    static func next(original: DragRestorationPlan, started: Snapshot,
                     current: Snapshot, verified: Set<WindowID>,
                     attempted: Set<Set<WindowID>>, now: TimeInterval,
                     inputBoundary: TimeInterval, safe: Bool) -> Set<WindowID>? {
        decision(original: original, started: started, current: current, verified: verified,
                 attempted: attempted, now: now, inputBoundary: inputBoundary, safe: safe).group
    }
}

// Read-only settling verifier. AX success is a prerequisite, not evidence
// that CGWindow geometry has caught up. Require two consecutive observations
// within the existing per-component tolerance; a mismatch clears the streak.
struct DragSettlingVerifier {
    enum Status: String { case waiting, verified, expired, cancelled }
    let expected: Set<WindowID>
    let deadline: TimeInterval
    let maxSamples: Int
    private(set) var status: Status = .waiting
    private(set) var samples = 0
    private(set) var verifiedWindows: Set<WindowID> = []
    private(set) var focusVerified = false
    private var previousMatches: Set<WindowID> = []
    private var previousFocus = false

    init(expected: Set<WindowID>, deadline: TimeInterval, maxSamples: Int = 8) {
        self.expected = expected
        self.deadline = deadline
        self.maxSamples = maxSamples
    }

    mutating func observe(now: TimeInterval, safe: Bool,
                          matches: Set<WindowID>, focusMatches: Bool) {
        guard status == .waiting else { return }
        guard safe else {
            status = .cancelled
            verifiedWindows = []
            focusVerified = false
            return
        }
        guard now.isFinite, deadline.isFinite, now <= deadline, samples < maxSamples else {
            status = .expired
            // No fresh observation inside the budget.
            verifiedWindows = []
            focusVerified = false
            return
        }
        samples += 1
        let current = matches.intersection(expected)
        verifiedWindows = current.intersection(previousMatches)
        focusVerified = previousFocus && focusMatches
        previousMatches = current
        previousFocus = focusMatches
        if verifiedWindows == expected && focusVerified { status = .verified }
        else if samples == maxSamples || now == deadline { status = .expired }
    }
}

// Recovery route is explicit. The diagnostic route is intentionally one-shot:
// it never invokes AXAddToStage and never attempts a strip-reveal retry.
enum RecoveryStrategy: Equatable {
    case accessibilityFirst
    case dragDiagnostic

    var usesAXAddToStage: Bool { self == .accessibilityFirst }
    var allowsStripRevealRetry: Bool { self == .accessibilityFirst }
    var isOneShot: Bool { self == .dragDiagnostic }
}

// All decisions are pure and can be tested without macOS.
struct MergePolicy {
    static func stripTemporarilyUnavailable(previous: Snapshot, current: Snapshot) -> Bool {
        guard previous.space == current.space, current.groups.isEmpty,
              !previous.groups.isEmpty else { return false }
        let previousStrip = previous.groups.reduce(into: Set<WindowID>()) { $0.formUnion($1) }
        // An empty AX strip is ambiguous when any previously sidelined window
        // is still absent from the visible set. This includes stage replacement:
        // the previous on-stage window need not remain visible during the transition.
        return !previousStrip.isEmpty && !previousStrip.isSubset(of: current.visible)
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

// Pre-request empty-strip replacement: hold the original baseline only
// while the same destination and the original input authorization survive.
// Never used to repair a transaction that already issued a mutation.
struct EmptyStripTransitionHold {
    enum Decision: Equatable {
        case waiting, ready(Set<WindowID>), refused(String)
    }
    let previous: Snapshot
    let anchor: Snapshot
    let destinationIDs: Set<WindowID>
    let deadline: TimeInterval
    private(set) var lastVisible: Set<WindowID>
    private var gate: ForegroundGate
    private var stabilizer = Stabilizer()

    // Evidence only: never consulted by an authorization decision.
    // Expiry is checked before evaluating the current reading; retain the
    // last in-budget evaluation rather than treating a late sample as eligible.
    private(set) var lastEvaluatedAt: TimeInterval?
    private(set) var lastEvaluation = "notSampled"
    private(set) var lastAccounted: Set<WindowID> = []
    private(set) var lastMissing: Set<WindowID> = []
    var pinnedPID: Int32? { gate.pinnedPID }
    var stableSamples: Int { stabilizer.consecutiveSamples }

    static func needed(previous: Snapshot, current: Snapshot) -> Bool {
        previous.space == current.space && current.groups.isEmpty &&
            !previous.visible.subtracting(current.visible).isEmpty &&
            !current.visible.subtracting(previous.visible).isEmpty
    }

    // Reject incomplete/duplicate CG identities; never silently collapse rows.
    static func ownerMap(visible: Set<WindowID>, windows: [(WindowID, Int32)]) -> [WindowID: Int32]? {
        var result: [WindowID: Int32] = [:]
        for (id, pid) in windows {
            guard id != 0, pid > 0, visible.contains(id), result[id] == nil else { return nil }
            result[id] = pid
        }
        return Set(result.keys) == visible ? result : nil
    }

    static func initialOwnersMatch(previous: [WindowID: Int32], anchor: [WindowID: Int32]) -> Bool {
        anchor.allSatisfy { id, pid in previous[id].map { $0 == pid } ?? true }
    }

    static func remainingOwnersMatch(anchor: [WindowID: Int32], current: [WindowID: Int32]) -> Bool {
        current.allSatisfy { id, pid in anchor[id] == pid }
    }

    init(previous: Snapshot, anchor: Snapshot, owners: Set<Int32>,
         initialPID: Int32?, deadline: TimeInterval) {
        self.previous = previous
        self.anchor = anchor
        self.destinationIDs = anchor.visible.subtracting(previous.visible)
        self.lastVisible = anchor.visible
        self.deadline = deadline
        gate = ForegroundGate(owners: owners, initialPID: initialPID)
    }

    mutating func observe(current: Snapshot, now: TimeInterval, safe: Bool,
                          identitiesMatch: Bool, readingPID: Int32?, livePID: Int32?) -> Decision {
        guard safe else { return .refused("inputOrCancellation") }
        guard now.isFinite, deadline.isFinite, now < deadline else { return .refused("deadline") }
        lastEvaluatedAt = now
        lastEvaluation = "evaluating"
        lastAccounted = []
        lastMissing = previous.visible.subtracting(current.visible)
        // Freeze newly visible destination IDs. Only old source IDs still
        // visible in the first sample may disappear, never return. Any
        // destination loss, new arrival, Space or owner change still refuses.
        guard current.space == anchor.space, !destinationIDs.isEmpty,
              destinationIDs.isSubset(of: current.visible),
              current.visible.isSubset(of: lastVisible),
              identitiesMatch else {
            lastEvaluation = "destinationChanged"
            return .refused("destinationChanged")
        }
        gate.observe(readingPID)
        gate.observe(livePID)
        guard gate.state != .cancelled else {
            lastEvaluation = "foregroundChanged"
            return .refused("foregroundChanged")
        }
        let lost = previous.visible.subtracting(current.visible)
        if current.visible != lastVisible {
            stabilizer.reset()
            lastVisible = current.visible
        }
        var accounted = Set<WindowID>()
        var seen = Set<WindowID>()
        for group in current.groups {
            guard !group.isEmpty, group.isDisjoint(with: current.visible),
                  seen.isDisjoint(with: group) else {
                lastEvaluation = "ambiguousStrip"
                return .refused("ambiguousStrip")
            }
            seen.formUnion(group)
            if !group.isDisjoint(with: lost) {
                guard group.isSubset(of: lost) else {
                    lastEvaluation = "mixedSourceGroup"
                    return .refused("mixedSourceGroup")
                }
                accounted.formUnion(group)
            }
        }
        lastAccounted = accounted
        lastMissing = lost.subtracting(accounted)
        // For a mixed initial anchor, do not authorize while any original
        // source is still visible: its eventual role is not established.
        // Require full source displacement and two coherent snapshots.
        guard current.visible == destinationIDs,
              accounted == lost, let first = MergePolicy.candidates(previous: previous, current: current).first,
              let pid = gate.pinnedPID, readingPID == pid, livePID == pid else {
            // Preserve the existing short-circuit eligibility test above.
            // Record its first unmet prerequisite without advancing the gate.
            if current.visible != destinationIDs { lastEvaluation = "sourceStillVisible" }
            else if accounted != lost { lastEvaluation = "sourceNotAccounted" }
            else if MergePolicy.candidates(previous: previous, current: current).isEmpty {
                lastEvaluation = "noCandidate"
            } else { lastEvaluation = "foregroundNotPinnedAndMatching" }
            stabilizer.reset()
            return .waiting
        }
        let ready = stabilizer.ingest(current)
        lastEvaluation = ready ? "coherent" : "awaitingSecondCoherentSample"
        return ready ? .ready(first) : .waiting
    }
}

// Bound the time spent trusting a snapshot whose previously populated AX strip
// has temporarily vanished. Once the grace expires, allow a stable, no-mutation
// rebase; do not repeatedly restart the grace for the same baseline.
struct StripAvailabilityGuard {
    enum Decision: Equatable {
        case available
        case holdStarted
        case holding
        case expired
    }

    private enum State {
        case idle
        case holding(previous: Snapshot, startedAt: TimeInterval)
        case expired(previous: Snapshot)
    }

    let gracePeriod: TimeInterval
    private var state: State = .idle

    init(gracePeriod: TimeInterval = 3.0) {
        precondition(gracePeriod.isFinite && gracePeriod > 0)
        self.gracePeriod = gracePeriod
    }

    mutating func reset() { state = .idle }

    mutating func evaluate(previous: Snapshot, current: Snapshot,
                           now: TimeInterval) -> Decision {
        guard MergePolicy.stripTemporarilyUnavailable(previous: previous, current: current) else {
            state = .idle
            return .available
        }

        switch state {
        case .idle:
            state = .holding(previous: previous, startedAt: now)
            return .holdStarted
        case .holding(let heldPrevious, let startedAt) where heldPrevious == previous:
            guard now - startedAt < gracePeriod else {
                state = .expired(previous: previous)
                return .expired
            }
            return .holding
        case .expired(let heldPrevious) where heldPrevious == previous:
            return .available
        default:
            state = .holding(previous: previous, startedAt: now)
            return .holdStarted
        }
    }
}

// Stage membership can settle before NSWorkspace's foreground application.
// Accept the initial lagging PID only while waiting; never post a gesture
// until a known destination-stage owner becomes foreground. Once pinned, a
// change (including nil) is irreversible cancellation.
struct ForegroundGate {
    enum State: Equatable {
        case waiting, pinned(Int32), cancelled
    }

    let owners: Set<Int32>
    let initialPID: Int32?
    private(set) var state: State

    init(owners: Set<Int32>, initialPID: Int32?) {
        self.owners = owners
        self.initialPID = initialPID
        if owners.isEmpty { state = .cancelled }
        else if let pid = initialPID, owners.contains(pid) { state = .pinned(pid) }
        else { state = .waiting }
    }

    mutating func observe(_ pid: Int32?) {
        switch state {
        case .waiting:
            if let pid, owners.contains(pid) { state = .pinned(pid) }
            else if pid != nil && pid != initialPID { state = .cancelled }
        case .pinned(let expected):
            if pid != expected { state = .cancelled }
        case .cancelled: break
        }
    }

    var pinnedPID: Int32? {
        if case .pinned(let pid) = state { return pid }
        return nil
    }
}

// Allow a known old owner to lag behind membership, never an unrelated
// foreground. Require two fresh readings agreeing with live foreground.
struct AXDestinationWait {
    enum Status: Equatable {
        case waiting, ready(Int32), cancelled, expired
    }
    let deadline: TimeInterval
    private var gate: ForegroundGate
    private var streak = 0
    private(set) var status: Status = .waiting

    init(owners: Set<Int32>, previousOwners: Set<Int32>, initialPID: Int32?,
         deadline: TimeInterval) {
        self.deadline = deadline
        gate = ForegroundGate(owners: owners, initialPID: initialPID)
        if owners.isEmpty || !deadline.isFinite ||
            (initialPID.map { !owners.contains($0) && !previousOwners.contains($0) } ?? false) {
            status = .cancelled
        }
    }

    mutating func observe(now: TimeInterval, safe: Bool, snapshotMatches: Bool,
                          readingPID: Int32?, livePID: Int32?) {
        guard status == .waiting else { return }
        guard safe, snapshotMatches else { status = .cancelled; return }
        guard now.isFinite, now < deadline else { status = .expired; return }
        gate.observe(readingPID)
        gate.observe(livePID)
        guard gate.state != .cancelled else { status = .cancelled; return }
        guard let pid = gate.pinnedPID, readingPID == pid, livePID == pid else {
            streak = 0
            return
        }
        streak += 1
        if streak >= 2 { status = .ready(pid) }
    }
}

// Keep all mouse events in one synthetic drag associated with the same
// positive event number. Allocate a different number for the next gesture.
// The read/write adapter is shared by the real CGEvent path and policy tests.
struct DragEventNumberAssignment {
    let number: Int64
    let originalNumbers: [Int64]
    let readBackNumbers: [Int64]

    var isConsistent: Bool {
        !readBackNumbers.isEmpty && readBackNumbers.allSatisfy { $0 == number }
    }
}

struct DragEventNumberAllocator {
    private var next: Int64

    init(startingAt: Int64 = 1) {
        precondition((1...Int64(Int32.max)).contains(startingAt))
        next = startingAt
    }

    mutating func assign<Event>(to events: [Event], read: (Event) -> Int64,
                                write: (Event, Int64) -> Void) -> DragEventNumberAssignment? {
        guard !events.isEmpty else { return nil }
        let number = next
        next = number == Int64(Int32.max) ? 1 : number + 1
        let originals = events.map(read)
        for event in events { write(event, number) }
        return DragEventNumberAssignment(number: number, originalNumbers: originals,
                                         readBackNumbers: events.map(read))
    }
}

// Local submission telemetry only: the event object can be unchanged even
// when WindowServer accepts, rewrites, or discards the submitted event.
struct DragSubmissionTrace {
    struct Payload {
        let type: UInt32
        let x: Double
        let y: Double
    }

    struct Sample {
        let beforeUptime: TimeInterval
        let afterUptime: TimeInterval
        let beforeTimestamp: UInt64
        let afterTimestamp: UInt64
        let payload: Payload?
    }

    private(set) var samples: [Sample] = []

    init() { samples.reserveCapacity(14) }

    mutating func submit<Event>(_ event: Event, now: () -> TimeInterval,
                                timestamp: (Event) -> UInt64,
                                payload: ((Event) -> Payload)? = nil, post: (Event) -> Void) {
        let submittedPayload = payload?(event)
        let beforeTimestamp = timestamp(event)
        let beforeUptime = now()
        post(event)
        let afterUptime = now()
        samples.append(Sample(beforeUptime: beforeUptime, afterUptime: afterUptime,
                              beforeTimestamp: beforeTimestamp, afterTimestamp: timestamp(event),
                              payload: submittedPayload))
    }

    var callDurationsMs: [Double] {
        samples.map { ($0.afterUptime - $0.beforeUptime) * 1000 }
    }

    var interCallGapsMs: [Double] {
        zip(samples, samples.dropFirst()).map { ($1.beforeUptime - $0.afterUptime) * 1000 }
    }
}

// Validate the prepared objects before mutation admission. The endpoints
// must be exactly the already-verified hit/drop coordinates; intermediate
// coordinate normalization is limited to one point per axis. Distinct
// same-type receipt match regions must not overlap. No event posting here.
// A clean receipt belongs to one engine transaction only. The boundary is
// captured before observer teardown; do not substitute a later postedAt
// time or let a later transaction inherit earlier receipt evidence.
struct DragReceiptAuthorization {
    let transactionID: UUID
    let inputBoundary: TimeInterval

    func boundary(for transactionID: UUID?, postedAt: TimeInterval) -> TimeInterval? {
        guard transactionID == self.transactionID,
              inputBoundary.isFinite, inputBoundary >= 0,
              postedAt.isFinite, postedAt >= inputBoundary else { return nil }
        return inputBoundary
    }
}

enum PreparedDragPathPolicy {
    typealias Payload = DragSubmissionTrace.Payload

    static func separated(_ payloads: [Payload], tolerance: Double) -> Bool {
        guard tolerance.isFinite, tolerance >= 0, (2 * tolerance).isFinite,
              payloads.allSatisfy({ $0.x.isFinite && $0.y.isFinite }) else { return false }
        for i in payloads.indices {
            for j in payloads.indices where j > i && payloads[i].type == payloads[j].type {
                let dx = abs(payloads[i].x - payloads[j].x)
                let dy = abs(payloads[i].y - payloads[j].y)
                guard dx.isFinite, dy.isFinite,
                      dx > 2 * tolerance || dy > 2 * tolerance else { return false }
            }
        }
        return true
    }

    static func admits(planned: [Payload], actual: [Payload]) -> Bool {
        let expected = [UInt32(1)] + Array(repeating: UInt32(6), count: 12) + [UInt32(2)]
        guard planned.map(\.type) == expected, actual.map(\.type) == expected,
              separated(planned, tolerance: 2), separated(actual, tolerance: 2),
              let first = planned.first, let last = planned.last,
              last.x - first.x >= 80 else { return false }
        for (index, pair) in zip(planned, actual).enumerated() {
            let tolerance: Double = index == 0 || index == 13 ? 0 : 1
            guard abs(pair.0.x - pair.1.x) <= tolerance,
                  abs(pair.0.y - pair.1.y) <= tolerance else { return false }
        }
        // The final drag and normal release must use the same endpoint.
        return planned[12].x == planned[13].x && planned[12].y == planned[13].y &&
            actual[12].x == actual[13].x && actual[12].y == actual[13].y
    }
}

// Bounded input-activity evidence. Retain full metadata only for tagged left-drag events;
// untagged mouse, keyboard and scroll activity contributes counters only.
struct DragReceiptTrace {
    struct Sample: Equatable {
        let type: UInt32
        let timestamp: UInt64
        let receivedAt: TimeInterval
        let number: Int64
        let x: Double
        let y: Double
        let flags: UInt64
        let clickState: Int64
        let sourcePID: Int64
        let targetPID: Int64
    }

    let tag: Int64
    let ownPID: Int64
    private(set) var samples: [Sample] = []
    private(set) var untaggedCount = 0
    private(set) var ownUntaggedCount = 0
    private(set) var overflow = 0
    private(set) var disabledCount = 0

    mutating func noteDisabled() { disabledCount += 1 }

    // Count non-left-mouse input activity without retaining key, scroll or pointer metadata.
    mutating func noteUnmatchedInput(sourcePID: Int64) {
        untaggedCount += 1
        if sourcePID == ownPID { ownUntaggedCount += 1 }
    }

    mutating func observe(tag observedTag: Int64, sourcePID: Int64, sample: () -> Sample) {
        guard observedTag == tag, sourcePID == ownPID else {
            noteUnmatchedInput(sourcePID: sourcePID)
            return
        }
        guard samples.count < 64 else { overflow += 1; return }
        samples.append(sample())
    }

    enum SequenceStatus: String {
        case complete, duplicateMouseUp, incomplete, malformed, disabled, overflow
    }

    var mouseUpCount: Int { samples.filter { $0.type == 2 }.count }
    var extraMouseUpCount: Int { max(0, mouseUpCount - 1) }
    var adjacentExactDuplicateCount: Int {
        zip(samples, samples.dropFirst()).filter { pair in
            pair.0.type == pair.1.type && pair.0.timestamp == pair.1.timestamp &&
            pair.0.number == pair.1.number && pair.0.x == pair.1.x && pair.0.y == pair.1.y &&
            pair.0.flags == pair.1.flags && pair.0.clickState == pair.1.clickState &&
            pair.0.sourcePID == pair.1.sourcePID && pair.0.targetPID == pair.1.targetPID
        }.count
    }

    var sequenceStatus: SequenceStatus {
        if disabledCount > 0 { return .disabled }
        if overflow > 0 { return .overflow }
        let expected = [UInt32(1)] + Array(repeating: UInt32(6), count: 12) + [UInt32(2)]
        let actual = samples.map(\.type)
        if actual == expected { return .complete }
        if actual == expected + [UInt32(2)] { return .duplicateMouseUp }
        if actual.count < expected.count || !actual.contains(1) || !actual.contains(2) {
            return .incomplete
        }
        return .malformed
    }

    var completeSequence: Bool { sequenceStatus == .complete }

    // A complete shape alone is insufficient: tag-matching samples can have
    // the wrong source PID, and unrelated input invalidates restoration.
    // This proves only the observed sequence, not continuity, target delivery,
    // group membership, effective registration or tap retirement.
    var authenticatedCompleteSequence: Bool {
        tag > 0 && ownPID > 0 && completeSequence && untaggedCount == 0 &&
            samples.allSatisfy { $0.sourcePID == ownPID }
    }

    // Correlate observed receipt order against actual local call boundaries.
    // A callback can run before post() returns; the lower bound is the start
    // of the call, not its return. Close no sooner than the bounded drain.
    // This is temporal consistency, not destination delivery or a proof that
    // repeated drag payloads correspond one-for-one to distinct submissions.
    func temporallyConsistent(with submission: DragSubmissionTrace,
                              drainDuration: TimeInterval, closedAt: TimeInterval) -> Bool {
        guard authenticatedCompleteSequence, submission.samples.count == samples.count,
              drainDuration.isFinite, drainDuration > 0, closedAt.isFinite,
              let last = submission.samples.last else { return false }
        let until = last.afterUptime + drainDuration
        guard until.isFinite, until > last.afterUptime, closedAt >= until else { return false }
        var previousPostEnd: TimeInterval = 0
        var previousReceipt: TimeInterval = 0
        for (attempt, receipt) in zip(submission.samples, samples) {
            guard attempt.beforeUptime.isFinite, attempt.afterUptime.isFinite,
                  attempt.beforeUptime >= previousPostEnd,
                  attempt.afterUptime >= attempt.beforeUptime,
                  receipt.receivedAt.isFinite, receipt.receivedAt >= previousReceipt,
                  receipt.receivedAt >= attempt.beforeUptime,
                  receipt.receivedAt < until else { return false }
            previousPostEnd = attempt.afterUptime
            previousReceipt = receipt.receivedAt
        }
        return true
    }

    // A count and ordered event types cannot distinguish repeated drag
    // receipts. Require each observed point to correspond to its own local
    // submitted point. Refuse overlapping same-type tolerance boxes, so a
    // single coordinate cannot satisfy two different intermediate attempts.
    // This does not establish event-number/timestamp preservation, target
    // delivery or native group membership.
    func spatiallyConsistent(with submission: DragSubmissionTrace, tolerance: Double) -> Bool {
        guard authenticatedCompleteSequence, submission.samples.count == samples.count,
              tolerance.isFinite, tolerance >= 0, (2 * tolerance).isFinite else { return false }
        let payloads = submission.samples.compactMap { $0.payload }
        guard payloads.count == samples.count else { return false }
        for (expected, received) in zip(payloads, samples) {
            guard expected.type == received.type,
                  expected.x.isFinite, expected.y.isFinite,
                  received.x.isFinite, received.y.isFinite,
                  abs(expected.x - received.x) <= tolerance,
                  abs(expected.y - received.y) <= tolerance else { return false }
        }
        return PreparedDragPathPolicy.separated(payloads, tolerance: tolerance)
    }

    var diagnostics: String {
        let gaps = zip(samples, samples.dropFirst()).map { ($1.receivedAt - $0.receivedAt) * 1000 }
        return "tag=\(tag) taggedCount=\(samples.count) untaggedCount=\(untaggedCount) " +
            "ownUntaggedCount=\(ownUntaggedCount) overflow=\(overflow) disabledCount=\(disabledCount) " +
            "sequenceStatus=\(sequenceStatus.rawValue) completeSequence=\(completeSequence) " +
            "authenticatedCompleteSequence=\(authenticatedCompleteSequence) " +
            "mouseUpCount=\(mouseUpCount) extraMouseUpCount=\(extraMouseUpCount) " +
            "adjacentExactDuplicateCount=\(adjacentExactDuplicateCount) receivedTypes=\(samples.map(\.type)) " +
            "receivedTimestampsNs=\(samples.map(\.timestamp)) receivedGapsMs=\(gaps) " +
            "receivedNumbers=\(samples.map(\.number)) receivedX=\(samples.map(\.x)) receivedY=\(samples.map(\.y)) " +
            "receivedFlags=\(samples.map(\.flags)) receivedClickStates=\(samples.map(\.clickState)) " +
            "receivedSourcePIDs=\(samples.map(\.sourcePID)) receivedTargetPIDs=\(samples.map(\.targetPID))"
    }
}

// One initial fallback gesture and, only after an unavailable thumbnail and a
// successful reveal event, one delayed retry. Cancellation is irreversible.
// A separate opt-in test interval; ordinary AX fallback timing is unchanged.
enum DiagnosticDragTiming {
    case standard, interruptionTest

    var delay: TimeInterval { self == .standard ? 2 : 8 }
    var deadline: TimeInterval { self == .standard ? 8 : 14 }
}

struct ShiftFallback {
    enum Attempt: String { case initial, afterReveal }
    private enum State {
        case initial(TimeInterval), initialTaken, retry(TimeInterval), done
    }
    private var state: State

    init(now: TimeInterval, initialDelay: TimeInterval = 2) {
        state = .initial(now + initialDelay)
    }

    var isPending: Bool {
        switch state {
        case .initial, .retry: return true
        case .initialTaken, .done: return false
        }
    }

    mutating func cancel() { state = .done }

    // A submitted drag gets a fresh observation window, not a new gesture.
    // In particular, a posted initial attempt must not arm a reveal retry.
    mutating func finishPostedDrag(now: TimeInterval) -> TimeInterval {
        cancel()
        return now + 4
    }

    mutating func take(now: TimeInterval, deadline: TimeInterval) -> Attempt? {
        guard now < deadline else { cancel(); return nil }
        switch state {
        case .initial(let due) where now >= due:
            state = .initialTaken
            return .initial
        case .retry(let due) where now >= due:
            state = .done
            return .afterReveal
        default:
            return nil
        }
    }

    mutating func scheduleAfterReveal(now: TimeInterval) {
        guard case .initialTaken = state else { return }
        // Let the strip animate and the synthetic mouse-move idle check settle.
        state = .retry(now + 1)
    }
}

// Stage membership is not pixel visibility. Keep the expected set fixed across
// partial restoration, and distinguish missing windows from unexpected arrivals.
struct MergeOutcome {
    let missing: Set<WindowID>
    let unexpected: Set<WindowID>
    let stillInStrip: Set<WindowID>
    let blockedGroups: Set<Set<WindowID>>

    init(expected: Set<WindowID>, current: Snapshot) {
        missing = expected.subtracting(current.visible)
        unexpected = current.visible.subtracting(expected)
        let absent = expected.subtracting(current.visible)
        stillInStrip = current.groups.reduce(into: Set<WindowID>()) {
            $0.formUnion($1.intersection(absent))
        }
        blockedGroups = current.groups.filter {
            !$0.isDisjoint(with: absent) && !$0.isSubset(of: absent)
        }
    }

    var verified: Bool { missing.isEmpty && unexpected.isEmpty }
}

// Require two consecutive identical readings; animations produce transient sets.
struct Stabilizer {
    private var last: Snapshot?
    private var count = 0
    var consecutiveSamples: Int { count }
    mutating func reset() { last = nil; count = 0 }
    mutating func ingest(_ value: Snapshot) -> Bool {
        if last == value { count += 1 } else { last = value; count = 1 }
        return count >= 2
    }
}

// A redaction-safe marker for WindowManagement's independent stage-change log.
struct StageManagerLogEvent: Equatable {
    let timestamp: String
    let processID: Int?
    let category: String?
    let payloadRedacted: Bool
}

enum StageManagerLogPolicy {
    static let marker = "Stage windows did change"

    static func parse(_ line: String) -> StageManagerLogEvent? {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["subsystem"] as? String == "com.apple.windowmanagement",
              let message = object["eventMessage"] as? String,
              message.contains(marker) else { return nil }
        let processID = ((object["processID"] as? NSNumber) ?? (object["processIdentifier"] as? NSNumber))?.intValue
        return StageManagerLogEvent(
            timestamp: object["timestamp"] as? String ?? "unknown",
            processID: processID,
            category: object["category"] as? String,
            payloadRedacted: message.contains("<private>")
        )
    }
}

// Bounded NDJSON framing. An oversized record is discarded through its newline,
// never parsed as a suffix of a different record. No raw payload is logged.
struct StageManagerLogFramer {
    static let maximumRecordBytes = 256 * 1024
    private var pending = Data()
    private var discarding = false
    let limit: Int

    init(limit: Int = Self.maximumRecordBytes) {
        precondition(limit > 0)
        self.limit = limit
    }

    mutating func append(_ chunk: Data) -> (lines: [Data], dropped: Int) {
        var lines: [Data] = []
        var dropped = 0
        for byte in chunk {
            if byte == 0x0A {
                if !discarding { lines.append(pending) }
                pending.removeAll(keepingCapacity: true)
                discarding = false
            } else if !discarding {
                if pending.count == limit {
                    pending.removeAll(keepingCapacity: true)
                    discarding = true
                    dropped += 1
                } else {
                    pending.append(byte)
                }
            }
        }
        return (lines, dropped)
    }
}
