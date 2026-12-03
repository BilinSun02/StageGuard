import AppKit
import CoreGraphics
import Darwin

// Deliberately reproduce the exact unqualified name collision from 15ay.
// All CGEvents are constructed locally and never posted or dispatched.
private let tag: Int64 = 0x1234567812345678
private enum ExpectedIdentity {
    static let eventTag: Int64 = 0x1234567812345678
    static let pid = Int64(getpid())
}
private final class FixtureView: NSView {
    func compare(_ cg: CGEvent) -> Bool {
        let sourceOK = cg.getIntegerValueField(.eventSourceUnixProcessID) == ExpectedIdentity.pid
        let legacyTagOK = cg.getIntegerValueField(.eventSourceUserData) == tag
        let inheritedTagOK = cg.getIntegerValueField(.eventSourceUserData) == self.tag
        let explicitTagOK = cg.getIntegerValueField(.eventSourceUserData) == ExpectedIdentity.eventTag
        let bindsInherited = tag == self.tag
        print("15BA SHADOW unqualified=\(tag) inherited=\(self.tag) expectedPositive=\(ExpectedIdentity.eventTag > 0) bindsInherited=\(bindsInherited) legacyTagOK=\(legacyTagOK) inheritedTagOK=\(inheritedTagOK) explicitTagOK=\(explicitTagOK) sourceOK=\(sourceOK)")
        return bindsInherited && self.tag == -1 && !legacyTagOK &&
            !inheritedTagOK && explicitTagOK && sourceOK
    }
}
guard let source = CGEventSource(stateID: .privateState),
      let event = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown,
                          mouseCursorPosition: CGPoint(x: 100, y: 100), mouseButton: .left) else {
    print("15BA BLOCKED event construction")
    exit(2)
}
event.setIntegerValueField(.eventSourceUserData, value: tag)
let originalExact = event.getIntegerValueField(.eventSourceUserData) == tag
private let view = FixtureView(frame: .zero)
let pass = originalExact && view.compare(event)
print("15BA SHADOW RESULT confirmed=\(pass) originalExact=\(originalExact) noWindow=true noPosting=true noDispatch=true")
exit(pass ? 0 : 2)
