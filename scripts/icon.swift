import AppKit

let size = 1024
let phone = CommandLine.arguments.contains("--phone")
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: phone ? 3 : 4, hasAlpha: !phone, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let bg = NSColor(red: 0.075, green: 0.13, blue: 0.102, alpha: 1)
if phone { bg.setFill(); NSBezierPath(rect: NSRect(x: 0, y: 0, width: size, height: size)).fill() }
let lime = NSColor(red: 0.74, green: 0.96, blue: 0.62, alpha: 1)
func box(_ rect: NSRect, radius: CGFloat, fill: NSColor, stroke: Bool = false) {
    let p = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    fill.setFill(); p.fill()
    if stroke { lime.setStroke(); p.lineWidth = 30; p.stroke() }
}
box(NSRect(x: 0, y: 0, width: size, height: size), radius: 192, fill: bg)
box(NSRect(x: 168, y: 376, width: 576, height: 384), radius: 40, fill: bg, stroke: true)
box(NSRect(x: 394, y: 300, width: 92, height: 65), radius: 8, fill: lime)
box(NSRect(x: 296, y: 284, width: 294, height: 29), radius: 12, fill: lime)
box(NSRect(x: 595, y: 222, width: 257, height: 408), radius: 50, fill: bg)
box(NSRect(x: 624, y: 245, width: 201, height: 352), radius: 31, fill: bg, stroke: true)
box(NSRect(x: 690, y: 268, width: 70, height: 12), radius: 6, fill: lime)
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
