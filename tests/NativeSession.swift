// An interactive integration test. All test state lives in a temporary directory.
// It uses the caller's existing macOS grants and a disposable text field.
import AppKit

@MainActor final class TestSession: NSObject, NSApplicationDelegate {
    let dir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    var host: Host!
    var window: NSWindow!
    var field: NSTextField!
    var button: NSButton!
    var clicks = 0
    var submitted = false
    var pairedOnce = false
    var deadline = Date().addingTimeInterval(70)
    func report(_ name: String, _ value: [String: Any]) {
        let data = try! JSONSerialization.data(withJSONObject: value)
        try! data.write(to: dir.appendingPathComponent(name + ".json"), options: .atomic)
    }
    func applicationDidFinishLaunching(_ note: Notification) {
        guard CGPreflightScreenCaptureAccess(), CGPreflightPostEventAccess(), consoleAvailable() else {
            report("error", ["message":"Existing desktop capture and input permissions are required for this integration test."]); NSApp.terminate(nil); return
        }
        window = NSWindow(contentRect: NSRect(x: 0,y: 0,width: 440,height: 160), styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "DeskLink local integration test"
        window.backgroundColor = NSColor(srgbRed: 0.12, green: 0.64, blue: 0.70, alpha: 1)
        window.level = .floating
        window.center()
        field = NSTextField(frame: NSRect(x: 20,y: 90,width: 390,height: 32))
        field.placeholderString = "Temporary test field"
        field.target = self; field.action = #selector(entered)
        button = NSButton(title: "Check remote click", target: self, action: #selector(clicked))
        button.frame = NSRect(x: 20,y: 32,width: 185,height: 32)
        window.contentView!.addSubview(field); window.contentView!.addSubview(button)
        NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
        host = Host(directory: dir); host.allowControl = true
        host.displayID = window.screen!.displayID
        do { _ = try host.setupProfile() }
        catch { report("error", ["message":error.localizedDescription]); NSApp.terminate(nil); return }
        host.start()
        guard host.active else { report("error", ["message":host.message]); NSApp.terminate(nil); return }
        let screen = window.screen!.frame
        let relative = { (view: NSView) -> [Double] in
            let rect = self.window.convertToScreen(view.convert(view.bounds, to: nil))
            return [(rect.midX - screen.minX)/screen.width, (screen.maxY - rect.midY)/screen.height]
        }
        let sample = NSView(frame: NSRect(x: 380,y: 20,width: 20,height: 20))
        window.contentView!.addSubview(sample)
        report("ready", ["url":host.address, "code":host.code, "button":relative(button), "field":relative(field), "sample":relative(sample)])
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { _ in MainActor.assumeIsolated { self.check() } }
    }
    @objc func clicked() { clicks += 1; report("clicked", ["count":clicks]) }
    @objc func entered() { submitted = field.stringValue == "DeskLink 42"; report("entered", ["matched":submitted]) }
    func check() {
        if host.paired { pairedOnce = true }
        if !host.active || !window.isKeyWindow || Date() > deadline {
            let reason = host.message
            host.stop("Test finished")
            report("finished", ["reason":reason,"paired":pairedOnce,"clicked":clicks,"submitted":submitted])
            NSApp.terminate(nil)
        }
    }
}

@main struct Run {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = TestSession()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
