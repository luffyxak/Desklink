import Carbon.HIToolbox
import CoreGraphics

/// Turns text into the key presses a person would make on this Mac's keyboard layout.
///
/// Spotlight and many search fields read the key that was pressed, not a Unicode string
/// attached to an arbitrary key, so text sent as one blob on key code 0 often arrived as
/// nothing or as "a". Characters the layout can type go as real key presses; only the rest
/// (emoji, characters behind dead keys) fall back to a Unicode string, one character at a time.
enum KeyLayout {
    struct Stroke: Equatable {
        let code: CGKeyCode
        let flags: CGEventFlags
    }
    enum Typed: Equatable {
        case key(Stroke)
        case unicode([UniChar])
    }

    static let returnKey: CGKeyCode = 36
    static let tabKey: CGKeyCode = 48
    // Keypad keys type digits too, but apps treat them as a separate keypad.
    static let keypad: Set<CGKeyCode> = [65, 67, 69, 71, 75, 76, 78, 81, 82, 83, 84, 85, 86, 87, 88, 89, 91, 92]
    // Carbon modifier state for UCKeyTranslate is (modifiers >> 8) & 0xFF.
    static let modifierStates: [(state: UInt32, flags: CGEventFlags)] = [
        (0, []),
        (UInt32(shiftKey >> 8) & 0xFF, .maskShift),
        (UInt32(optionKey >> 8) & 0xFF, .maskAlternate),
        (UInt32((shiftKey | optionKey) >> 8) & 0xFF, [.maskShift, .maskAlternate]),
    ]

    /// Builds the character-to-key table. `translate` returns what a key types with a
    /// modifier state and whether it starts a dead-key sequence, or nil when it types nothing.
    /// The plainest way to type a character wins: no modifiers before Shift before Option.
    static func table(translate: (CGKeyCode, UInt32) -> (text: String, dead: Bool)?) -> [String: Stroke] {
        var table: [String: Stroke] = [:]
        for (state, flags) in modifierStates {
            for code in CGKeyCode(0)..<128 where !keypad.contains(code) {
                guard let out = translate(code, state), !out.dead, out.text.count == 1,
                      let scalar = out.text.unicodeScalars.first,
                      scalar.value >= 0x20, scalar.value != 0x7F,
                      table[out.text] == nil else { continue }
                table[out.text] = Stroke(code: code, flags: flags)
            }
        }
        return table
    }

    /// The table for the keyboard layout selected on this Mac. Text Input Sources must be
    /// read on the main thread.
    @MainActor static func current() -> [String: Stroke] {
        let sources = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()]
        for source in sources {
            guard let source = source?.takeRetainedValue(),
                  let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { continue }
            let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
            let keyboard = UInt32(LMGetKbdType())
            let result = data.withUnsafeBytes { bytes -> [String: Stroke] in
                guard let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return [:] }
                return table { code, state in
                    var dead: UInt32 = 0
                    var length = 0
                    var chars = [UniChar](repeating: 0, count: 4)
                    let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), state, keyboard,
                                                OptionBits(0), &dead, 4, &length, &chars)
                    guard status == noErr else { return nil }
                    if dead != 0 { return ("", true) }
                    guard length > 0 else { return nil }
                    return (String(utf16CodeUnits: chars, count: length), false)
                }
            }
            if !result.isEmpty { return result }
        }
        return [:]
    }

    /// The presses that type `text`. Line breaks press Return and tabs press Tab.
    static func strokes(for text: String, layout: [String: Stroke]) -> [Typed] {
        var out: [Typed] = []
        // Swift treats "\r\n" as one character, so a Windows line break presses Return once.
        for character in text {
            let s = String(character)
            if s == "\n" || s == "\r" || s == "\r\n" { out.append(.key(Stroke(code: returnKey, flags: []))); continue }
            if s == "\t" { out.append(.key(Stroke(code: tabKey, flags: []))); continue }
            if let stroke = layout[s] { out.append(.key(stroke)); continue }
            if character.unicodeScalars.allSatisfy({ $0.value < 0x20 || $0.value == 0x7F }) { continue }
            // One visible character per event. Long emoji sequences are split by scalar so each
            // event stays within the 20 UTF-16 units macOS accepts.
            let units = Array(s.utf16)
            if units.count <= 20 { out.append(.unicode(units)); continue }
            for scalar in character.unicodeScalars { out.append(.unicode(Array(String(scalar).utf16))) }
        }
        return out
    }
}
