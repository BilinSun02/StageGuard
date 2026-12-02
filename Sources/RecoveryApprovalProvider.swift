import Foundation
import LocalAuthentication

// Candidate production adapter. All entry points and mutable state are
// main-queue confined. Engine fences issuance and activation by selection.
// No password, watch, GUI-click or IPC fallback is permitted.
final class RecoveryApprovalProvider {
    private struct Pending {
        let request: RecoverySessionPolicy.Request
        let context: LAContext
        let completion: (RecoverySessionPolicy.Request?) -> Void
    }
    private let policy: RecoverySessionPolicy
    private var pending: Pending?

    init(policy: RecoverySessionPolicy) {
        self.policy = policy
    }

    func begin(mode: String, generation: UInt64, completion: @escaping (RecoverySessionPolicy.Request?) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard pending == nil else { completion(nil); return }
        let context = LAContext()
        context.localizedFallbackTitle = ""
        context.localizedCancelTitle = "Cancel recovery"
        context.touchIDAuthenticationAllowableReuseDuration = 0
        let authentication = LAPolicy.deviceOwnerAuthenticationWithBiometrics
        var error: NSError?
        guard context.canEvaluatePolicy(authentication, error: &error),
              let request = policy.beginApprovalChallenge(mode: mode, generation: generation) else {
            context.invalidate()
            completion(nil)
            return
        }
        pending = Pending(request: request, context: context, completion: completion)
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            self?.finish(request, authenticated: false)
        }
        context.evaluatePolicy(authentication,
            localizedReason: "Approve StageGuard recovery mode: \(request.mode) (up to five minutes)") { [weak self] success, error in
                DispatchQueue.main.async {
                    self?.finish(request, authenticated: success && error == nil)
                }
        }
    }

    // Cancellation deliberately does not call a stale selection's completion.
    // Engine cancellation must also invalidate the generation independently.
    func cancel() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let current = pending else { return }
        pending = nil
        _ = policy.completeApprovalChallenge(current.request, authenticated: false)
        current.context.invalidate()
    }

    private func finish(_ request: RecoverySessionPolicy.Request, authenticated: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let current = pending, current.request == request else { return }
        pending = nil
        let approved = policy.completeApprovalChallenge(request, authenticated: authenticated)
        current.context.invalidate()
        current.completion(approved ? request : nil)
    }
}
