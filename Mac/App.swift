import SwiftUI
import CoreImage.CIFilterBuiltins

struct LinkQR: View {
    let address: String
    var size: CGFloat = 112
    var body: some View {
        let filter = CIFilter.qrCodeGenerator()
        let _ = filter.message = Data(address.utf8)
        let _ = filter.correctionLevel = "M"
        if let output = filter.outputImage?.transformed(by: .init(scaleX: 8, y: 8)),
           let cg = CIContext().createCGImage(output, from: output.extent) {
            Image(decorative: cg, scale: 1).interpolation(.none).resizable()
                .frame(width: size, height: size).padding(8)
                .background(Color.white).clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(.separator))
                .accessibilityLabel("QR code")
        }
    }
}

struct StatusDot: View {
    let text: String
    let color: Color
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// One numbered line in a short list of steps.
struct Step: View {
    let number: Int
    let text: String
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(number)").font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
            Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
        }
    }
}

extension Host {
    var statusLine: String {
        if paired { return "iPhone connected" }
        if active { return captureReady ? "Waiting for your iPhone" : "Starting" }
        if choosingDisplay { return "Choosing a display" }
        return "Not sharing"
    }
    var statusColor: Color { paired ? .green : (active || choosingDisplay ? .orange : Color.secondary.opacity(0.5)) }
    var spacedCode: String { code.count == 8 ? String(code.prefix(4)) + " " + String(code.suffix(4)) : code }
}

struct SharingSection: View {
    @ObservedObject var host: Host
    @ObservedObject var guardPhone: WalkAway
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !host.active {
                Text("Show one display in Safari on your iPhone. Both devices need to be on the same Wi-Fi.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Toggle("Let the iPhone control this Mac", isOn: $host.allowControl)
                    .disabled(host.choosingDisplay)
                Button("Start sharing") { host.chooseDisplay() }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(guardPhone.pairingCode != nil || host.choosingDisplay)
            } else if host.paired {
                Label(host.allowControl ? "Your iPhone can see and control this display." : "Your iPhone can see this display.",
                      systemImage: "iphone")
                Button("Stop sharing") { host.stop("Sharing stopped.") }
            } else if host.captureReady {
                HStack(alignment: .top, spacing: 16) {
                    LinkQR(address: host.address)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Scan with the iPhone camera, then type this code.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        Text(host.spacedCode).font(.system(size: 30, weight: .medium, design: .monospaced))
                            .textSelection(.enabled)
                        Text(host.address).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                        Spacer(minLength: 4)
                        Button("Stop sharing") { host.stop("Sharing stopped.") }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Starting screen capture…").font(.callout).foregroundStyle(.secondary)
                }
                Button("Stop sharing") { host.stop("Sharing stopped.") }
            }
            if !host.active && host.message.contains("Accessibility") {
                Button("Open Accessibility settings") { host.openAccessibilitySettings() }
            }
            if !host.message.isEmpty {
                Text(host.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SetupSection: View {
    @ObservedObject var host: Host
    @AppStorage("DeskLink.showSetup") private var showSetup = true
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !showSetup {
                HStack {
                    Text("Each iPhone needs this once.").font(.callout).foregroundStyle(.secondary)
                    Spacer()
                    Button("Show steps") { showSetup = true }
                }
            } else if let offer = host.profileOffer {
                HStack(alignment: .top, spacing: 16) {
                    LinkQR(address: offer.url)
                    VStack(alignment: .leading, spacing: 7) {
                        Step(number: 1, text: "Scan with the iPhone camera and allow the download.")
                        Step(number: 2, text: "Open Settings, tap Profile Downloaded, then Install.")
                        Step(number: 3, text: "In General → About → Certificate Trust Settings, turn on DeskLink.")
                    }
                }
                Text("To check the certificate on the iPhone, its SHA-256 fingerprint starts with \(offer.fingerprint).")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Done") {
                        host.endProfileOffer()
                        showSetup = false
                    }
                    Button("Use AirDrop instead") { host.certificate() }
                    Spacer()
                    (Text("Link closes in ") + Text(offer.until, style: .timer))
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            } else {
                Text("Safari needs to trust this Mac once before it can connect. It takes about a minute.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Show setup code") { host.showProfileQR() }
                    Button("Send with AirDrop…") { host.certificate() }
                    Spacer()
                    Button("Hide") { showSetup = false }.buttonStyle(.link)
                }
            }
        }
    }
}

struct ContentView: View {
    @ObservedObject var host: Host
    @ObservedObject var guardPhone: WalkAway
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("DeskLink").font(.title2.weight(.semibold))
                    StatusDot(text: host.statusLine, color: host.statusColor)
                }
                Spacer()
            }
            GroupBox {
                SharingSection(host: host, guardPhone: guardPhone).padding(6).frame(maxWidth: .infinity, alignment: .leading)
            } label: { Text("Screen sharing").font(.headline) }
            if !host.active {
                GroupBox {
                    SetupSection(host: host).padding(6).frame(maxWidth: .infinity, alignment: .leading)
                } label: { Text("iPhone setup").font(.headline) }
            }
            GroupBox {
                WalkAwayView(guardPhone: guardPhone, host: host).padding(6).frame(maxWidth: .infinity, alignment: .leading)
            } label: { Text("Walk-away lock").font(.headline) }
        }
        .padding(20).frame(width: 460, alignment: .leading)
    }
}

struct MenuBarIcon: View {
    @ObservedObject var host: Host
    @ObservedObject var guardPhone: WalkAway
    var body: some View {
        Image(systemName: host.active ? "rectangle.on.rectangle" : (guardPhone.running ? "lock.shield" : "display"))
    }
}

struct MenuBarContent: View {
    @ObservedObject var host: Host
    @ObservedObject var guardPhone: WalkAway
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(host.statusLine)
        if guardPhone.running { Text("Walk-away lock is on") }
        Divider()
        Button("Open DeskLink") {
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
        if host.active { Button("Stop sharing") { host.stop("Sharing stopped.") } }
        if guardPhone.running {
            Button("Turn off walk-away lock") { guardPhone.stop() }
        } else if guardPhone.saved {
            Button("Turn on walk-away lock") {
                guardPhone.start { host.stop("Screen sharing ended when your iPhone left the desk.") }
            }
        }
        Divider()
        Button("Quit DeskLink") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // DeskLink stays in the menu bar after its window closes, so sharing and walk-away lock keep running.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
@main struct DeskLinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var host = Host()
    @StateObject private var guardPhone = WalkAway()
    var body: some Scene {
        Window("DeskLink", id: "main") { ContentView(host: host, guardPhone: guardPhone) }.windowResizability(.contentSize)
        MenuBarExtra {
            MenuBarContent(host: host, guardPhone: guardPhone)
        } label: {
            MenuBarIcon(host: host, guardPhone: guardPhone)
        }
    }
}
