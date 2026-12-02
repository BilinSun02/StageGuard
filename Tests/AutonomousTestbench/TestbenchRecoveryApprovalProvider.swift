import Foundation

// Dedicated disposable-guest build only. This is explicit agent-authorized
// testbench activation, NOT authentication of a human or an OS grant.
// This file is never included by the ordinary build.sh.
final class TestbenchRecoveryApprovalProvider {
    private let policy: RecoverySessionPolicy
    init(policy: RecoverySessionPolicy) { self.policy = policy }

    func begin(mode: String, generation: UInt64, completion: @escaping (RecoverySessionPolicy.Request?) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let request = policy.beginApprovalChallenge(mode: mode, generation: generation) else {
            completion(nil)
            return
        }
        // The existing policy's boolean denotes accepted authority here.
        // The selected testbench build and explicit menu action supply that
        // authority; no OS/human authentication callback is simulated.
        let accepted = policy.completeApprovalChallenge(request, authenticated: true)
        completion(accepted ? request : nil)
    }

    // Completion is synchronous; no provider callback remains pending.
    // Engine cancellation/generation fences still revoke grants/sessions.
    func cancel() {
        dispatchPrecondition(condition: .onQueue(.main))
    }
}
