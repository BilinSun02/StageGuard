import Foundation

func s(_ visible: Set<WindowID>, _ groups: Set<Set<WindowID>> = [], space: UInt64 = 1) -> Snapshot {
    Snapshot(space: space, visible: visible, groups: groups)
}
func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    guard condition() else { fatalError("FAIL: \(name)") }
    print("PASS: \(name)")
}
let old = s([1, 2], [[9]])
let withStrip = s([1, 2], [[8], [9]])
let overlay = s([1, 2, 8])
let afterOverlay = s([8], [[1, 2], [9]])
check(MergePolicy.stripTemporarilyUnavailable(previous: withStrip, current: overlay), "empty strip with some thumbnail IDs on-screen preserves the baseline")
check(!MergePolicy.stripTemporarilyUnavailable(previous: withStrip, current: s([1, 2, 8, 9])), "empty strip can represent all groups merged")
check(!MergePolicy.stripTemporarilyUnavailable(previous: withStrip, current: s([1, 2, 8], space: 2)), "empty strip on another desktop resets the baseline")
check(MergePolicy.candidates(previous: withStrip, current: afterOverlay) == [[1, 2]], "switch after an overlay uses the original stage")
check(MergePolicy.candidates(previous: old, current: s([3], [[1, 2], [9]])) == [[1, 2]], "new window replaces old group")
check(MergePolicy.candidates(previous: old, current: s([1, 2, 3], [[9]])).isEmpty, "already additive")
check(MergePolicy.candidates(previous: old, current: s([3], [[1, 2, 9]])).isEmpty, "reject unrelated group member")
check(MergePolicy.candidates(previous: old, current: s([3], [[1, 2]], space: 2)).isEmpty, "reject different desktop")
check(MergePolicy.candidates(previous: old, current: s([1], [[2]])).isEmpty, "window disappears without incoming window")
check(MergePolicy.candidates(previous: old, current: s([], [[1, 2]])).isEmpty, "show desktop")
check(MergePolicy.candidates(previous: old, current: s([3], [])).isEmpty, "no matching AX group")
check(MergePolicy.next(remaining: [1, 2], anchor: [3], space: 1, current: s([1, 3], [[2]])) == [2], "continue only with remaining known group")
check(MergePolicy.next(remaining: [1, 2], anchor: [3], space: 1, current: s([4], [[1, 2]])) == nil, "abort if new stage disappears")
check(MergePolicy.next(remaining: [1, 2, 4], anchor: [1, 3], space: 1, current: s([3], [[2, 4]])) == nil, "abort if a restored window disappears")
check(MergePolicy.next(remaining: [1, 2, 4], anchor: [1, 3], space: 1, current: s([1, 3], [[2, 4, 9]])) == nil, "reject an unrelated window after partial recovery")
var stabilizer = Stabilizer()
check(!stabilizer.ingest(old), "first snapshot not stable")
check(stabilizer.ingest(old), "second snapshot stable")
check(!stabilizer.ingest(s([3])), "changed snapshot not stable")
stabilizer.reset()
check(!stabilizer.ingest(s([3])), "reset clears stability")
