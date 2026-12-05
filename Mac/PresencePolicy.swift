import Foundation

struct PresencePolicy {
  enum Phase { case seeking, present, away }
  enum Action { case lock, wake }
  private(set) var phase: Phase = .seeking
  private var lastComfortable: TimeInterval?
  private var nearSince: TimeInterval?
  private var previousNear: TimeInterval?
  let deskRSSI: Int

  init(deskRSSI: Int = -58) { self.deskRSSI = min(-35, max(-85, deskRSSI)) }

  // Different arrival and departure thresholds prevent oscillation around one boundary.
  mutating func sample(_ rssi: Int, at now: TimeInterval) -> Action? {
    guard (-127 ... -1).contains(rssi) else { return nil }
    if phase == .present {
      if rssi > deskRSSI - 20 { lastComfortable = now }
      return nil
    }
    guard rssi >= deskRSSI - 9 else {
      nearSince = nil
      previousNear = nil
      return nil
    }
    if nearSince == nil || previousNear.map({ now - $0 > 8 }) == true { nearSince = now }
    previousNear = now
    guard let since = nearSince, now - since >= 2 else { return nil }
    let returned = phase == .away
    phase = .present
    lastComfortable = now
    nearSince = nil
    previousNear = nil
    return returned ? .wake : nil
  }
  mutating func tick(at now: TimeInterval) -> Action? {
    guard phase == .present, let lastComfortable, now - lastComfortable >= 15 else { return nil }
    phase = .away
    nearSince = nil
    previousNear = nil
    return .lock
  }
}
