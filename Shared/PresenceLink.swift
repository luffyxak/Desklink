import CryptoKit
import Foundation

/// The pairing QR carries one random secret. Bluetooth advertises only a derived service UUID.
struct PresenceLink {
  static let characteristic = UUID(uuidString: "F10D5246-8E8B-492C-B06C-A3525153928C")!
  let secret: Data

  init?(code: String) {
    let hex = code.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard hex.utf8.count == 32,
      hex.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) })
    else { return nil }
    var bytes = Data()
    for i in stride(from: 0, to: 32, by: 2) {
      let start = hex.index(hex.startIndex, offsetBy: i)
      guard let byte = UInt8(hex[start..<hex.index(start, offsetBy: 2)], radix: 16) else {
        return nil
      }
      bytes.append(byte)
    }
    secret = bytes
  }

  init() { secret = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) } }
  var code: String { secret.map { String(format: "%02x", $0) }.joined() }
  var url: String { "desklink://pair/" + code }
  var service: UUID {
    let bytes = tag("service", Data()).prefix(16)
    return bytes.withUnsafeBytes {
      NSUUID(uuidBytes: $0.bindMemory(to: UInt8.self).baseAddress!) as UUID
    }
  }

  private func tag(_ purpose: String, _ data: Data) -> Data {
    let message = Data(("DeskLink.presence.v1." + purpose).utf8) + data
    return Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: secret)))
  }

  // Both packets fit the minimum 20-byte BLE characteristic update payload.
  func challenge() -> Data {
    let nonce = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0.prefix(12)) }
    return nonce + tag("request", nonce).prefix(8)
  }
  func accepts(_ challenge: Data) -> Bool {
    guard challenge.count == 20 else { return false }
    return Self.equal(
      Data(challenge.suffix(8)), Data(tag("request", challenge.prefix(12)).prefix(8)))
  }
  func reply(to challenge: Data, rssi: Int) -> Data? {
    guard accepts(challenge), (-127 ... -1).contains(rssi) else { return nil }
    let level = Data([UInt8(bitPattern: Int8(rssi))])
    return level + tag("response", challenge + level).prefix(16)
  }
  func verifiedRSSI(_ reply: Data, to challenge: Data) -> Int? {
    guard reply.count == 17, let byte = reply.first else { return nil }
    let rssi = Int(Int8(bitPattern: byte))
    guard let expected = self.reply(to: challenge, rssi: rssi), Self.equal(reply, expected) else {
      return nil
    }
    return rssi
  }
  private static func equal(_ a: Data, _ b: Data) -> Bool {
    guard a.count == b.count else { return false }
    return zip(a, b).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
  }
}
