import SwiftUI
import CoreImage.CIFilterBuiltins

struct LinkQR: View {
    let address: String
    var body: some View {
        let filter = CIFilter.qrCodeGenerator()
        let _ = filter.message = Data(address.utf8)
        if let output = filter.outputImage?.transformed(by: .init(scaleX: 5, y: 5)),
           let cg = CIContext().createCGImage(output, from: output.extent) {
            Image(decorative: cg, scale: 1).interpolation(.none).resizable().frame(width: 96, height: 96).padding(12).background(Color.white).clipShape(RoundedRectangle(cornerRadius: 9)).accessibilityLabel("Pairing link QR code")
        }
    }
}
struct ContentView: View {
    @ObservedObject var host: Host
    @ObservedObject var guardPhone: WalkAway
    @State private var showSetup = true
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack(spacing: 12) {
                Image(systemName: "display.and.arrow.down").font(.system(size: 30, weight: .medium)).foregroundStyle(.mint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("DeskLink").font(.largeTitle.weight(.semibold))
                    Text("Your Mac desktop on iPhone").foregroundStyle(.secondary)
                }
                Spacer()
                if host.active { Label(host.paired ? "Connected" : (host.captureReady ? "Pairing" : "Starting"), systemImage: "circle.fill").font(.caption).foregroundStyle(.green) }
            }
            Divider()
            if !host.active {
                DisclosureGroup("Set up this iPhone", isExpanded: $showSetup) {
                    VStack(alignment: .leading, spacing: 9) {
                        Text("On the same Wi-Fi, AirDrop this Mac’s certificate to your iPhone. Install it in Settings → Profile Downloaded, then enable DeskLink under General → About → Certificate Trust Settings.").font(.callout)
                        Button("AirDrop certificate…") { host.certificate() }
                    }.padding(.top, 6)
                }
                Toggle("Allow iPhone to control the Mac", isOn: $host.allowControl)
                    .disabled(host.choosingDisplay)
                Button("Start sharing") { host.chooseDisplay() }.buttonStyle(.borderedProminent).controlSize(.large)
                    .disabled(guardPhone.pairingCode != nil || host.choosingDisplay)
            } else {
                if !host.paired && host.captureReady {
                    HStack(spacing: 20) {
                        LinkQR(address: host.address)
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Pairing code").foregroundStyle(.secondary)
                            Text(String(host.code.prefix(4)) + " " + String(host.code.suffix(4))).font(.system(size: 30, design: .monospaced)).textSelection(.enabled)
                            Text(host.address).font(.callout).textSelection(.enabled)
                        }
                    }
                } else if host.paired { Label("Sharing your desktop", systemImage: "rectangle.on.rectangle").font(.title3.weight(.medium)) }
                Button("Stop sharing") { host.stop("Sharing stopped.") }.controlSize(.large)
            }
            if !host.active && host.message.contains("Accessibility") {
                Button("Open Accessibility settings") { host.openAccessibilitySettings() }
            }
            if !host.message.isEmpty { Text(host.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Divider()
            WalkAwayView(guardPhone: guardPhone, host: host)
        }
        .padding(26).frame(width: 485, alignment: .leading)
    }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
@main struct DeskLinkApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var host = Host()
    @StateObject private var guardPhone = WalkAway()
    var body: some Scene {
        Window("DeskLink", id: "main") { ContentView(host: host, guardPhone: guardPhone) }.windowResizability(.contentSize)
    }
}
