import Foundation
import CryptoKit

// Test-only text framing. It carries no keys, passwords, or mutable authority.
// Parsing a request never approves it; signing is outside the transport.
struct ApprovalTransport {
    let binding: TargetBoundApproval
    static let maxFrame = 1600
    static func encode(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    static func decode(_ text: String, limit: Int) -> Data? {
        guard !text.isEmpty, text.utf8.count <= ((limit + 2) / 3) * 4,
              text.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0) ||
                  (48...57).contains($0) || $0 == 45 || $0 == 95 }),
              text.utf8.count % 4 != 1 else { return nil }
        var standard = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        standard += String(repeating: "=", count: (4 - standard.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: standard), data.count <= limit, encode(data) == text else { return nil }
        return data
    }
    static func fields(_ frame: String, kind: String, payloadLimit: Int) -> (Data, Data)? {
        guard frame.utf8.count <= maxFrame else { return nil }
        let fields = frame.components(separatedBy: ".")
        guard fields.count == 3, fields[0] == kind,
              let payload = decode(fields[1], limit: payloadLimit),
              let signature = decode(fields[2], limit: 64), signature.count == 64 else { return nil }
        return (payload, signature)
    }
    func requestFrame(_ request: RecoverySessionPolicy.Request, targetSignature: Data) -> String? {
        guard let bytes = binding.canonical(request),
              binding.authenticatedRequest(bytes, signature: targetSignature) == request else { return nil }
        return "sgreq2.\(Self.encode(bytes)).\(Self.encode(targetSignature))"
    }
    func authenticatedRequest(_ frame: String) -> RecoverySessionPolicy.Request? {
        guard let (bytes, sig) = Self.fields(frame, kind: "sgreq2", payloadLimit: 1024) else { return nil }
        return binding.authenticatedRequest(bytes, signature: sig)
    }
    func responseFrame(_ request: RecoverySessionPolicy.Request, approvalSignature: Data) -> String? {
        guard let bytes = binding.canonical(request), binding.verifies(approvalSignature, request: request) else { return nil }
        return "sgrsp2.\(Self.encode(Data(SHA256.hash(data: bytes)))).\(Self.encode(approvalSignature))"
    }
    // A frame that cannot be attributed to this live request is ignored.
    // A correctly correlated but invalid signature consumes the challenge.
    // This is not an authorization endpoint: the caller must retain expected
    // locally, apply selection fences, and perform the separate policy commit.
    func complete(_ frame: String, expected: RecoverySessionPolicy.Request, policy: RecoverySessionPolicy) -> Bool {
        guard let (hash, signature) = Self.fields(frame, kind: "sgrsp2", payloadLimit: 32),
              let bytes = binding.canonical(expected), hash == Data(SHA256.hash(data: bytes)) else { return false }
        return policy.completeApprovalChallenge(expected, authenticated: binding.verifies(signature, request: expected))
    }
}

func check(_ ok: @autoclosure () -> Bool, _ label: String) {
    guard ok() else { print("FAIL: \(label)"); exit(2) }
    print("PASS: \(label)")
}
final class TestClock {
    private let lock = NSLock()
    private var time: TimeInterval = 100
    func now() -> TimeInterval { lock.lock(); defer { lock.unlock() }; return time }
    func advance(_ seconds: TimeInterval) { lock.lock(); time += seconds; lock.unlock() }
}
let target = P256.Signing.PrivateKey()
let approver = P256.Signing.PrivateKey()
let outsider = P256.Signing.PrivateKey()
let binding = TargetBoundApproval(targetKey: target.publicKey, approvalKey: approver.publicKey)
let transport = ApprovalTransport(binding: binding)
let clock = TestClock()
let policy = RecoverySessionPolicy(pid: 42, revision: "095a5bb7bd6fe6cb649544e502012de613ee79de",
    generation: 7, modes: ["preserve"], clock: clock.now)
func issue() -> RecoverySessionPolicy.Request {
    policy.beginApprovalChallenge(mode: "preserve", generation: policy.controlState().generation)!
}
func frame(_ request: RecoverySessionPolicy.Request) throws -> String {
    let sig = try approver.signature(for: binding.approvalMessage(request)!).rawRepresentation
    return transport.responseFrame(request, approvalSignature: sig)!
}
let first = issue()
let requestBytes = binding.canonical(first)!
let sig = try target.signature(for: requestBytes).rawRepresentation
let requestFrame = transport.requestFrame(first, targetSignature: sig)!
check(transport.authenticatedRequest(requestFrame) == first, "request frame authenticates exact typed request")
check(requestFrame.utf8.count <= ApprovalTransport.maxFrame, "request frame bounded")
check(ApprovalTransport.decode("Zg", limit: 1) == Data([102]) && ApprovalTransport.decode("Zh", limit: 1) == nil,
      "canonical base64url rejects alternate trailing bits")
check(ApprovalTransport.decode("Zg=", limit: 1) == nil && ApprovalTransport.decode("Zg\n", limit: 1) == nil &&
      ApprovalTransport.decode("+w", limit: 1) == nil && ApprovalTransport.decode("/w", limit: 1) == nil,
      "reject padding whitespace and standard alphabet")
check(ApprovalTransport.decode("A", limit: 1) == nil && ApprovalTransport.decode("Zm9v", limit: 2) == nil,
      "reject impossible length and overlimit decode")
check(transport.authenticatedRequest(String(repeating: "a", count: 1601)) == nil, "reject oversized frame")
check(transport.authenticatedRequest(requestFrame + ".extra") == nil &&
      transport.authenticatedRequest(requestFrame + "\n") == nil, "reject trailing frame data")
check(transport.authenticatedRequest(requestFrame.replacingOccurrences(of: "sgreq2.", with: "sgrsp2.")) == nil,
      "reject wrong frame role")
check(transport.authenticatedRequest(requestFrame.replacingOccurrences(of: "sgreq2.", with: "sgreq3.")) == nil,
      "reject unsupported frame version")
let forged = try outsider.signature(for: requestBytes).rawRepresentation
check(transport.requestFrame(first, targetSignature: forged) == nil, "issuer refuses mismatched target signature")
let forgedFrame = "sgreq2.\(ApprovalTransport.encode(requestBytes)).\(ApprovalTransport.encode(forged))"
check(transport.authenticatedRequest(forgedFrame) == nil, "signer rejects forged target frame")
let changedBytes = Data(String(decoding: requestBytes, as: UTF8.self).replacingOccurrences(of: "pid=42", with: "pid=43").utf8)
check(transport.authenticatedRequest("sgreq2.\(ApprovalTransport.encode(changedBytes)).\(ApprovalTransport.encode(sig))") == nil,
      "signer rejects altered request")
let otherTransport = ApprovalTransport(binding: TargetBoundApproval(targetKey: target.publicKey, approvalKey: outsider.publicKey))
check(otherTransport.authenticatedRequest(requestFrame) == nil, "reject wrong pinned approver")
let reply = try frame(first)
check(!transport.complete(requestFrame, expected: first, policy: policy), "request frame not accepted as response")
check(policy.activate(first, lifetime: 300) == .refused, "transport receipt not activation")
let wrongHash = ApprovalTransport.encode(Data(repeating: 0, count: 32))
let replyParts = reply.components(separatedBy: ".")
check(!transport.complete("sgrsp2.\(wrongHash).\(replyParts[2])", expected: first, policy: policy),
      "unrelated correlation ignored")
check(!transport.complete(reply + "\n", expected: first, policy: policy), "malformed response ignored")
check(transport.complete(reply, expected: first, policy: policy), "exact live reply verified and consumed")
check(!transport.complete(reply, expected: first, policy: policy), "duplicate reply rejected")
check(policy.activate(first, lifetime: 300) == .committed(8), "separate bounded policy commit")
policy.cancel()
let second = issue()
check(!transport.complete(reply, expected: second, policy: policy), "previous reply cannot consume new challenge")
let secondBytes = binding.canonical(second)!
let wrongSig = try outsider.signature(for: binding.approvalMessage(second)!).rawRepresentation
let invalid = "sgrsp2.\(ApprovalTransport.encode(Data(SHA256.hash(data: secondBytes)))).\(ApprovalTransport.encode(wrongSig))"
check(!transport.complete(invalid, expected: second, policy: policy), "correlated invalid signature denied")
let secondReply = try frame(second)
check(!transport.complete(secondReply, expected: second, policy: policy), "invalid correlated response consumed challenge")
let cancelled = issue()
let cancelledReply = try frame(cancelled)
policy.cancel()
check(!transport.complete(cancelledReply, expected: cancelled, policy: policy), "Pause invalidates response")
let expired = issue()
let expiredReply = try frame(expired)
clock.advance(30)
check(!transport.complete(expiredReply, expected: expired, policy: policy), "challenge expiry rejects response")
check(policy.controlState().activeSession == nil && !policy.controlState().approvalPending, "no residual authority")
print("TRANSPORT PROTOTYPE PASS: public framing and policy only; no device, enrollment, human approval or app launch")
