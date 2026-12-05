import Combine
import CoreBluetooth
import Foundation
import Security

private enum PhoneKey {
  private static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "DeskLink.Presence",
      kSecAttrAccount as String: "paired-mac",
    ]
  }
  static func read() -> PresenceLink? {
    var q = query
    q[kSecReturnData as String] = true
    var ref: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &ref) == errSecSuccess, let data = ref as? Data,
      let code = String(data: data, encoding: .utf8)
    else { return nil }
    return PresenceLink(code: code)
  }
  static func set(_ link: PresenceLink) -> Bool {
    let attributes: [String: Any] = [
      kSecValueData as String: Data(link.code.utf8),
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    let result = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    if result == errSecItemNotFound {
      return SecItemAdd(query.merging(attributes) { _, new in new } as CFDictionary, nil)
        == errSecSuccess
    }
    return result == errSecSuccess
  }
  static func remove() -> Bool {
    let result = SecItemDelete(query as CFDictionary)
    return result == errSecSuccess || result == errSecItemNotFound
  }
}

final class PhonePresence: NSObject, ObservableObject, CBCentralManagerDelegate,
  CBPeripheralDelegate
{
  @Published private(set) var configured = false
  @Published private(set) var status = "Pair with the Mac beside you."
  private var link: PresenceLink?
  private var radio: CBCentralManager?
  private var peer: CBPeripheral?
  private var proof: CBCharacteristic?
  private var restartScan = false
  private var challenge: Data?
  private let peerKey = "DeskLink.knownMacPeripheral"
  private var serviceUUID: CBUUID? { link.map { CBUUID(nsuuid: $0.service) } }

  override init() {
    super.init()
    resume()
  }
  func resume() {
    guard link == nil, let stored = PhoneKey.read() else { return }
    link = stored
    configured = true
    startRadio()
  }
  func pair(_ text: String) -> Bool {
    guard let key = PresenceLink(code: text) else {
      status = "Enter the 32-character pairing code from the Mac."
      return false
    }
    guard PhoneKey.set(key) else {
      status = "The iPhone could not save the pairing in Keychain."
      return false
    }
    resetConnection()
    UserDefaults.standard.removeObject(forKey: peerKey)
    link = key
    configured = true
    startRadio()
    return true
  }
  func forget() {
    guard PhoneKey.remove() else {
      status = "Could not remove the pairing from Keychain."
      return
    }
    resetConnection()
    radio?.delegate = nil
    radio = nil
    link = nil
    configured = false
    UserDefaults.standard.removeObject(forKey: peerKey)
    status = "Pairing removed."
  }
  private func startRadio() {
    status = "Waiting for the Mac to enable walk-away lock."
    if let radio {
      if radio.state == .poweredOn { findMac() }
      return
    }
    radio = CBCentralManager(
      delegate: self, queue: .main,
      options: [
        CBCentralManagerOptionRestoreIdentifierKey: "DeskLink.presence.central"
      ])
  }
  private func resetConnection() {
    if let radio, radio.state == .poweredOn {
      radio.stopScan()
      if let peer { radio.cancelPeripheralConnection(peer) }
    }
    peer?.delegate = nil
    peer = nil
    challenge = nil
    proof = nil
    restartScan = false
  }
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard central === radio else { return }
    switch central.state {
    case .poweredOn: findMac()
    case .unauthorized: status = "Allow Bluetooth for DeskLink in iPhone Settings."
    case .unsupported: status = "Bluetooth Low Energy is unavailable."
    default:
      proof = nil
      challenge = nil
      status = "Waiting for Bluetooth."
    }
  }
  func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
    guard let id = UserDefaults.standard.string(forKey: peerKey),
      let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral],
      let known = restored.first(where: { $0.identifier.uuidString == id })
    else { return }
    peer = known
    known.delegate = self
  }
  private func findMac() {
    guard let radio, radio.state == .poweredOn, let serviceUUID else { return }
    if peer == nil, let stored = UserDefaults.standard.string(forKey: peerKey),
      let id = UUID(uuidString: stored)
    {
      peer = radio.retrievePeripherals(withIdentifiers: [id]).first
    }
    if peer?.state != .connected && !radio.isScanning {
      radio.scanForPeripherals(withServices: [serviceUUID], options: nil)
    }
    if let peer {
      peer.delegate = self
      switch peer.state {
      case .connected: peer.discoverServices([serviceUUID])
      case .disconnected: radio.connect(peer, options: nil)
      default: break
      }
    }
  }
  func centralManager(
    _ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any], rssi RSSI: NSNumber
  ) {
    // The scan itself is filtered. Background discovery may omit advertisement fields.
    guard peer?.state != .connected, let expected = serviceUUID else { return }
    if let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID],
      !services.isEmpty && !services.contains(expected)
    {
      return
    }
    if let old = peer, old.identifier != peripheral.identifier {
      old.delegate = nil
      central.cancelPeripheralConnection(old)
    }
    peer = peripheral
    peripheral.delegate = self
    if peripheral.state == .disconnected { central.connect(peripheral, options: nil) }
  }
  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    guard peripheral === peer, let serviceUUID else { return }
    central.stopScan()
    peripheral.delegate = self
    peripheral.discoverServices([serviceUUID])
  }
  func centralManager(
    _ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?
  ) {
    guard peripheral === peer, let serviceUUID, central.state == .poweredOn else { return }
    peer = nil
    proof = nil
    challenge = nil
    central.scanForPeripherals(withServices: [serviceUUID], options: nil)
    status = "Looking for your Mac."
  }
  func centralManager(
    _ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?
  ) {
    guard peripheral === peer else { return }
    proof = nil
    challenge = nil
    status = "Waiting for your Mac to return."
    if restartScan, let serviceUUID {
      restartScan = false
      peer = nil
      if central.state == .poweredOn {
        central.scanForPeripherals(withServices: [serviceUUID], options: nil)
      }
      return
    }
    // Core Bluetooth keeps this connection request pending even when iOS suspends the app.
    if central.state == .poweredOn, link != nil { findMac() }
  }
  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard peripheral === peer, let expected = serviceUUID else { return }
    guard error == nil, let service = peripheral.services?.first(where: { $0.uuid == expected })
    else {
      rescan(peripheral)
      return
    }
    peripheral.discoverCharacteristics([CBUUID(nsuuid: PresenceLink.characteristic)], for: service)
  }
  func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
    guard peripheral === peer, let expected = serviceUUID,
      invalidatedServices.contains(where: { $0.uuid == expected })
    else { return }
    rescan(peripheral)
  }
  private func rescan(_ peripheral: CBPeripheral) {
    proof = nil
    challenge = nil
    restartScan = true
    status = "Waiting for DeskLink’s Bluetooth service on the Mac."
    radio?.cancelPeripheralConnection(peripheral)
  }
  func peripheral(
    _ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
  ) {
    guard peripheral === peer, service.uuid == serviceUUID else { return }
    guard error == nil,
      let characteristic = service.characteristics?.first(where: {
        $0.uuid == CBUUID(nsuuid: PresenceLink.characteristic)
      })
    else {
      rescan(peripheral)
      return
    }
    proof = characteristic
    peripheral.setNotifyValue(true, for: characteristic)
  }
  func peripheral(
    _ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
    error: Error?
  ) {
    guard peripheral === peer, characteristic === proof else { return }
    if error != nil || !characteristic.isNotifying { rescan(peripheral) }
  }
  func peripheral(
    _ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    guard peripheral === peer, characteristic === proof, error == nil,
      let packet = characteristic.value, let link, link.accepts(packet)
    else { return }
    if UserDefaults.standard.string(forKey: peerKey) != peripheral.identifier.uuidString {
      UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: peerKey)
    }
    challenge = packet
    peripheral.readRSSI()
  }
  func peripheral(_ peripheral: CBPeripheral, didReadRSSI RSSI: NSNumber, error: Error?) {
    guard peripheral === peer, error == nil, let link, let proof, let packet = challenge,
      let response = link.reply(to: packet, rssi: RSSI.intValue)
    else { return }
    challenge = nil
    peripheral.writeValue(response, for: proof, type: .withResponse)
  }
  func peripheral(
    _ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    guard peripheral === peer, characteristic === proof else { return }
    status = error == nil ? "Connected to your Mac." : "Refreshing the presence check."
  }
}
