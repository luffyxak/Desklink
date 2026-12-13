import AppKit
import CoreImage
import ScreenCaptureKit

// Quartz uses top-left global coordinates, including negative origins on external screens.
struct RemoteInput: Decodable {
    let kind: String
    let X, Y, EndX, EndY: Double
    let delta: Int
    let text, key: String
    let count: Int  // how many times to press `key`; 0 means once
    let app: Int    // index into the app list this session sent to the viewer
}

enum ConsoleState { case unlocked, locked, otherUser }

func activeConsoleState() -> ConsoleState {
    guard let info = CGSessionCopyCurrentDictionary() as? [String: Any],
          info[kCGSessionOnConsoleKey as String] as? Bool == true,
          info[kCGSessionLoginDoneKey as String] as? Bool == true,
          (info[kCGSessionUserIDKey as String] as? NSNumber)?.uint32Value == getuid()
    else { return .otherUser }
    return (info["CGSSessionScreenIsLocked"] as? Bool) == true ? .locked : .unlocked
}

func consoleAvailable() -> Bool { activeConsoleState() == .unlocked }

final class DesktopStream: NSObject, SCStreamOutput, SCStreamDelegate {
    private let generation: UInt64
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let color = CGColorSpace(name: CGColorSpace.sRGB)!
    private let queue = DispatchQueue(label: "DeskLink.frames", qos: .userInitiated)
    private var stream: SCStream?
    private let ended: (String) -> Void

    init(generation: UInt64, ended: @escaping (String) -> Void) {
        self.generation = generation
        self.ended = ended
    }
    @MainActor func start(displayID: CGDirectDisplayID) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        try Task.checkCancellation()
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw NSError(domain: "DeskLink", code: 1, userInfo: [NSLocalizedDescriptionKey: "The selected display disconnected."])
        }
        try await start(filter: SCContentFilter(display: display, excludingWindows: []))
    }
    @MainActor func start(filter: SCContentFilter) async throws {
        try Task.checkCancellation()
        let size = filter.contentRect.size
        guard size.width > 0, size.height > 0 else {
            throw NSError(domain: "DeskLink", code: 2, userInfo: [NSLocalizedDescriptionKey: "The selected display is unavailable."])
        }
        let config = SCStreamConfiguration()
        let scale = min(Double(filter.pointPixelScale), 1600 / Double(max(size.width, size.height)))
        config.width = max(2, Int(size.width * scale))
        config.height = max(2, Int(size.height * scale))
        config.minimumFrameInterval = CMTime(value: 1, timescale: 12)
        config.queueDepth = 3
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.showsCursor = true
        config.capturesAudio = false
        let capture = SCStream(filter: filter, configuration: config, delegate: self)
        try capture.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        stream = capture
        try await capture.startCapture()
        if Task.isCancelled { try? await capture.stopCapture(); throw CancellationError() }
    }
    @MainActor func stop() {
        let old = stream
        stream = nil
        old?.stopCapture(completionHandler: { _ in })
    }
    func stream(_ stream: SCStream, didStopWithError error: Error) {
        ended("Screen sharing ended. " + error.localizedDescription)
    }
    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let metadata = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let raw = metadata.first?[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pixel = sample.imageBuffer, consoleAvailable() else { return }
        autoreleasepool {
            let options = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.72]
            guard let jpg = context.jpegRepresentation(of: CIImage(cvPixelBuffer: pixel), colorSpace: color, options: options) else { return }
            jpg.withUnsafeBytes { bytes in
                deskPublish(generation, UnsafeMutableRawPointer(mutating: bytes.baseAddress), Int32(bytes.count))
            }
        }
    }
}

struct DesktopControl {
    // Input runs off the main thread so a drag's pauses never stall the Mac window.
    private static let queue = DispatchQueue(label: "DeskLink.input", qos: .userInteractive)
    @MainActor static func perform(_ input: RemoteInput, on display: CGDirectDisplayID) {
        // The keyboard layout is read here because Text Input Sources answer only on the main thread.
        let typed = input.kind == "text" ? KeyLayout.strokes(for: input.text, layout: KeyLayout.current()) : []
        queue.async { DesktopControl(display: display).apply(input, typed: typed) }
    }

    let display: CGDirectDisplayID
    let source = CGEventSource(stateID: .privateState)
    private func point(_ x: Double, _ y: Double) -> CGPoint {
        let b = CGDisplayBounds(display)
        return CGPoint(x: b.minX + x * max(0, b.width - 1), y: b.minY + y * max(0, b.height - 1))
    }
    private func mouse(_ type: CGEventType, _ p: CGPoint, right: Bool = false, count: Int64 = 1) {
        let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: p, mouseButton: right ? .right : .left)
        event?.setIntegerValueField(.mouseEventClickState, value: count)
        event?.post(tap: .cghidEventTap)
    }
    private func hold(_ milliseconds: UInt32) { usleep(milliseconds * 1000) }
    private static let modifierKeys: [(flag: CGEventFlags, code: CGKeyCode)] = [
        (.maskCommand, 55), (.maskShift, 56), (.maskAlternate, 58), (.maskControl, 59),
    ]
    private func post(_ code: CGKeyCode, down: Bool, flags: CGEventFlags, modifier: Bool = false) {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return }
        if modifier { event.type = .flagsChanged }
        event.flags = flags
        event.post(tap: .cghidEventTap)
    }
    /// Presses a key the way a person does: modifiers go down first and come up last.
    /// Some apps, and global shortcuts such as Spotlight's, look for the modifier keys themselves.
    private func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
        let modifiers = Self.modifierKeys.filter { flags.contains($0.flag) }
        var held: CGEventFlags = []
        for m in modifiers { held.insert(m.flag); post(m.code, down: true, flags: held, modifier: true) }
        post(code, down: true, flags: flags)
        post(code, down: false, flags: flags)
        for m in modifiers.reversed() { held.remove(m.flag); post(m.code, down: false, flags: held, modifier: true) }
    }
    private func unicode(_ units: [UniChar]) {
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down) else { continue }
            event.flags = []
            event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event.post(tap: .cghidEventTap)
        }
    }
    static let keys: [String: (CGKeyCode, CGEventFlags)] = [
        "return": (36, []), "delete": (51, []), "tab": (48, []), "escape": (53, []),
        "left": (123, []), "right": (124, []), "up": (126, []), "down": (125, []),
        "copy": (8, .maskCommand), "cut": (7, .maskCommand), "paste": (9, .maskCommand),
        "selectAll": (0, .maskCommand), "undo": (6, .maskCommand), "find": (3, .maskCommand),
        "spotlight": (49, .maskCommand), "switchApp": (48, .maskCommand),
        "closeWindow": (13, .maskCommand), "missionControl": (126, .maskControl),
        "lock": (12, [.maskControl, .maskCommand]),
    ]
    func apply(_ i: RemoteInput, typed: [KeyLayout.Typed] = []) {
        guard consoleAvailable(), CGPreflightPostEventAccess(), CGDisplayIsActive(display) != 0 else { return }
        let p = point(i.X, i.Y)
        switch i.kind {
        case "move":
            mouse(.mouseMoved, p)
        case "tap", "double", "right":
            let right = i.kind == "right"
            // Move first so hover states and menus see the pointer before the press.
            mouse(.mouseMoved, p)
            for count in 1...(i.kind == "double" ? 2 : 1) {
                mouse(right ? .rightMouseDown : .leftMouseDown, p, right: right, count: Int64(count))
                mouse(right ? .rightMouseUp : .leftMouseUp, p, right: right, count: Int64(count))
            }
        case "drag":
            // Finder and most apps ignore a drag that arrives all at once.
            let end = point(i.EndX, i.EndY)
            mouse(.mouseMoved, p)
            mouse(.leftMouseDown, p)
            hold(80)
            for step in 1...16 {
                let t = Double(step) / 16
                mouse(.leftMouseDragged, CGPoint(x: p.x + (end.x - p.x) * t, y: p.y + (end.y - p.y) * t))
                hold(12)
            }
            hold(60)
            mouse(.leftMouseUp, end)
        case "scroll":
            mouse(.mouseMoved, p)
            let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: Int32(i.delta), wheel2: 0, wheel3: 0)
            event?.location = p
            event?.post(tap: .cghidEventTap)
        case "text":
            // A short pause between characters keeps fields that are still opening, such as
            // Spotlight's, from dropping the first letters.
            for (n, t) in typed.enumerated() {
                if n > 0 { hold(4) }
                switch t {
                case .key(let stroke): key(stroke.code, stroke.flags)
                case .unicode(let units): unicode(units)
                }
            }
        case "key":
            guard let entry = Self.keys[i.key] else { return }
            for n in 0..<min(max(i.count, 1), 500) {
                if n > 0 { hold(2) }
                key(entry.0, entry.1)
            }
        default: break
        }
    }
}
