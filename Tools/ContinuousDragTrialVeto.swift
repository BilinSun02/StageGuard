// Diagnostic-local one-way submission veto. No native event operations.
final class ContinuousDragTrialVeto {
    private(set) var reason: String?
    var permitsSubmission: Bool { reason == nil }

    @discardableResult
    func refuse(_ reason: String) -> Bool {
        if self.reason == nil { self.reason = reason }
        return false
    }

    // Observation cannot clear a refusal or authorize any additional posting.
    // Caller supplies only a bounded observation closure, never a submitter.
    @discardableResult
    func observeAfterRelease(_ result: ContinuousDragSubmission.Report,
                             observe: () -> Void) -> Bool {
        guard result.releaseAttempted else { return false }
        observe()
        return true
    }
}
