import AppKit
import Foundation

final class WitnessView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) {}
    override func keyUp(with event: NSEvent) {}
}

final class WitnessDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var window: NSWindow!
    private var label: NSTextField!
    private var monitor: Any?
    private var count = 0
    private var log: FileHandle?
    private let limit = 128

    func applicationDidFinishLaunching(_ notification: Notification) {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/StageGuardInputWitness.log")
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            // Each explicit launch starts a new bounded witness record.
            try Data().write(to: url, options: .atomic)
            log = try FileHandle(forWritingTo: url)
        } catch {
            log = nil
        }
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1024, height: 768)
        let frame = NSRect(x: screen.midX - 300, y: screen.midY - 180, width: 600, height: 360)
        window = NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "StageGuard Input Witness"
        window.delegate = self
        let view = WitnessView(frame: NSRect(origin: .zero, size: frame.size))
        label = NSTextField(wrappingLabelWithString: log == nil
            ? "Log unavailable — do not run a trial."
            : "Input witness ready.\nActivate this window, then press Down during the protected wait.\nReceived: 0")
        label.font = .systemFont(ofSize: 19)
        label.alignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            label.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24)
        ])
        window.contentView = view
        // Local monitor sees only this app's own events; never reads key content.
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self, self.window.isKeyWindow,
                  event.windowNumber == self.window.windowNumber else { return event }
            self.record(event)
            return event
        }
        write("Witness ready pid=\(ProcessInfo.processInfo.processIdentifier) uptime=\(ProcessInfo.processInfo.systemUptime)")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func record(_ event: NSEvent) {
        guard count < limit else { return }
        let received = ProcessInfo.processInfo.systemUptime
        let kind: String
        switch event.type {
        case .keyDown: kind = "down"
        case .keyUp: kind = "up"
        case .flagsChanged: kind = "flags"
        default: return
        }
        count += 1
        let row = "Witness input seq=\(count) kind=\(kind) eventUptime=\(event.timestamp) receivedUptime=\(received)"
        write(row)
        label.stringValue = "Received: \(count) / \(limit)\nLast: \(kind)\nEvent uptime: \(String(format: "%.6f", event.timestamp))\nReceipt uptime: \(String(format: "%.6f", received))" +
            (log == nil ? "\nLog unavailable — do not run a trial." : "") +
            (count == limit ? "\nLimit reached — relaunch for another trial." : "")
    }

    private func write(_ row: String) {
        guard let log else { return }
        do { try log.write(contentsOf: Data((row + "\n").utf8)) }
        catch { self.log = nil }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) {
        if let monitor { NSEvent.removeMonitor(monitor) }
        try? log?.close()
    }
}

let app = NSApplication.shared
let delegate = WitnessDelegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
