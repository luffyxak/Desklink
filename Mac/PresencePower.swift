import AppKit
import IOKit.pwr_mgt

final class PresencePower {
  private var idleAssertion = IOPMAssertionID(0)
  private var activity: NSObjectProtocol?
  private var activityAssertion = IOPMAssertionID(0)

  func keepListening() -> Bool {
    if idleAssertion != 0 { return true }
    let ready =
      IOPMAssertionCreateWithName(
        kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
        IOPMAssertionLevel(kIOPMAssertionLevelOn),
        "DeskLink is listening for your iPhone" as CFString,
        &idleAssertion) == kIOReturnSuccess
    if ready {
      activity = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Monitor the paired iPhone")
    }
    return ready
  }
  func wakeDisplay() -> Bool {
    IOPMAssertionDeclareUserActivity(
      "DeskLink paired iPhone returned" as CFString, kIOPMUserActiveLocal,
      &activityAssertion) == kIOReturnSuccess
  }
  func stop() {
    if let activity {
      ProcessInfo.processInfo.endActivity(activity)
      self.activity = nil
    }
    if activityAssertion != 0 {
      IOPMAssertionRelease(activityAssertion)
      activityAssertion = 0
    }
    if idleAssertion != 0 {
      IOPMAssertionRelease(idleAssertion)
      idleAssertion = 0
    }
  }
  deinit { stop() }

  // Check the native lock state again after posting. Accessibility can be revoked at any time.
  static func lock(send: (CGEvent) -> Void = { $0.post(tap: .cghidEventTap) }) -> Bool {
    guard consoleAvailable(), CGPreflightPostEventAccess(),
      let source = CGEventSource(stateID: .privateState),
      let down = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: true),
      let up = CGEvent(keyboardEventSource: source, virtualKey: 12, keyDown: false)
    else { return false }
    for event in [down, up] {
      event.flags = [.maskControl, .maskCommand]
      send(event)
    }
    return true
  }
}
