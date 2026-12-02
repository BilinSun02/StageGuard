import Foundation
import CryptoKit

// Test-only V2 request-origin and response binding. Ephemeral keys simulate
// distinct enrollment roles; no human, hardware, transport or production IPC.
struct TargetBoundApproval {
    let targetKey: P256.Signing.PublicKey
    let approvalKey: P256.Signing.PublicKey
    static let modes: Set<String> = ["preserve", "preserveWithShiftClick", "preserveWithDrag",
        "preserveWithStripEvidence", "dragDiagnostic", "dragInterruptionTest", "dragWitnessOnly"]
    static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }
    var targetID: String { Self.hex(SHA256.hash(data: targetKey.x963Representation)) }
    var approvalID: String { Self.hex(SHA256.hash(data: approvalKey.x963Representation)) }
    func canonical(_ request: RecoverySessionPolicy.Request) -> Data? {
        guard request.pid > 0, request.revision.utf8.count == 40,
              request.revision.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }),
              Self.modes.contains(request.mode) else { return nil }
        return Data(("STAGEGUARD-RECOVERY-REQUEST-V2\n" +
            "target=\(targetID)\napprover=\(approvalID)\n" +
            "instance=\(request.instance.uuidString.lowercased())\npid=\(request.pid)\n" +
            "revision=\(request.revision)\ngeneration=\(request.generation)\nmode=\(request.mode)\n" +
            "request=\(request.id.uuidString.lowercased())\nmax-session-seconds=300\n").utf8)
    }
    // Signer-side strict parse of untrusted request bytes; display only the
    // resulting typed fields, never arbitrary caller-supplied display text.
    func parse(_ bytes: Data) -> RecoverySessionPolicy.Request? {
        guard bytes.count <= 1024, let text = String(data: bytes, encoding: .ascii) else { return nil }
        let lines = text.components(separatedBy: "\n")
        guard lines.count == 11, lines[0] == "STAGEGUARD-RECOVERY-REQUEST-V2",
              lines[1] == "target=\(targetID)", lines[2] == "approver=\(approvalID)",
              lines[9] == "max-session-seconds=300", lines[10].isEmpty else { return nil }
        func value(_ index: Int, _ prefix: String) -> String? {
            guard lines[index].hasPrefix(prefix) else { return nil }
            return String(lines[index].dropFirst(prefix.count))
        }
        guard let instanceText = value(3, "instance="), let instance = UUID(uuidString: instanceText),
              let pidText = value(4, "pid="), let pid = Int32(pidText),
              let revision = value(5, "revision="),
              let generationText = value(6, "generation="), let generation = UInt64(generationText),
              let mode = value(7, "mode="), let idText = value(8, "request="), let id = UUID(uuidString: idText)
        else { return nil }
        let request = RecoverySessionPolicy.Request(instance: instance, pid: pid, revision: revision,
            generation: generation, mode: mode, id: id)
        return canonical(request) == bytes ? request : nil
    }
    func authenticatedRequest(_ bytes: Data, signature: Data) -> RecoverySessionPolicy.Request? {
        guard let request = parse(bytes), signature.count == 64,
              let sig = try? P256.Signing.ECDSASignature(rawRepresentation: signature),
              targetKey.isValidSignature(sig, for: bytes) else { return nil }
        return request
    }
    func approvalMessage(_ request: RecoverySessionPolicy.Request) -> Data? {
        guard let bytes = canonical(request) else { return nil }
        return Data(("STAGEGUARD-RECOVERY-APPROVAL-V2\nrequest-sha256=\(Self.hex(SHA256.hash(data: bytes)))\n" +
            "decision=approve\n").utf8)
    }
    func verifies(_ signature: Data, request: RecoverySessionPolicy.Request) -> Bool {
        guard signature.count == 64, let message = approvalMessage(request),
              let sig = try? P256.Signing.ECDSASignature(rawRepresentation: signature) else { return false }
        return approvalKey.isValidSignature(sig, for: message)
    }
}
func check(_ ok: @autoclosure () -> Bool, _ label: String) {
    guard ok() else { print("FAIL: \(label)"); exit(2) }
    print("PASS: \(label)")
}
let target = P256.Signing.PrivateKey()
let approver = P256.Signing.PrivateKey()
let other = P256.Signing.PrivateKey()
let pair = TargetBoundApproval(targetKey: target.publicKey, approvalKey: approver.publicKey)
let otherTarget = TargetBoundApproval(targetKey: other.publicKey, approvalKey: approver.publicKey)
let otherApprover = TargetBoundApproval(targetKey: target.publicKey, approvalKey: other.publicKey)
let revision = "095a5bb7bd6fe6cb649544e502012de613ee79de"
let policy = RecoverySessionPolicy(pid: 42, revision: revision, generation: 7, modes: ["preserve", "preserveWithDrag"])
let request = policy.beginApprovalChallenge(mode: "preserve", generation: 7)!
let bytes = pair.canonical(request)!
let requestSig = try target.signature(for: bytes).rawRepresentation
check(pair.parse(bytes) == request, "canonical typed round trip")
check(pair.authenticatedRequest(bytes, signature: requestSig) == request, "authenticate enrolled target")
check(otherTarget.authenticatedRequest(bytes, signature: requestSig) == nil, "reject alternate target enrollment")
check(otherApprover.authenticatedRequest(bytes, signature: requestSig) == nil, "reject alternate approver enrollment")
let forged = try other.signature(for: bytes).rawRepresentation
check(pair.authenticatedRequest(bytes, signature: forged) == nil, "reject forged target signature")
let text = String(decoding: bytes, as: UTF8.self)
for bad in [text.replacingOccurrences(of: "pid=42", with: "pid=042"),
            text.replacingOccurrences(of: "generation=7", with: "generation=+7"),
            text.replacingOccurrences(of: "mode=preserve", with: "mode=preserve\nmode=preserve"),
            text.replacingOccurrences(of: "\n", with: "\r\n"),
            text + "\n", String(text.dropLast()),
            text.replacingOccurrences(of: "max-session-seconds=300", with: "max-session-seconds=301")] {
    let signedBad = try target.signature(for: Data(bad.utf8)).rawRepresentation
    check(pair.authenticatedRequest(Data(bad.utf8), signature: signedBad) == nil, "reject signed noncanonical request")
}
let changed = text.replacingOccurrences(of: "mode=preserve", with: "mode=preserveWithDrag")
check(pair.authenticatedRequest(Data(changed.utf8), signature: requestSig) == nil, "reject in-transit mode change")
let approval = try approver.signature(for: pair.approvalMessage(request)!).rawRepresentation
check(pair.verifies(approval, request: request), "approval verifies for exact target and request")
check(!otherTarget.verifies(approval, request: request), "approval not transferable to different target")
check(!otherApprover.verifies(approval, request: request), "approval not transferable to different approver")
check(!pair.verifies(requestSig, request: request), "request signature is not approval")
check(policy.activate(request, lifetime: 300) == .refused, "signature alone does not activate policy")
check(policy.completeApprovalChallenge(request, authenticated: pair.verifies(approval, request: request)), "consume verified response")
check(policy.activate(request, lifetime: 300) == .committed(8), "bounded policy commit")
policy.cancel()
let next = policy.beginApprovalChallenge(mode: "preserve", generation: policy.controlState().generation)!
check(!pair.verifies(approval, request: next), "replay against new request rejected")
check(!policy.completeApprovalChallenge(next, authenticated: pair.verifies(approval, request: next)), "invalid response denied by policy")
check(policy.controlState().activeSession == nil && !policy.controlState().approvalPending, "no residual authority")
print("TARGET PROTOTYPE PASS: test keys only; no device enrollment, physical authentication or native recovery")
