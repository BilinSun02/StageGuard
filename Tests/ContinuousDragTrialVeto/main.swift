import Foundation

typealias S = ContinuousDragSubmission
typealias P = ContinuousDragObservationPolicy
var failures = 0
func check(_ name: String, _ passed: Bool) {
    print((passed ? "PASS" : "FAIL") + " 15ay veto " + name)
    if !passed { failures += 1 }
}

let basic = ContinuousDragTrialVeto()
check("initially permits", basic.permitsSubmission && basic.reason == nil)
let first = basic.refuse("first")
let second = basic.refuse("second")
check("first refusal irreversible", !first && !second && !basic.permitsSubmission && basic.reason == "first")

func trial(failPace: Int?, refuseBeforeDown: Bool = false) -> Bool {
    let veto = ContinuousDragTrialVeto()
    var paceCount = 0
    var attempts: [P.Mouse] = []
    var records: [P.Mouse] = []
    var cancels = 0
    var finishes = 0
    var observations = 0
    var healthyNow = true
    if refuseBeforeDown { _ = veto.refuse("initial") }
    func admit() -> Bool { veto.permitsSubmission && healthyNow }
    let result = S.run(prepared: true, admit: admit, begin: admit,
        admitDrag: admit, admitRelease: admit,
        record: { kind in
            guard admit() else { return false }
            records.append(kind)
            return true
        }, submit: { attempts.append($0) }, pace: {
            paceCount += 1
            if paceCount == failPace {
                healthyNow = false
                _ = veto.refuse("pace")
                healthyNow = true // Simulate transient recovery before next gate.
            }
        }, finish: { finishes += 1; return admit() },
        cancel: { cancels += 1 })
    let attemptedBeforeObservation = attempts
    let observed = veto.observeAfterRelease(result) { observations += 1 }
    guard attempts == attemptedBeforeObservation, attempts == result.attempted else { return false }
    if refuseBeforeDown {
        return result.result == .refused && attempts.isEmpty && records.isEmpty &&
            !observed && observations == 0 && cancels == 1 && finishes == 0 &&
            !veto.permitsSubmission && veto.reason == "initial"
    }
    if let failPace {
        return result.result == .interrupted &&
            attempts == [.down] + Array(repeating: .drag, count: failPace - 1) + [.up] &&
            records == Array(attempts.dropLast()) && paceCount == failPace &&
            observed && observations == 1 && cancels == 1 && finishes == 0 &&
            !veto.permitsSubmission && veto.reason == "pace"
    }
    return result.result == .submitted && attempts == P.sequence && records == P.sequence &&
        observed && observations == 1 && cancels == 0 && finishes == 1 &&
        veto.permitsSubmission && veto.reason == nil
}

check("no veto exact sequence", trial(failPace: nil))
check("refused before down no release or observation", trial(failPace: nil, refuseBeforeDown: true))
for pace in 1...12 {
    check("transient pace refusal \(pace) stays latched with one release", trial(failPace: pace))
}
exit(failures == 0 ? 0 : 1)
