import Foundation

// Experimental submission orchestration only. No Core Graphics, posting,
// permission, mutation authorization or recovery integration here.
// Owner supplies prepared events, synchronous admission and submission calls.
// A return from submit is an attempt, not delivery or confirmed release.
struct ContinuousDragSubmission {
    typealias P = ContinuousDragObservationPolicy
    enum Result: Equatable { case refused, interrupted, submitted }
    struct Report: Equatable {
        let result: Result
        let attempted: [P.Mouse]
        var releaseAttempted: Bool { attempted.last == .up }
    }

    // The whole native sequence (including release) must be allocated before
    // entry. Caller verifies its identity, target and valid scope.
    // Once down is attempted, exactly one up attempt is mandatory, even when
    // evidence is rejected, cancellation occurs, or admission expires.
    static func run(prepared: Bool, admit: () -> Bool,
                    begin: () -> Bool, admitDrag: () -> Bool,
                    admitRelease: (() -> Bool)? = nil,
                    record: (P.Mouse) -> Bool,
                    submit: (P.Mouse) -> Void,
                    pace: () -> Void, finish: () -> Bool,
                    cancel: () -> Void) -> Report {
        var attempted: [P.Mouse] = []
        guard prepared, admit(), begin(), record(.down) else {
            cancel()
            return Report(result: .refused, attempted: attempted)
        }
        func attempt(_ kind: P.Mouse) {
            attempted.append(kind)
            submit(kind)
        }
        attempt(.down)
        var complete = true
        // Do not delay mandatory release for observation or further admission.
        for _ in 0..<12 {
            pace()
            guard admitDrag(), record(.drag) else {
                complete = false
                break
            }
            attempt(.drag)
        }
        if complete {
            // Release admission must not wait for the last drag receipt.
            // Legacy callers keep their original gate unless explicitly separated.
            complete = (admitRelease?() ?? admitDrag()) && record(.up)
        }
        // Bypass evidence/admission refusal only for the prepared release.
        // Release precedes cancellation/reporting callbacks.
        attempt(.up)
        if !complete { cancel() }
        if complete && finish() {
            return Report(result: .submitted, attempted: attempted)
        }
        if complete { cancel() }
        return Report(result: .interrupted, attempted: attempted)
    }
}
