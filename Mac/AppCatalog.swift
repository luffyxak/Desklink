import AppKit

/// The apps the iPhone can open: everything in the usual Applications folders, plus Finder.
/// The viewer only ever names an app by its place in this list, never by a path.
struct AppCatalog {
    struct Entry {
        let name: String
        let url: URL
    }
    let entries: [Entry]

    static var folders: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return ["/Applications", "/System/Applications", "/Applications/Utilities", "/System/Applications/Utilities"]
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            + [home.appendingPathComponent("Applications", isDirectory: true)]
    }

    /// Reads the folders one level deep, so apps that live in a vendor folder
    /// (for example "Adobe Photoshop 2025/Adobe Photoshop 2025.app") are found too.
    static func scan(folders: [URL] = AppCatalog.folders, extra: [URL] = [URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")]) -> AppCatalog {
        let files = FileManager.default
        var found: [URL] = []
        func apps(in folder: URL, depth: Int) {
            guard let items = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey], options: [.skipsHiddenFiles]) else { return }
            for item in items {
                if item.pathExtension == "app" { found.append(item); continue }
                let values = try? item.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey])
                if depth > 0, values?.isDirectory == true, values?.isPackage != true { apps(in: item, depth: depth - 1) }
            }
        }
        for folder in folders { apps(in: folder, depth: 1) }
        found += extra.filter { files.fileExists(atPath: $0.path) }

        var seen = Set<String>()
        var entries: [Entry] = []
        for url in found {
            let resolved = url.resolvingSymlinksInPath()
            // The same app can show up twice, for example through a link in ~/Applications.
            let identity = Bundle(url: resolved)?.bundleIdentifier ?? resolved.path
            guard seen.insert(identity).inserted else { continue }
            var name = files.displayName(atPath: url.path)
            if name.hasSuffix(".app") { name.removeLast(4) }
            if name.isEmpty { continue }
            entries.append(Entry(name: name, url: url))
        }
        entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return AppCatalog(entries: entries)
    }

    /// The list the viewer gets: names and 72-pixel icons as PNG.
    func viewerJSON() -> String {
        struct Item: Encodable { let name: String; let icon: Data? }
        let items = entries.map { Item(name: $0.name, icon: Self.png(NSWorkspace.shared.icon(forFile: $0.url.path), pixels: 72)) }
        guard let data = try? JSONEncoder().encode(items) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }

    static func png(_ image: NSImage, pixels: Int) -> Data? {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                            bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        bitmap.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }

    /// Opens the app at `index` and brings it to the front.
    @MainActor func open(_ index: Int) {
        guard entries.indices.contains(index) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: entries[index].url, configuration: configuration) { _, _ in }
    }
}
