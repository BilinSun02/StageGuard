import Foundation

typealias R = ContinuousDragRegistration
let mask = ContinuousDragObservationPolicy.requiredMask
func row(_ id: UInt32, owner: Int32 = 9273, target: Int32 = 0, annotated: Bool = true,
         listen: Bool = true, mask: UInt64 = mask, enabled: Bool = true) -> R.Row {
    R.Row(id: id, owner: owner, target: target, annotated: annotated, listenOnly: listen,
          mask: mask, enabled: enabled)
}
let old = row(1)
let new = row(2)
let foreign = row(3, owner: 123)
var failures = 0
func check(_ name: String, _ condition: Bool) {
    print((condition ? "PASS" : "FAIL") + " 15m registration " + name)
    if !condition { failures += 1 }
}
check("new unique identity", R.identify(before: [old], after: [old,new], owner: 9273) == .identity(2))
check("foreign registration not confused", R.identify(before: [foreign], after: [foreign,new], owner: 9273) == .identity(2))
check("unavailable before", R.identify(before: nil, after: [new], owner: 9273) == .unavailable)
check("unavailable after", R.identify(before: [old], after: nil, owner: 9273) == .unavailable)
check("no added registration", R.identify(before: [old], after: [old], owner: 9273) == .ambiguous)
check("multiple added", R.identify(before: [], after: [old,new], owner: 9273) == .ambiguous)
check("duplicate global IDs", R.identify(before: [], after: [new,row(2,owner: 123)], owner: 9273) == .ambiguous)
check("prior registration disappeared", R.identify(before: [old], after: [new], owner: 9273) == .changed)
check("prior registration changed", R.identify(before: [old], after: [row(1,enabled:false),new], owner: 9273) == .changed)
check("old foreign ID reused", R.identify(before: [row(2,owner:123)], after: [new], owner: 9273) == .ambiguous)
check("incomplete mask", R.identify(before: [], after: [row(2,mask:mask & ~(UInt64(1)<<10))], owner: 9273) == .incompleteMask)
check("disabled registration", R.identify(before: [], after: [row(2,enabled:false)], owner: 9273) == .disabled)
check("extra mask allowed", R.verify(rows:[row(2,mask:mask | (UInt64(1)<<30))],id:2,owner:9273) == .identity(2))
check("missing id", R.verify(rows:[old],id:2,owner:9273) == .changed)
check("zero identity unavailable", R.identify(before: [], after: [row(0)], owner: 9273) == .unavailable)
check("zero identity cannot retire", !R.retirementObserved(rows: [], id: 0, portInvalidated: true, sourceRemoved: true))
check("mask lost at checkpoint", R.verify(rows: [row(2,mask:mask & ~(UInt64(1)<<10))], id:2,owner:9273) == .incompleteMask)
check("disabled at checkpoint", R.verify(rows: [row(2,enabled:false)], id:2,owner:9273) == .disabled)
check("duplicate retirement snapshot refused", !R.retirementObserved(rows:[old,old],id:2,portInvalidated:true,sourceRemoved:true))
check("owner changed", R.verify(rows:[row(2,owner:123)],id:2,owner:9273) == .changed)
check("wrong target", R.verify(rows:[row(2,target:123)],id:2,owner:9273) == .changed)
check("wrong tap point", R.verify(rows:[row(2,annotated:false)],id:2,owner:9273) == .changed)
check("wrong options", R.verify(rows:[row(2,listen:false)],id:2,owner:9273) == .changed)
check("retirement corroborated", R.retirementObserved(rows:[old],id:2,portInvalidated:true,sourceRemoved:true))
check("retirement still listed", !R.retirementObserved(rows:[new],id:2,portInvalidated:true,sourceRemoved:true))
check("retirement unknown enumeration", !R.retirementObserved(rows:nil,id:2,portInvalidated:true,sourceRemoved:true))
check("retirement lacks port invalidation", !R.retirementObserved(rows:[],id:2,portInvalidated:false,sourceRemoved:true))
check("retirement lacks source removal", !R.retirementObserved(rows:[],id:2,portInvalidated:true,sourceRemoved:false))
exit(failures == 0 ? 0 : 1)
