import AppKit
import Darwin
import Foundation

// LaunchServices entry, separate bundle identifier. No default action.
let args = Array(CommandLine.arguments.dropFirst())
guard args.count == 5, args[0] == "--attempt",
      let clockPID = Int32(args[1]), let clockID = UInt32(args[2]),
      let chessPID = Int32(args[3]), let chessID = UInt32(args[4]),
      clockPID > 0, chessPID > 0, clockPID != chessPID,
      clockID > 0, chessID > 0, clockID != chessID else {
    exit(64)
}
let path = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("attempt.log").path
// Refuse reuse; one invocation per fresh experiment directory.
let fd = path.withCString { Darwin.open($0, O_WRONLY | O_CREAT | O_EXCL, mode_t(0o600)) }
guard fd >= 0 else { exit(73) }
let output = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
func log(_ message: String) {
    output.write(Data((message + "\n").utf8))
    output.synchronizeFile()
}
let app = NSApplication.shared
_ = app.setActivationPolicy(.prohibited)
log("DIRECT_BEGIN pid=\(ProcessInfo.processInfo.processIdentifier) clock=\(clockPID):\(clockID) chess=\(chessPID):\(chessID) delaySeconds=10")
DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
    DispatchQueue.global(qos: .userInitiated).async {
        let mac = MacStage()
        let submitted = mac.directExperiment(clockPID: clockPID, clockID: clockID,
                                              chessPID: chessPID, chessID: chessID,
                                              log: log)
        log("DIRECT_END submitted=\(submitted) noFurtherAction=true")
        output.closeFile()
        exit(submitted ? 0 : 1)
    }
}
app.run()
