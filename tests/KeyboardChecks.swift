// Checks typing and the app list without touching the desktop: no events are posted.
import AppKit
import CoreGraphics

@main struct KeyboardChecks {
  @MainActor static func main() {
    // A tiny US-like layout: A key, 1 key, an Option dead key and a keypad digit.
    let fake = KeyLayout.table { code, state in
      switch (code, state) {
      case (0, 0): return ("a", false)
      case (0, 2): return ("A", false)
      case (18, 0): return ("1", false)
      case (18, 2): return ("!", false)
      case (14, 8): return ("", true)
      case (82, 0): return ("0", false)
      case (36, 0): return ("\r", false)
      default: return nil
      }
    }
    typealias S = KeyLayout.Stroke
    precondition(fake["a"] == S(code: 0, flags: []) && fake["A"] == S(code: 0, flags: .maskShift))
    precondition(fake["!"] == S(code: 18, flags: .maskShift))
    precondition(fake["0"] == nil && fake["\r"] == nil && fake.count == 4, "keypad, control and dead keys stay out")

    let typed = KeyLayout.strokes(for: "Aa!\n\t👍é\r\n", layout: fake)
    precondition(typed == [
      .key(S(code: 0, flags: .maskShift)), .key(S(code: 0, flags: [])), .key(S(code: 18, flags: .maskShift)),
      .key(S(code: KeyLayout.returnKey, flags: [])), .key(S(code: KeyLayout.tabKey, flags: [])),
      .unicode(Array("👍".utf16)), .unicode(Array("é".utf16)), .key(S(code: KeyLayout.returnKey, flags: [])),
    ], "\(typed)")
    precondition(KeyLayout.strokes(for: "\u{7}\u{7F}", layout: fake).isEmpty)
    let family = "👨‍👩‍👧‍👦"
    precondition(KeyLayout.strokes(for: family, layout: fake) == [.unicode(Array(family.utf16))])
    let stacked = "e" + String(repeating: "\u{301}", count: 25)
    let split = KeyLayout.strokes(for: stacked, layout: fake)
    precondition(split.count == 26 && split.allSatisfy { if case .unicode(let u) = $0 { return u.count <= 20 } else { return false } })
    print("PASS typing plan: real keys with Shift, Return, Tab, Unicode fallback, no control characters")

    let layout = KeyLayout.current()
    precondition(layout["a"]?.flags == [] && layout["A"]?.flags == .maskShift && layout[" "] != nil,
                 "current keyboard layout: \(layout.count) characters")
    print("PASS this Mac's keyboard layout types \(layout.count) characters with real keys")

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: root) }
    for path in ["Zeta.app", "alpha.app", "Vendor/Tool.app", "Vendor/Deep/Hidden.app", "Plain", "beta.app/Contents/Inner.app"] {
      try! FileManager.default.createDirectory(at: root.appendingPathComponent(path), withIntermediateDirectories: true)
    }
    try! Data().write(to: root.appendingPathComponent("notes.txt"))
    let local = AppCatalog.scan(folders: [root, root.appendingPathComponent("Missing")], extra: [])
    let names = local.entries.map(\.name)
    precondition(names == ["alpha", "beta", "Tool", "Zeta"], "\(names)")

    let real = AppCatalog.scan()
    precondition(real.entries.contains { $0.name == "Finder" } && real.entries.count > 10, "\(real.entries.count) apps")
    let json = real.viewerJSON()
    let items = try! JSONSerialization.jsonObject(with: Data(json.utf8)) as! [[String: Any]]
    let icon = Data(base64Encoded: items[0]["icon"] as! String)!
    precondition(items.count == real.entries.count && icon.starts(with: [0x89, 0x50, 0x4E, 0x47]) && icon.count < 64 * 1024)
    print("PASS app list: \(items.count) apps with icons, \(json.utf8.count / 1024) KB for the viewer")
  }
}
