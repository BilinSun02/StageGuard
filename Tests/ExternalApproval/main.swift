import Foundation
import CryptoKit

// Research prototype, compiled only as a standalone test. Not a production
// provider, signer, enrollment mechanism or IPC endpoint.
struct ExternalApprovalVerifier {
    private let key: P256.Signing.PublicKey
    let keyID: String
    static let modes: Set<String> = ["preserve", "preserveWithShiftClick", "preserveWithDrag",
        "preserveWithStripEvidence", "dragDiagnostic", "dragInterruptionTest", "dragWitnessOnly"]

    init?(enrolledPublicKey: Data) {
        guard enrolledPublicKey.count == 65, enrolledPublicKey.first == 4,
              let parsed = try? P256.Signing.PublicKey(x963Representation: enrolledPublicKey),
              parsed.x963Representation == enrolledPublicKey else { return nil }
        key = parsed
        keyID = SHA256.hash(data: enrolledPublicKey).map { String(format: "%02x", $0) }.joined()
    }

    // Canonical ASCII, fixed field order, LF including the final LF. Only
    // locally minted Request values may be passed to complete(). The receiver
    // never parses caller-provided request fields or accepts a caller's key.
    func message(for request: RecoverySessionPolicy.Request) -> Data? {
        guard request.pid > 0, request.revision.utf8.count == 40,
              request.revision.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              Self.modes.contains(request.mode) else { return nil }
        return Data(("STAGEGUARD-RECOVERY-APPROVAL-V1\n" +
            "key=\(keyID)\ninstance=\(request.instance.uuidString.lowercased())\n" +
            "pid=\(request.pid)\nrevision=\(request.revision)\n" +
            "generation=\(request.generation)\nmode=\(request.mode)\n" +
            "request=\(request.id.uuidString.lowercased())\n" +
            "decision=approve\nmax-session-seconds=300\n").utf8)
    }

    func verifies(signature: Data, for request: RecoverySessionPolicy.Request) -> Bool {
        guard signature.count == 64,
              let message = message(for: request),
              let parsed = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }
        return key.isValidSignature(parsed, for: message)
    }

    // Cryptographic work takes place outside the policy lock; the policy
    // rechecks the live challenge, generation and deadline while consuming.
    // An invalid response for this expected request consumes the challenge.
    func complete(signature: Data, expected request: RecoverySessionPolicy.Request,
                  policy: RecoverySessionPolicy) -> Bool {
        policy.completeApprovalChallenge(request, authenticated: verifies(signature: signature, for: request))
    }
}

func check(_ condition: @autoclosure () -> Bool, _ label: String) {
    guard condition() else { print("FAIL: \(label)"); exit(2) }
    print("PASS: \(label)")
}

final class ProbeClock {
    private let lock = NSLock()
    private var time: TimeInterval = 100
    func now() -> TimeInterval { lock.lock(); defer { lock.unlock() }; return time }
    func advance(_ seconds: TimeInterval) { lock.lock(); time += seconds; lock.unlock() }
}

// Ephemeral test keys, never exported, persisted, enrolled or connected to
// StageGuard. Signature verification is not human-presence evidence.
let signer = P256.Signing.PrivateKey()
let otherSigner = P256.Signing.PrivateKey()
let verifier = ExternalApprovalVerifier(enrolledPublicKey: signer.publicKey.x963Representation)!
let otherVerifier = ExternalApprovalVerifier(enrolledPublicKey: otherSigner.publicKey.x963Representation)!
let revision = "095a5bb7bd6fe6cb649544e502012de613ee79de"
let instance = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
let id = UUID(uuidString: "00000000-0000-0000-0000-000000000002")!
let request = RecoverySessionPolicy.Request(instance: instance, pid: 42, revision: revision,
    generation: 7, mode: "preserve", id: id)
let expected = "STAGEGUARD-RECOVERY-APPROVAL-V1\nkey=\(verifier.keyID)\n" +
    "instance=00000000-0000-0000-0000-000000000001\npid=42\nrevision=\(revision)\n" +
    "generation=7\nmode=preserve\nrequest=00000000-0000-0000-0000-000000000002\n" +
    "decision=approve\nmax-session-seconds=300\n"
check(verifier.message(for: request) == Data(expected.utf8), "canonical approval message")
check(ExternalApprovalVerifier(enrolledPublicKey: Data()) == nil &&
      ExternalApprovalVerifier(enrolledPublicKey: Data(repeating: 0, count: 65)) == nil,
      "reject invalid enrolled public keys")
let signature = try signer.signature(for: verifier.message(for: request)!).rawRepresentation
check(verifier.verifies(signature: signature, for: request), "valid signature under expected key")
check(!otherVerifier.verifies(signature: signature, for: request), "reject substituted trust key")
check(!verifier.verifies(signature: Data(signature.dropLast()), for: request) &&
      !verifier.verifies(signature: signature + Data([0]), for: request) &&
      !verifier.verifies(signature: Data(repeating: 0, count: 64), for: request),
      "reject truncated, trailing and invalid signature bytes")
let variants = [
    RecoverySessionPolicy.Request(instance: UUID(), pid: 42, revision: revision, generation: 7, mode: "preserve", id: id),
    .init(instance: instance, pid: 43, revision: revision, generation: 7, mode: "preserve", id: id),
    .init(instance: instance, pid: 42, revision: String(repeating: "a", count: 40), generation: 7, mode: "preserve", id: id),
    .init(instance: instance, pid: 42, revision: revision, generation: 8, mode: "preserve", id: id),
    .init(instance: instance, pid: 42, revision: revision, generation: 7, mode: "preserveWithDrag", id: id),
    .init(instance: instance, pid: 42, revision: revision, generation: 7, mode: "preserve", id: UUID())
]
check(variants.allSatisfy { !verifier.verifies(signature: signature, for: $0) },
      "signature binds instance, PID, revision, generation, mode and request ID")
let invalid = RecoverySessionPolicy.Request(instance: instance, pid: 42, revision: revision,
    generation: 7, mode: "preserve\nmax-session-seconds=999", id: id)
check(verifier.message(for: invalid) == nil, "reject injected or unsupported mode")
for text in [expected.replacingOccurrences(of: "decision=approve", with: "decision=deny"),
             expected.replacingOccurrences(of: "max-session-seconds=300", with: "max-session-seconds=301"),
             expected.replacingOccurrences(of: "APPROVAL-V1", with: "APPROVAL-V2")] {
    let wrong = try signer.signature(for: Data(text.utf8)).rawRepresentation
    check(!verifier.verifies(signature: wrong, for: request), "reject changed decision, limit or domain")
}
let clock = ProbeClock()
let policy = RecoverySessionPolicy(instance: instance, pid: 42, revision: revision,
    generation: 7, modes: ["preserve", "preserveWithDrag"], clock: clock.now)
func issue() -> RecoverySessionPolicy.Request {
    policy.beginApprovalChallenge(mode: "preserve", generation: policy.controlState().generation)!
}
func sign(_ r: RecoverySessionPolicy.Request) throws -> Data {
    try signer.signature(for: verifier.message(for: r)!).rawRepresentation
}
let first = issue()
let firstSignature = try sign(first)
check(policy.activate(first, lifetime: 300) == .refused, "signature required before activation")
check(verifier.complete(signature: firstSignature, expected: first, policy: policy), "valid signature consumes live challenge")
check(!verifier.complete(signature: firstSignature, expected: first, policy: policy), "duplicate response cannot grant twice")
check(policy.activate(first, lifetime: 300) == .committed(8), "one bounded policy activation")
policy.cancel()
let second = issue()
check(!verifier.complete(signature: firstSignature, expected: second, policy: policy),
      "replay against new challenge denied")
let secondSignature = try sign(second)
check(!verifier.complete(signature: secondSignature, expected: second, policy: policy),
      "invalid response consumed the challenged request")
let cancelled = issue()
let cancelledSignature = try sign(cancelled)
policy.cancel()
check(!verifier.complete(signature: cancelledSignature, expected: cancelled, policy: policy),
      "valid signed response after Pause denied")
let expired = issue()
let expiredSignature = try sign(expired)
clock.advance(30)
check(!verifier.complete(signature: expiredSignature, expected: expired, policy: policy),
      "valid signed response at challenge expiry denied")
let late = issue()
let lateSignature = try sign(late)
check(verifier.complete(signature: lateSignature, expected: late, policy: policy),
      "valid response creates short unused grant")
clock.advance(5)
check(policy.activate(late, lifetime: 300) == .refused, "unused grant expires at five seconds")
check(policy.controlState().activeSession == nil && !policy.controlState().approvalPending,
      "no residual session or pending approval")
print("EXTERNAL PROTOTYPE PASS: signatures and policy lifecycle; no human authentication or native recovery tested")
