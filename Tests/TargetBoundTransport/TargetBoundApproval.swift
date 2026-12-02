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
