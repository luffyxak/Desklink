import CoreBluetooth
import Foundation

/// Reads the Bluetooth signal of an iPhone that needs no DeskLink app.
///
/// An iPhone signed in to the same Apple Account as the Mac keeps a stable Bluetooth identity
/// here, because macOS can resolve its private address. DeskLink lists nearby Apple devices,
/// the owner picks their iPhone, and DeskLink follows that one device's signal strength.
/// Unlike the companion app, nothing proves the signal comes from the owner's phone, so this
/// mode only ever locks the Mac or wakes its display. Unlocking always stays with macOS.
final class NearbyPhone: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
  struct Device: Identifiable, Equatable {
    let id: UUID
    var name: String
    var rssi: Int
    var seen: TimeInterval
  }

  var onDevices: (([Device]) -> Void)?
  var onReading: ((Int) -> Void)?
  var onProblem: ((String) -> Void)?

  private var central: CBCentralManager?
  private var target: UUID?
  private var peripheral: CBPeripheral?
  private var devices: [UUID: Device] = [:]
  private var lastListUpdate: TimeInterval = 0
  private var lastAdvertisedReading: TimeInterval = 0
  private var rssiTimer: Timer?
  private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

  /// Lists nearby Apple devices, strongest first.
  /// Apple's company identifier 0x004C, little-endian, starts the manufacturer data of iPhones
  /// and other Apple devices.
  static func isApple(_ maker: Data?) -> Bool {
    guard let maker, maker.count >= 2 else { return false }
    return maker[maker.startIndex] == 0x4C && maker[maker.startIndex + 1] == 0x00
  }

  func discover() {
    stop()
    target = nil
    central = CBCentralManager(delegate: self, queue: .main)
  }

  /// Follows one device chosen earlier.
  func monitor(_ id: UUID) {
    stop()
    target = id
    central = CBCentralManager(delegate: self, queue: .main)
  }

  func stop() {
    rssiTimer?.invalidate()
    rssiTimer = nil
    if let central {
      central.delegate = nil
      if central.state == .poweredOn {
        central.stopScan()
        if let peripheral { central.cancelPeripheralConnection(peripheral) }
      }
    }
    peripheral?.delegate = nil
    peripheral = nil
    central = nil
    devices.removeAll()
  }

  private func scan() {
    guard let central, central.state == .poweredOn else { return }
    central.scanForPeripherals(
      withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    if let target, peripheral == nil,
      let known = central.retrievePeripherals(withIdentifiers: [target]).first
    {
      follow(known)
    }
  }

  private func follow(_ found: CBPeripheral) {
    guard let central else { return }
    if peripheral !== found {
      peripheral?.delegate = nil
      peripheral = found
      found.delegate = self
    }
    if found.state == .disconnected { central.connect(found, options: nil) }
  }

  func centralManagerDidUpdateState(_ manager: CBCentralManager) {
    guard manager === central else { return }
    switch manager.state {
    case .poweredOn: scan()
    case .unauthorized:
      onProblem?("Allow Bluetooth for DeskLink in System Settings → Privacy & Security.")
    case .unsupported: onProblem?("This Mac does not support Bluetooth Low Energy.")
    case .poweredOff: onProblem?("Turn on Bluetooth on this Mac.")
    default: break
    }
  }

  func centralManager(
    _ manager: CBCentralManager, didDiscover found: CBPeripheral,
    advertisementData: [String: Any], rssi RSSI: NSNumber
  ) {
    guard manager === central else { return }
    let rssi = RSSI.intValue
    guard (-127 ... -1).contains(rssi) else { return }
    let time = now
    if let target {
      guard found.identifier == target else { return }
      follow(found)
      // Advertisements fill in while the connection is down. Keep them to about one a second.
      if found.state != .connected, time - lastAdvertisedReading >= 1 {
        lastAdvertisedReading = time
        onReading?(rssi)
      }
      return
    }
    guard Self.isApple(advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data) else {
      return
    }
    let advertised = advertisementData[CBAdvertisementDataLocalNameKey] as? String
    let name = found.name ?? advertised ?? "Unnamed Apple device"
    devices[found.identifier] = Device(id: found.identifier, name: name, rssi: rssi, seen: time)
    guard time - lastListUpdate >= 0.5 else { return }
    lastListUpdate = time
    devices = devices.filter { time - $0.value.seen < 10 }
    onDevices?(devices.values.sorted { $0.rssi > $1.rssi })
  }

  func centralManager(_ manager: CBCentralManager, didConnect connected: CBPeripheral) {
    guard manager === central, connected === peripheral else { return }
    rssiTimer?.invalidate()
    let timer = Timer(timeInterval: 1.5, repeats: true) { [weak self] _ in
      guard let self, let peripheral = self.peripheral, peripheral.state == .connected else { return }
      peripheral.readRSSI()
    }
    RunLoop.main.add(timer, forMode: .common)
    rssiTimer = timer
    connected.readRSSI()
  }

  func centralManager(
    _ manager: CBCentralManager, didFailToConnect failed: CBPeripheral, error: Error?
  ) {
    guard manager === central, failed === peripheral else { return }
    rssiTimer?.invalidate()
    rssiTimer = nil
  }

  func centralManager(
    _ manager: CBCentralManager, didDisconnectPeripheral gone: CBPeripheral, error: Error?
  ) {
    guard manager === central, gone === peripheral else { return }
    rssiTimer?.invalidate()
    rssiTimer = nil
    // A pending connection request completes when the phone is back in range.
    if manager.state == .poweredOn { manager.connect(gone, options: nil) }
  }

  func peripheral(_ device: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
    guard device === peripheral, error == nil else { return }
    let rssi = RSSI.intValue
    if (-127 ... -1).contains(rssi) { onReading?(rssi) }
  }
}
