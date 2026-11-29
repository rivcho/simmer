// Renders the app icon: a green squircle with a white bolt in a ring (matches the menu bar icon).
// usage: swift scripts/make-icon.swift  -> Resources/AppIcon.icns
import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    let s = CGFloat(px) / 1024
    ctx.scaleBy(x: s, y: s)

    // macOS icon grid: 824pt body centred in 1024, continuous corners.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)

    // Soft drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.3).cgColor)
    NSColor.black.setFill(); shape.fill()
    ctx.restoreGState()

    // Background gradient.
    ctx.saveGState()
    shape.addClip()
    NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.88, blue: 0.45, alpha: 1),
                        NSColor(srgbRed: 0.05, green: 0.62, blue: 0.42, alpha: 1)])!
        .draw(in: body, angle: -90)
    // Top sheen.
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
        .draw(in: CGRect(x: 100, y: 512, width: 824, height: 412), angle: -90)
    ctx.restoreGState()

    // Ring.
    let ring = NSBezierPath(ovalIn: CGRect(x: 262, y: 262, width: 500, height: 500))
    ring.lineWidth = 44
    NSColor.white.withAlphaComponent(0.95).setStroke()
    ring.stroke()

    // Bolt (SF Symbol), white.
    let cfg = NSImage.SymbolConfiguration(pointSize: 300, weight: .bold)
        .applying(.init(paletteColors: [.white]))
    if let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let h: CGFloat = 400, w = h * bolt.size.width / bolt.size.height
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 10, color: NSColor.black.withAlphaComponent(0.18).cgColor)
        bolt.draw(in: CGRect(x: 512 - w / 2, y: 512 - h / 2, width: w, height: h))
        ctx.restoreGState()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources")
let set = root.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try render(1024).write(to: root.appendingPathComponent("AppIcon-1024.png"))
print("wrote \(set.path)")
