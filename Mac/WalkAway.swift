import AppKit
import CoreBluetooth
import SwiftUI

final class WalkAway: NSObject, ObservableObject, CBPeripheralManagerDelegate {
  /// A companion pairing stores the shared secret. A no-app pairing stores the iPhone's
  /// Bluetooth identifier as this Mac sees it. Older files hold only code and deskRSSI.
  private struct Pairing: Codable {
    var code: String?
    var deskRSSI: Int
    var device: String?
    var name: String?
    var usesCompanion: Bool { device == nil }
  }
  private struct Probe {
    let bytes: Data
    let sent: TimeInterval
  }
  @Published private(set) var running = false
  @Published private(set) var saved = false
  @Published private(set) var pairingCode: String?
  @Published private(set) var status = ""
  @Published private(set) var signal: Int?
  @Published private(set) var error = ""
  /// Name of the iPhone followed without the app, or nil for the companion app.
  @Published private(set) var deviceName: String?
  @Published private(set) var choosing = false
  @Published private(set) var nearbyDevices: [NearbyPhone.Device] = []

  private let file: URL
  private let power = PresencePower()
  private var radio: CBPeripheralManager?
  private var link: PresenceLink?
  private var characteristic: CBMutableCharacteristic?
  private var service: CBMutableService?
  private var probes: [UUID: Probe] = [:]
  private var lastProbe: [UUID: TimeInterval] = [:]
  private var lastReading: TimeInterval?
  private var timer: Timer?
  private var policy = PresencePolicy()
  private var pairing: Pairing?
  private let nearby = NearbyPhone()
  private var startTime: TimeInterval = 0
  private var lockCheck: TimeInterval?
  private var lockAttempts = 0
  private var onDeparture: (() -> Void)?
  private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

  init(pairingDirectory: URL? = nil) {
    let directory =
      pairingDirectory
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("DeskLink/Walk Away", isDirectory: true)
    file = directory.appendingPathComponent("pairing.json")
    super.init()
    saved = FileManager.default.fileExists(atPath: file.path)
    if saved, let data = try? Data(contentsOf: file),
      let stored = try? JSONDecoder().decode(Pairing.self, from: data)
    {
      deviceName = stored.usesCompanion ? nil : (stored.name ?? "iPhone")
    }
  }

  /// Lists nearby Apple devices so the owner can pick their iPhone without installing an app.
  func chooseNearby() {
    guard !running, !saved else { return }
    error = ""
    nearbyDevices = []
    choosing = true
    status = "Hold your iPhone next to the Mac. It should rise to the top of the list."
    nearby.onDevices = { [weak self] in self?.nearbyDevices = $0 }
    nearby.onReading = nil
    nearby.onProblem = { [weak self] in self?.error = $0 }
    nearby.discover()
  }
  func cancelChoosing() {
    guard choosing else { return }
    nearby.stop()
    choosing = false
    nearbyDevices = []
    status = ""
  }
  func useNearby(_ device: NearbyPhone.Device, onDeparture: @escaping () -> Void) {
    guard choosing else { return }
    nearby.stop()
    choosing = false
    nearbyDevices = []
    do {
      try save(Pairing(code: nil, deskRSSI: PresencePolicy().deskRSSI, device: device.id.uuidString, name: device.name))
    } catch {
      self.error = "Could not save this iPhone."
      return
    }
    saved = true
    deviceName = device.name
    start(onDeparture: onDeparture)
  }
  func start(onDeparture: @escaping () -> Void) {
    guard !running else { return }
    error = ""
    guard consoleAvailable() else {
      error = "Start protection from your unlocked desktop."
      return
    }
    guard CGPreflightPostEventAccess() || CGRequestPostEventAccess() else {
      error = "Enable DeskLink in Privacy & Security → Accessibility, then try again."
      return
    }
    var identity: PresenceLink?
    var device: UUID?
    if saved {
      do {
        let stored = try JSONDecoder().decode(Pairing.self, from: Data(contentsOf: file))
        if let id = stored.device {
          guard let uuid = UUID(uuidString: id) else { throw CocoaError(.fileReadCorruptFile) }
          device = uuid
        } else {
          guard let code = stored.code, let link = PresenceLink(code: code) else {
            throw CocoaError(.fileReadCorruptFile)
          }
          identity = link
        }
        pairing = stored
        policy = PresencePolicy(deskRSSI: stored.deskRSSI)
      } catch {
        self.error = "Could not read the saved pairing. Forget this iPhone and pair again."
        return
      }
    } else {
      let fresh = PresenceLink()
      identity = fresh
      pairing = Pairing(code: fresh.code, deskRSSI: PresencePolicy().deskRSSI, device: nil, name: nil)
      policy = PresencePolicy()
    }
    guard power.keepListening() else {
      error = "macOS could not keep Bluetooth monitoring awake."
      return
    }
    link = identity
    pairingCode = saved ? nil : identity?.code
    self.onDeparture = onDeparture
    running = true
    startTime = now
    status = "Starting Bluetooth…"
    if let device {
      nearby.onDevices = nil
      nearby.onProblem = { [weak self] in self?.error = $0 }
      nearby.onReading = { [weak self] in self?.record($0) }
      nearby.monitor(device)
      status = "Waiting for a steady nearby signal before arming."
    } else {
      radio = CBPeripheralManager(delegate: self, queue: .main)
    }
    let clock = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    RunLoop.main.add(clock, forMode: .common)
    timer = clock
  }
  func stop() {
    running = false
    timer?.invalidate()
    timer = nil
    if let radio {
      radio.delegate = nil
      if radio.state == .poweredOn {
        radio.stopAdvertising()
        radio.removeAllServices()
      }
    }
    radio = nil
    nearby.stop()
    nearby.onReading = nil
    characteristic = nil
    service = nil
    probes.removeAll()
    lastProbe.removeAll()
    link = nil
    pairingCode = nil
    signal = nil
    lastReading = nil
    lockCheck = nil
    lockAttempts = 0
    policy = PresencePolicy()
    onDeparture = nil
    power.stop()
    status = ""
  }
  func forget() {
    stop()
    do {
      if FileManager.default.fileExists(atPath: file.path) {
        try FileManager.default.removeItem(at: file)
      }
      saved = false
      pairing = nil
      deviceName = nil
      error = ""
      status = "Pairing removed."
    } catch { self.error = "Could not remove the saved pairing." }
  }
  private func save(_ pairing: Pairing) throws {
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    let data = try JSONEncoder().encode(pairing)
    try data.write(to: file, options: .atomic)
    try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }
  func calibrate() {
    guard var updated = pairing, let signal, let lastReading, now - lastReading < 7, saved,
      consoleAvailable()
    else { return }
    do {
      let reference = PresencePolicy(deskRSSI: signal)
      updated.deskRSSI = reference.deskRSSI
      try save(updated)
      pairing = updated
      policy = reference
      lockCheck = nil
      lockAttempts = 0
      status = "Desk distance saved. Keep the phone beside you while protection arms."
    } catch { self.error = "Could not save the desk distance." }
  }

  func peripheralManagerDidUpdateState(_ manager: CBPeripheralManager) {
    guard manager === radio, running, let link else { return }
    characteristic = nil
    service = nil
    probes.removeAll()
    lastProbe.removeAll()
    switch manager.state {
    case .poweredOn:
      let service = CBMutableService(type: CBUUID(nsuuid: link.service), primary: true)
      let proof = CBMutableCharacteristic(
        type: CBUUID(nsuuid: PresenceLink.characteristic),
        properties: [.notify, .write], value: nil, permissions: [.writeable])
      service.characteristics = [proof]
      self.service = service
      characteristic = proof
      manager.add(service)
    case .unauthorized, .unsupported:
      if policy.phase == .seeking { stop() }
      error =
        "Bluetooth is unavailable. Check DeskLink’s Bluetooth permission in Privacy & Security."
    default:
      status =
        "Waiting for Bluetooth. An armed Mac will lock if the phone signal stays unavailable."
    }
  }
  func peripheralManager(_ manager: CBPeripheralManager, didAdd service: CBService, error: Error?) {
    guard manager === radio, service === self.service else { return }
    if let error {
      failRadio(error)
      return
    }
    manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [service.uuid]])
  }
  func peripheralManagerDidStartAdvertising(_ manager: CBPeripheralManager, error: Error?) {
    guard manager === radio else { return }
    if let error {
      failRadio(error)
      return
    }
    status =
      saved
      ? "Waiting for a verified nearby iPhone." : "Pair your iPhone while it is beside the Mac."
  }
  private func failRadio(_ cause: Error) {
    if policy.phase == .seeking { stop() }
    error = "Bluetooth setup failed. " + cause.localizedDescription
  }

  func peripheralManager(
    _ manager: CBPeripheralManager, central: CBCentral,
    didSubscribeTo characteristic: CBCharacteristic
  ) {
    if manager === radio { sendProbes() }
  }
  func peripheralManager(
    _ manager: CBPeripheralManager, central: CBCentral,
    didUnsubscribeFrom characteristic: CBCharacteristic
  ) {
    guard manager === radio else { return }
    probes.removeValue(forKey: central.identifier)
    lastProbe.removeValue(forKey: central.identifier)
  }
  func peripheralManagerIsReady(toUpdateSubscribers manager: CBPeripheralManager) {
    if manager === radio { sendProbes() }
  }

  private func sendProbes() {
    guard let radio, radio.state == .poweredOn, let characteristic, let link else { return }
    let time = now
    for central in characteristic.subscribedCentrals ?? [] {
      let id = central.identifier
      if let probe = probes[id], time - probe.sent <= 6 { continue }
      if let previous = lastProbe[id], time - previous < 3 { continue }
      let bytes = link.challenge()
      if radio.updateValue(bytes, for: characteristic, onSubscribedCentrals: [central]) {
        probes[id] = Probe(bytes: bytes, sent: time)
        lastProbe[id] = time
      }
    }
  }
  func peripheralManager(_ manager: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
    guard let request = requests.first else { return }
    guard manager === radio, requests.count == 1, request.offset == 0,
      request.characteristic.uuid == characteristic?.uuid,
      let data = request.value, let link,
      let probe = probes[request.central.identifier], now - probe.sent <= 6,
      let rssi = link.verifiedRSSI(data, to: probe.bytes)
    else {
      manager.respond(to: request, withResult: .unlikelyError)
      return
    }
    probes.removeValue(forKey: request.central.identifier)
    if !saved {
      let first = Pairing(code: link.code, deskRSSI: policy.deskRSSI, device: nil, name: nil)
      do { try save(first) } catch {
        manager.respond(to: request, withResult: .unlikelyError)
        stop()
        self.error = "Could not save this iPhone pairing."
        return
      }
      saved = true
      pairing = first
      pairingCode = nil
    }
    manager.respond(to: request, withResult: .success)
    record(rssi)
  }
  /// Applies one signal reading from either the companion app or the no-app monitor.
  private func record(_ rssi: Int) {
    guard running else { return }
    let time = now
    if policy.tick(at: time) == .lock {
      lockAttempts = 0
      requestLock()
    }
    lastReading = time
    signal = rssi
    let action = policy.sample(rssi, at: time)
    if action == .wake {
      if activeConsoleState() != .otherUser {
        if !power.wakeDisplay() { error = "macOS could not wake the display." }
      }
    }
    switch policy.phase {
    case .present: status = "Armed. Your iPhone is nearby."
    case .seeking: status = "Waiting for a steady nearby signal before arming."
    case .away: status = "Away. Waiting for a nearby signal."
    }
  }
  private func requestLock() {
    onDeparture?()
    if activeConsoleState() == .locked {
      status = "Mac locked. Waiting for your return."
      lockCheck = nil
      return
    }
    guard activeConsoleState() == .unlocked else {
      lockCheck = nil
      return
    }
    lockAttempts += 1
    if PresencePower.lock() {
      status = "Locking the Mac…"
    } else {
      error = "Could not request the native lock. Check DeskLink’s Accessibility permission."
    }
    lockCheck = now + 2
  }
  private func tick() {
    if !saved && now - startTime > 300 {
      stop()
      error = "Pairing expired. Choose Pair iPhone to try again."
      return
    }
    if let lastReading, now - lastReading > 7 { signal = nil }
    if policy.tick(at: now) == .lock {
      lockAttempts = 0
      requestLock()
    }
    if let due = lockCheck, now >= due {
      switch activeConsoleState() {
      case .locked:
        lockCheck = nil
        status = "Mac locked. Waiting for your return."
      case .otherUser: lockCheck = nil
      case .unlocked:
        if lockAttempts < 3 {
          requestLock()
        } else {
          lockCheck = nil
          error =
            "macOS did not confirm the lock. Check Accessibility and the Control–Command–Q shortcut."
        }
      }
    }
    sendProbes()
  }
}
