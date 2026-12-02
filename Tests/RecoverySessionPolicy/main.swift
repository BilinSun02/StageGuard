import Foundation

let instance = UUID()
var now: TimeInterval = 100
let policy = RecoverySessionPolicy(instance: instance, pid: 42, revision: "test",
    generation: 12, modes: ["preserve"], clock: { now })
func request(_ generation: UInt64, mode: String = "preserve", instance id: UUID = instance) -> RecoverySessionPolicy.Request {
    .init(instance: id, pid: 42, revision: "test", generation: generation, mode: mode, id: UUID())
}
let first = request(12)
precondition(policy.activate(first, lifetime: 10) == .refused)
precondition(policy.approve(first, lifetime: 5))
policy.pause()
precondition(policy.activate(first, lifetime: 10) == .refused)
let second = request(13)
precondition(policy.approve(second, lifetime: 5))
precondition(policy.activate(second, lifetime: 10) == .committed(14))
precondition(policy.activate(second, lifetime: 10) == .historical(14))
let token = policy.admit(generation: 14, requiresCleanup: true)!
policy.pause()
precondition(policy.snapshot().draining)
precondition(policy.admit(generation: 14) == nil)
precondition(!policy.complete(token))
precondition(policy.complete(token, cleanupSubmitted: true))
precondition(!policy.snapshot().draining)
let third = request(15)
precondition(policy.approve(third, lifetime: 5))
now += 5
precondition(policy.activate(third, lifetime: 10) == .refused)
let fourth = request(15)
precondition(policy.approve(fourth, lifetime: 5))
precondition(policy.activate(fourth, lifetime: 10) == .committed(16))
now += 10
precondition(policy.admit(generation: 16) == nil)
precondition(!policy.snapshot().active)
precondition(!policy.approve(request(17, instance: UUID()), lifetime: 5))
precondition(!policy.approve(request(17, mode: "unknown"), lifetime: 5))
print("PASS: recovery session policy sequential regression")
