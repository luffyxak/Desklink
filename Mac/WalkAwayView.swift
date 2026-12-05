import SwiftUI

struct WalkAwayView: View {
  @ObservedObject var guardPhone: WalkAway
  @ObservedObject var host: Host
  @State private var expanded = false
  @State private var showCode = false
  var body: some View {
    DisclosureGroup("Walk-away lock", isExpanded: $expanded) {
      VStack(alignment: .leading, spacing: 9) {
        Text(
          "With the lid open, DeskLink keeps the Mac awake so it can lock when you leave and wake the display when you return. Use Touch ID on the Mac to unlock."
        )
        .font(.callout).foregroundStyle(.secondary)
        if let code = guardPhone.pairingCode {
          HStack(spacing: 12) {
            LinkQR(address: "desklink://pair/" + code)
            VStack(alignment: .leading, spacing: 6) {
              Text("Scan with iPhone Camera, then tap Pair this Mac in the DeskLink iPhone app.")
                .font(.callout)
              Button(showCode ? "Hide pairing code" : "Show pairing code") { showCode.toggle() }
              if showCode {
                Text(code).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
              }
            }
          }
        }
        if (host.active || host.choosingDisplay) && !guardPhone.saved {
          Text("Stop screen sharing to display a private pairing code.").font(.callout)
        }
        if !guardPhone.status.isEmpty { Text(guardPhone.status).font(.callout) }
        if !guardPhone.error.isEmpty {
          Text(guardPhone.error).font(.callout).foregroundStyle(.orange)
        }
        HStack {
          if guardPhone.running {
            Button("Stop protection") {
              guardPhone.stop()
              showCode = false
            }
            if let signal = guardPhone.signal {
              Button("Calibrate at desk") { guardPhone.calibrate() }
              Text("\(signal) dBm").font(.caption).foregroundStyle(.secondary)
            }
          } else {
            Button(guardPhone.saved ? "Enable protection" : "Pair iPhone") {
              showCode = false
              guardPhone.start { host.stop("Screen sharing ended when your iPhone left the desk.") }
            }
            .disabled((host.active || host.choosingDisplay) && !guardPhone.saved)
            if guardPhone.saved {
              Button("Forget iPhone", role: .destructive) { guardPhone.forget() }
            }
          }
        }
      }.padding(.top, 6)
    }
  }
}
