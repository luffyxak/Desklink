import SwiftUI

struct WalkAwayView: View {
  @ObservedObject var guardPhone: WalkAway
  @ObservedObject var host: Host
  @State private var showCode = false

  private func departed() { host.stop("Screen sharing ended when your iPhone left the desk.") }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(
        "Locks this Mac when your iPhone leaves the desk and wakes the display when you come back. You still unlock with Touch ID or your password."
      )
      .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)

      if guardPhone.choosing {
        chooser
      } else if let code = guardPhone.pairingCode {
        HStack(alignment: .top, spacing: 16) {
          LinkQR(address: "desklink://pair/" + code)
          VStack(alignment: .leading, spacing: 6) {
            Text("Scan with the iPhone camera, then tap Pair this Mac in the DeskLink iPhone app.")
              .font(.callout).fixedSize(horizontal: false, vertical: true)
            Button(showCode ? "Hide pairing code" : "Show pairing code") { showCode.toggle() }
              .buttonStyle(.link)
            if showCode {
              Text(code).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            }
          }
        }
      } else if guardPhone.saved {
        Label(
          guardPhone.deviceName.map { "Following \($0) over Bluetooth, no app needed." }
            ?? "Paired with the DeskLink iPhone app.",
          systemImage: "iphone"
        )
        .font(.callout)
      }
      if (host.active || host.choosingDisplay) && !guardPhone.saved && !guardPhone.choosing
        && !guardPhone.running
      {
        Text("Stop screen sharing before pairing the iPhone app, so its code stays off the shared screen.")
          .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
      if !guardPhone.status.isEmpty {
        Text(guardPhone.status).font(.callout).fixedSize(horizontal: false, vertical: true)
      }
      if !guardPhone.error.isEmpty {
        Text(guardPhone.error).font(.callout).foregroundStyle(.orange)
          .fixedSize(horizontal: false, vertical: true)
      }
      controls
    }
  }

  private var chooser: some View {
    VStack(alignment: .leading, spacing: 6) {
      if guardPhone.nearbyDevices.isEmpty {
        HStack(spacing: 8) {
          ProgressView().controlSize(.small)
          Text("Looking for nearby Apple devices…").font(.callout).foregroundStyle(.secondary)
        }
      }
      ForEach(guardPhone.nearbyDevices.prefix(6)) { device in
        HStack {
          Image(systemName: "iphone").foregroundStyle(.secondary)
          Text(device.name).lineLimit(1)
          Spacer()
          Text("\(device.rssi) dBm").font(.caption).monospacedDigit().foregroundStyle(.secondary)
          Button("Use") { guardPhone.useNearby(device, onDeparture: departed) }
        }
      }
      Text(
        "This works when the iPhone is signed in to the same Apple Account as this Mac. Nothing to install on the iPhone."
      )
      .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
  }

  private var controls: some View {
    HStack {
      if guardPhone.running {
        Button("Turn off") {
          guardPhone.stop()
          showCode = false
        }
        if guardPhone.signal != nil {
          Button("Calibrate at desk") { guardPhone.calibrate() }
        }
        Spacer()
        if let signal = guardPhone.signal {
          Text("\(signal) dBm").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        }
      } else if guardPhone.choosing {
        Button("Cancel") { guardPhone.cancelChoosing() }
      } else if guardPhone.saved {
        Button("Turn on") {
          showCode = false
          guardPhone.start(onDeparture: departed)
        }
        Spacer()
        Button("Forget this iPhone", role: .destructive) { guardPhone.forget() }
      } else {
        Button("Use my iPhone, no app") { guardPhone.chooseNearby() }
        Button("Pair the iPhone app") {
          showCode = false
          guardPhone.start(onDeparture: departed)
        }
        .disabled(host.active || host.choosingDisplay)
      }
    }
  }
}
