import Foundation

typealias S = ContinuousDragSubmission
typealias P = ContinuousDragObservationPolicy
var failures = 0
func check(_ name: String, _ ok: Bool) {
    print((ok ? "PASS" : "FAIL") + " 15v submission " + name)
    if !ok { failures += 1 }
}
final class Fixture {
    var prepared = true
    var admit = true
    var begin = true
    var finish = true
    var rejectGate: Int?
    var rejectRecord: P.Mouse?
    var gateCalls = 0
    var records: [P.Mouse] = []
    var attempts: [P.Mouse] = []
    var order: [String] = []
    var cancels = 0
    var finishCalls = 0
    var paces = 0
    func run() -> S.Report {
        S.run(prepared: prepared, admit: { self.admit },
            begin: { self.begin }, admitDrag: {
                self.gateCalls += 1
                return self.rejectGate != self.gateCalls
            }, record: { kind in
                self.records.append(kind)
                return self.rejectRecord != kind
            }, submit: { kind in
                self.attempts.append(kind)
                self.order.append(kind == .up ? "up" : "event")
            }, pace: { self.paces += 1 },
            finish: {
                self.finishCalls += 1
                self.order.append("finish")
                return self.finish
            }, cancel: { self.cancels += 1; self.order.append("cancel") })
    }
}
let good = Fixture()
let success = good.run()
check("exact sequence attempted", success.result == .submitted &&
    success.attempted == P.sequence && good.records == P.sequence && good.attempts == P.sequence)
check("release before finish", good.order.suffix(2) == ["up", "finish"] && good.finishCalls == 1)
check("twelve pacing calls and thirteen post-down gates", good.paces == 12 && good.gateCalls == 13)
let unprepared = Fixture(); unprepared.prepared = false
check("unprepared no submission", unprepared.run().result == .refused && unprepared.attempts.isEmpty && unprepared.cancels == 1)
let refused = Fixture(); refused.admit = false
check("admission refusal no submission", refused.run().result == .refused && refused.attempts.isEmpty)
let begin = Fixture(); begin.begin = false
check("begin refusal no submission", begin.run().result == .refused && begin.attempts.isEmpty)
let down = Fixture(); down.rejectRecord = .down
check("down evidence refusal no submission", down.run().result == .refused && down.attempts.isEmpty)
for gate in 1...13 {
    let f = Fixture(); f.rejectGate = gate
    let result = f.run()
    check("gate refusal \(gate) still releases once", result.result == .interrupted &&
        result.attempted == [.down] + Array(repeating: .drag, count: gate-1) + [.up] &&
        f.attempts == result.attempted && f.cancels == 1 && f.finishCalls == 0 &&
        f.order.suffix(2) == ["cancel", "up"])
}
let drag = Fixture(); drag.rejectRecord = .drag
check("drag evidence refusal still releases", drag.run().attempted == [.down, .up] && drag.cancels == 1)
let up = Fixture(); up.rejectRecord = .up
let upResult = up.run()
check("up evidence refusal still releases", upResult.result == .interrupted &&
    upResult.attempted == P.sequence && up.cancels == 1 && up.finishCalls == 0)
let finish = Fixture(); finish.finish = false
let finishResult = finish.run()
check("finish refusal does not repost release", finishResult.result == .interrupted &&
    finishResult.attempted == P.sequence && finish.cancels == 1 &&
    finish.order.suffix(3) == ["up", "finish", "cancel"])
check("release attempt distinct from delivery", success.releaseAttempted && !unprepared.run().releaseAttempted)
exit(failures == 0 ? 0 : 1)
