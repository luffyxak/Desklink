import SwiftUI
import ScreenCaptureKit
import SystemConfiguration

private func take(_ p: UnsafeMutablePointer<CChar>) -> String {
    defer { free(p) }
    return String(cString: p)
}
private struct StartReply: Decodable {
    let error, code, url: String?
    let generation: UInt64?
}
private struct OfferReply: Decodable {
    let error, url, fingerprint: String?
    let minutes: Int?
}
/// A short-lived plain HTTP link the iPhone can use to download this Mac's certificate profile.
struct ProfileOffer: Equatable {
    let url: String
    let fingerprint: String
    let until: Date
}
private struct HostEvent: Decodable {
    let kind: String
    let detail: String?
    let input: RemoteInput?
}

@MainActor
final class Host: NSObject, ObservableObject, SCContentSharingPickerObserver {
    @Published var active = false
    @Published private(set) var choosingDisplay = false
    @Published var paired = false
    @Published private(set) var captureReady = false
    @Published var allowControl = UserDefaults.standard.bool(forKey: "DeskLink.allowControl") {
        didSet { UserDefaults.standard.set(allowControl, forKey: "DeskLink.allowControl") }
    }
    @Published private(set) var profileOffer: ProfileOffer?
    private var offerTimer: Timer?
    @Published var displayID = CGMainDisplayID()
    @Published var code = ""
    @Published var address = ""
    @Published var message = ""
    private var timer: Timer?
    private var capture: DesktopStream?
    private var captureTask: Task<Void, Never>?
    private var generation: UInt64 = 0
    private var pickerFilter: SCContentFilter?
    private var observingPicker = false
    private var observers: [NSObjectProtocol] = []
    private var apps = AppCatalog(entries: [])
    private let dir: URL
    private var hostname: String { ((SCDynamicStoreCopyLocalHostName(nil) as String?) ?? "").lowercased() + ".local" }

    init(directory: URL? = nil) {
        dir = directory ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DeskLink", isDirectory: true)
        super.init()
        func observe(_ center: NotificationCenter, _ name: Notification.Name, _ action: @escaping () -> Void) {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in action() })
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let dist = DistributedNotificationCenter.default()
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            observe(workspace, name) { [weak self] in self?.stop("Sharing ended when the Mac session became inactive.") }
        }
        for name in ["com.apple.screenIsLocked","com.apple.screensaver.didstart"] {
            observe(dist, Notification.Name(name)) { [weak self] in self?.stop("Sharing ended when the Mac locked or started its screen saver.") }
        }
        observe(NotificationCenter.default, NSApplication.willTerminateNotification) { [weak self] in
            self?.stop("")
            self?.endProfileOffer()
        }
        observe(NotificationCenter.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            guard let self else { return }
            self.stop("The display configuration changed. Start a new session.")
            if !NSScreen.screens.contains(where: { $0.displayID == self.displayID }) { self.displayID = CGMainDisplayID() }
        }
    }
    func setupProfile() throws -> URL {
        if let error = prepareIdentity(dir.path, hostname) {
            throw NSError(domain: "DeskLink", code: 2, userInfo: [NSLocalizedDescriptionKey: take(error)])
        }
        let data = try Data(contentsOf: dir.appendingPathComponent("DeskLink.cer"))
        let identifier = "local.desklink.certificate." + hostname
        let root: [String: Any] = [
            "PayloadType": "com.apple.security.root", "PayloadVersion": 1,
            "PayloadIdentifier": identifier + ".root", "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": "DeskLink for " + hostname, "PayloadCertificateFileName": "DeskLink.cer",
            "PayloadContent": data
        ]
        let profile: [String: Any] = [
            "PayloadType": "Configuration", "PayloadVersion": 1, "PayloadIdentifier": identifier,
            "PayloadUUID": UUID().uuidString, "PayloadDisplayName": "DeskLink for " + hostname,
            "PayloadDescription": "Trust this Mac’s local DeskLink screen-sharing connection.",
            "PayloadContent": [root]
        ]
        let output = dir.appendingPathComponent("iPhone Setup", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let file = output.appendingPathComponent("DeskLink.mobileconfig")
        try PropertyListSerialization.data(fromPropertyList: profile, format: .xml, options: 0).write(to: file, options: .atomic)
        return file
    }
    func certificate() {
        let file: URL
        do { file = try setupProfile() }
        catch { message = error.localizedDescription; return }
        if let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: [file]) {
            service.perform(withItems: [file])
        } else { NSWorkspace.shared.activateFileViewerSelecting([file]) }
    }
    /// Serves the certificate profile on the local network so the iPhone can fetch it from a QR code.
    func showProfileQR() {
        let file: URL
        do { file = try setupProfile() }
        catch { message = error.localizedDescription; return }
        guard let raw = offerProfile(dir.path, file.path) else { message = "Could not offer the certificate."; return }
        let reply = try? JSONDecoder().decode(OfferReply.self, from: Data(take(raw).utf8))
        guard let url = reply?.url, let fingerprint = reply?.fingerprint else {
            message = reply?.error ?? "Could not offer the certificate."
            return
        }
        let until = Date().addingTimeInterval(TimeInterval((reply?.minutes ?? 10) * 60))
        profileOffer = ProfileOffer(url: url, fingerprint: fingerprint, until: until)
        offerTimer?.invalidate()
        let timer = Timer(fire: until, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.endProfileOffer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        offerTimer = timer
    }
    func endProfileOffer() {
        offerTimer?.invalidate()
        offerTimer = nil
        if profileOffer != nil { deskStopProfile() }
        profileOffer = nil
    }
    private func readyToShare() -> Bool {
        guard consoleAvailable() else {
            message = "Unlock your Mac and start sharing from the active desktop."
            return false
        }
        if allowControl && !(CGPreflightPostEventAccess() || CGRequestPostEventAccess()) {
            message = "For remote control, enable this copy of DeskLink in Privacy & Security → Accessibility. Turn off remote control to view only."
            return false
        }
        return true
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func chooseDisplay() {
        guard !active, !choosingDisplay, readyToShare() else { return }
        var config = SCContentSharingPickerConfiguration()
        config.allowedPickerModes = [.singleDisplay]
        config.allowsChangingSelectedContent = false
        let picker = SCContentSharingPicker.shared
        picker.defaultConfiguration = config
        picker.maximumStreamCount = 1
        picker.add(self)
        observingPicker = true
        choosingDisplay = true
        message = "Choose a display in the macOS sharing picker."
        picker.isActive = true
        picker.present(using: .display)
    }
    private func closePicker() {
        choosingDisplay = false
        guard observingPicker else { return }
        observingPicker = false
        let picker = SCContentSharingPicker.shared
        picker.remove(self)
        picker.isActive = false
    }
    private func useSelectedDisplay(_ filter: SCContentFilter) {
        guard choosingDisplay else { return }
        choosingDisplay = false
        guard filter.style == .display, readyToShare() else {
            closePicker()
            return
        }
        let screen: CGDirectDisplayID?
        if #available(macOS 15.2, *) {
            screen = filter.includedDisplays.count == 1 ? filter.includedDisplays.first?.displayID : nil
        } else {
            screen = NSScreen.screens.count == 1 ? NSScreen.screens.first?.displayID : nil
        }
        if allowControl && screen == nil {
            closePicker()
            message = "DeskLink could not identify the display for remote input. Turn off remote control to share it in view-only mode."
            return
        }
        if let screen { displayID = screen }
        beginSharing(filter: filter)
    }
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) {
        Task { @MainActor in
            if stream == nil { self.useSelectedDisplay(filter) }
            else { self.stop("The selected display changed. Start a new session.") }
        }
    }
    nonisolated func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) {
        Task { @MainActor in
            if self.choosingDisplay { self.stop("Display selection canceled.") }
        }
    }
    nonisolated func contentSharingPickerStartDidFailWithError(_ error: Error) {
        Task { @MainActor in
            if self.choosingDisplay { self.stop("Could not open the macOS sharing picker. " + error.localizedDescription) }
        }
    }
    // Direct capture is used by the local integration test with its existing consent.
    func start() {
        guard !active, readyToShare(), CGPreflightScreenCaptureAccess() else { return }
        beginSharing(filter: nil)
    }
    private func beginSharing(filter: SCContentFilter?) {
        guard let raw = startServer(dir.path, hostname, allowControl ? 1 : 0) else { closePicker(); message = "Could not start sharing."; return }
        let reply = try? JSONDecoder().decode(StartReply.self, from: Data(take(raw).utf8))
        guard let id = reply?.generation, let url = reply?.url, let pin = reply?.code else {
            closePicker(); message = reply?.error ?? "Could not open a local session."; return
        }
        pickerFilter = filter
        code = pin; address = url; generation = id; paired = false; active = true
        message = filter == nil ? "Open the link on your iPhone and enter this code within three minutes." : "Starting screen capture…"
        if filter != nil { startCapture() }
        if allowControl { loadApps(for: id) }
        let newTimer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
    }
    private func poll() {
        guard active else { return }
        guard consoleAvailable() else { stop("Your Mac session locked or switched users."); return }
        guard pickerFilter != nil || CGPreflightScreenCaptureAccess(), !allowControl || CGPreflightPostEventAccess() else {
            stop("Sharing permission changed. Check Privacy & Security before starting again."); return
        }
        for _ in 0..<16 {
            guard let pointer = deskNext() else { break }
            guard let event = try? JSONDecoder().decode(HostEvent.self, from: Data(take(pointer).utf8)) else { stop("Invalid session event."); return }
            switch event.kind {
            case "paired":
                paired = true; code = ""
                message = allowControl ? "Your iPhone can view and control this display." : "Your iPhone can view this display."
                if capture == nil { startCapture() }
            case "input":
                guard paired, captureReady, allowControl, let input = event.input else { break }
                if input.kind == "open" { apps.open(input.app) }
                else { DesktopControl.perform(input, on: displayID) }
            case "ended": stop(event.detail ?? "Session ended."); return
            default: break
            }
        }
    }
    /// Reads the installed apps and their icons off the main thread, then hands the list to the viewer.
    private func loadApps(for id: UInt64) {
        Task.detached(priority: .utility) { [weak self] in
            let catalog = AppCatalog.scan()
            let json = catalog.viewerJSON()
            await self?.useApps(catalog, json: json, generation: id)
        }
    }
    private func useApps(_ catalog: AppCatalog, json: String, generation id: UInt64) {
        guard active, generation == id else { return }
        apps = catalog
        setApps(id, json)
    }
    private func startCapture() {
        let id = generation
        let stream = DesktopStream(generation: id) { [weak self] reason in
            Task { @MainActor in if self?.generation == id { self?.stop(reason) } }
        }
        capture = stream
        let display = displayID
        let filter = pickerFilter
        captureTask = Task { @MainActor [weak self] in
            do {
                if let filter { try await stream.start(filter: filter) }
                else { try await stream.start(displayID: display) }
                guard let self, self.generation == id else { return }
                self.captureReady = true
                if !self.paired { self.message = "Open the link on your iPhone and enter this code within three minutes." }
            } catch {
                if self?.generation == id { self?.stop("Capture failed. " + error.localizedDescription) }
            }
        }
    }

    func stop(_ reason: String) {
        let wasChoosing = choosingDisplay
        closePicker()
        guard active else { if wasChoosing { message = reason }; return }
        pickerFilter = nil
        active = false; generation = 0; paired = false; captureReady = false; code = ""; address = ""
        apps = AppCatalog(entries: [])
        timer?.invalidate(); timer = nil
        deskStop()
        captureTask?.cancel(); captureTask = nil
        capture?.stop(); capture = nil; message = reason
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
