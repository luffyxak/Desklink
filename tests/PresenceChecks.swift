import CoreBluetooth
import CoreGraphics
import Foundation
import IOKit.pwr_mgt

@main struct PresenceChecks {
  static func main() {
    let mac = PresenceLink()
    guard let phone = PresenceLink(code: mac.code.uppercased()) else { fatalError("pairing code") }
    precondition(mac.code.count == 32 && phone.service == mac.service)
    precondition(
      PresenceLink(code: "00") == nil
        && PresenceLink(code: String(repeating: "Z", count: 32)) == nil)
    let other = PresenceLink()
    let challenge = mac.challenge()
    guard let reply = phone.reply(to: challenge, rssi: -52) else { fatalError("missing proof") }
    precondition(challenge.count == 20 && reply.count == 17)
    precondition(mac.verifiedRSSI(reply, to: challenge) == -52)
    precondition(!other.accepts(challenge))
    precondition(mac.verifiedRSSI(reply, to: mac.challenge()) == nil)
    var tampered = reply
    tampered[0] = UInt8(bitPattern: -40)
    precondition(mac.verifiedRSSI(tampered, to: challenge) == nil)
    precondition(mac.verifiedRSSI(Data(), to: challenge) == nil)
    precondition(phone.reply(to: challenge, rssi: 127) == nil)
    print(
      "PASS pairing, GATT packet sizes, peer authentication, stale and modified proof rejection")

    var guardPhone = PresencePolicy()
    precondition(guardPhone.tick(at: 90) == nil)
    for time in [91, 94, 97] { precondition(guardPhone.sample(-90, at: Double(time)) == nil) }
    precondition(guardPhone.phase == .seeking)
    precondition(guardPhone.sample(-61, at: 100) == nil)
    precondition(guardPhone.sample(-60, at: 110) == nil && guardPhone.phase == .seeking)
    precondition(guardPhone.sample(-60, at: 113) == nil && guardPhone.phase == .present)
    precondition(guardPhone.sample(-90, at: 119) == nil && guardPhone.tick(at: 125) == nil)
    precondition(guardPhone.sample(-70, at: 126) == nil)
    precondition(guardPhone.tick(at: 140) == nil)
    precondition(guardPhone.sample(-89, at: 140.5) == nil)
    precondition(guardPhone.tick(at: 141) == .lock)
    precondition(guardPhone.tick(at: 200) == nil)
    precondition(guardPhone.sample(-50, at: 201) == nil)
    precondition(guardPhone.sample(-80, at: 202) == nil)
    precondition(guardPhone.sample(-51, at: 204) == nil)
    precondition(guardPhone.sample(-52, at: 207) == .wake)
    precondition(guardPhone.sample(-53, at: 210) == nil)
    precondition(guardPhone.tick(at: 225) == .lock)
    precondition(guardPhone.tick(at: 226) == nil)
    var calibrated = PresencePolicy(deskRSSI: -75)
    _ = calibrated.sample(-78, at: 0)
    _ = calibrated.sample(-80, at: 3)
    precondition(calibrated.phase == .present)
    print(
      "PASS initial arming, weak signal, grace period, missing phone, one lock, one wake and calibration"
    )

    if consoleAvailable(), CGPreflightPostEventAccess() {
      var observed: [CGEvent] = []
      precondition(PresencePower.lock { observed.append($0) })
      precondition(observed.map(\.type) == [.keyDown, .keyUp])
      precondition(
        observed.allSatisfy {
          $0.getIntegerValueField(.keyboardEventKeycode) == 12
            && $0.flags == [.maskCommand, .maskControl]
        })
      print("PASS native Lock Screen shortcut construction, with delivery intercepted by the test")
    }
    let power = PresencePower()
    precondition(power.keepListening() && power.keepListening())
    var info: Unmanaged<CFDictionary>?
    precondition(IOPMCopyAssertionsByProcess(&info) == kIOReturnSuccess)
    let byProcess = info!.takeRetainedValue() as NSDictionary
    let ours = byProcess[NSNumber(value: getpid())] as? [[String: Any]]
    precondition(
      ours?.contains(where: {
        $0[kIOPMAssertionNameKey as String] as? String == "DeskLink is listening for your iPhone"
      }) == true)
    // The test runs on an already awake display. It never locks the user's session.
    precondition(power.wakeDisplay())
    power.stop()
    var after: Unmanaged<CFDictionary>?
    precondition(IOPMCopyAssertionsByProcess(&after) == kIOReturnSuccess)
    let released =
      (after!.takeRetainedValue() as NSDictionary)[NSNumber(value: getpid())] as? [[String: Any]]
    precondition(
      released?.contains(where: {
        $0[kIOPMAssertionNameKey as String] as? String == "DeskLink is listening for your iPhone"
      }) != true)
    print("PASS actual IOKit idle-sleep assertion, display-wake request and cleanup")
    precondition(NearbyPhone.isApple(Data([0x4C, 0x00, 0x10, 0x05])))
    precondition(NearbyPhone.isApple(Data([0, 0x4C, 0x00]).dropFirst()))
    precondition(!NearbyPhone.isApple(Data([0x06, 0x00, 0x01])))
    precondition(!NearbyPhone.isApple(Data([0x4C])) && !NearbyPhone.isApple(nil))
    print("PASS nearby iPhone filter accepts Apple advertisements only")
    if CommandLine.arguments.contains("--radio") { checkMacRadio() }
  }
  static func checkMacRadio() {
    guard CBManager.authorization == .allowedAlways, CGPreflightPostEventAccess(),
      consoleAvailable()
    else {
      print(
        "SKIP hardware test requires an unlocked Mac and existing Bluetooth and Accessibility grants."
      )
      return
    }
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let guardPhone = WalkAway(pairingDirectory: directory)
    defer {
      guardPhone.stop()
      try? FileManager.default.removeItem(at: directory)
    }
    guardPhone.start { fatalError("An unpaired Mac should never request a lock.") }
    let deadline = Date().addingTimeInterval(10)
    while guardPhone.running && guardPhone.status != "Pair your iPhone while it is beside the Mac."
      && Date() < deadline
    {
      _ = RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
    }
    guard guardPhone.status == "Pair your iPhone while it is beside the Mac." else {
      fputs(
        "Bluetooth advertising did not start. " + guardPhone.status + " " + guardPhone.error + "\n",
        stderr)
      guardPhone.stop()
      exit(1)
    }
    precondition(guardPhone.pairingCode?.count == 32 && !guardPhone.saved)
    guardPhone.stop()
    precondition(!guardPhone.running && guardPhone.pairingCode == nil)
    print(
      "PASS actual M1 Bluetooth GATT service registration, advertising, and stop before pairing")
  }
}
