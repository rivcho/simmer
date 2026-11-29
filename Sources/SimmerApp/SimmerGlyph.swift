import AppKit

/// The Simmer mark: a pot, partly filled, with steam rising — cooking, never at 100%.
/// One drawing used for both the menu bar (template) and the app icon.
enum SimmerGlyph {
    /// Draws the glyph filling `r` (square), in `color`.
    static func draw(in r: CGRect, color: NSColor) {
        let w = r.width
        // Unit coordinates with y pointing down.
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * w, y: r.maxY - y * r.height) }
        let lw: CGFloat = 0.08          // stroke width, in units
        color.setStroke(); color.setFill()

        func stroke(_ path: NSBezierPath) {
            path.lineWidth = lw * w
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.stroke()
        }

        // Steam: two soft S-curves.
        for x in [0.39, 0.61] as [CGFloat] {
            let s = NSBezierPath()
            s.move(to: p(x, 0.28))
            s.curve(to: p(x, 0.06), controlPoint1: p(x - 0.06, 0.20), controlPoint2: p(x + 0.06, 0.14))
            stroke(s)
        }

        // Lip: one bar wider than the pot, which also reads as the handles.
        let rim = NSBezierPath()
        rim.move(to: p(0.06, 0.40)); rim.line(to: p(0.94, 0.40))
        stroke(rim)

        // Body with rounded bottom corners.
        let body = NSBezierPath()
        body.move(to: p(0.17, 0.40))
        body.line(to: p(0.17, 0.75))
        body.curve(to: p(0.32, 0.90), controlPoint1: p(0.17, 0.84), controlPoint2: p(0.23, 0.90))
        body.line(to: p(0.68, 0.90))
        body.curve(to: p(0.83, 0.75), controlPoint1: p(0.77, 0.90), controlPoint2: p(0.83, 0.84))
        body.line(to: p(0.83, 0.40))
        stroke(body)

        // Contents: filled to ~60% with a gentle wave, inset from the walls.
        let inset = lw / 2 + 0.05
        let l = 0.17 + inset, rr = 0.83 - inset, bottom = 0.90 - inset, top: CGFloat = 0.60
        let liquid = NSBezierPath()
        liquid.move(to: p(l, top))
        liquid.curve(to: p(rr, top), controlPoint1: p(l + (rr - l) / 3, top - 0.06), controlPoint2: p(l + 2 * (rr - l) / 3, top + 0.06))
        liquid.line(to: p(rr, bottom - 0.09))
        liquid.curve(to: p(rr - 0.09, bottom), controlPoint1: p(rr, bottom - 0.03), controlPoint2: p(rr - 0.03, bottom))
        liquid.line(to: p(l + 0.09, bottom))
        liquid.curve(to: p(l, bottom - 0.09), controlPoint1: p(l + 0.03, bottom), controlPoint2: p(l, bottom - 0.03))
        liquid.close()
        liquid.fill()
    }

    /// Menu bar image (template, so macOS tints it for light/dark menu bars).
    static func menuBarImage(size: CGFloat = 19) -> NSImage {
        let img = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            draw(in: rect.insetBy(dx: 0.5, dy: 0.5), color: .black)
            return true
        }
        img.isTemplate = true
        img.accessibilityDescription = "Simmer"
        return img
    }

    /// App icon artwork at `px` pixels: brand-green squircle with the white glyph.
    static func appIconPNG(px: Int) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let ctx = NSGraphicsContext.current!.cgContext
        ctx.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)

        // macOS icon grid: 824pt body centred in 1024.
        let body = CGRect(x: 100, y: 100, width: 824, height: 824)
        let shape = NSBezierPath(roundedRect: body, xRadius: 186, yRadius: 186)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.3).cgColor)
        NSColor.black.setFill(); shape.fill()
        ctx.restoreGState()

        ctx.saveGState()
        shape.addClip()
        NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.88, blue: 0.45, alpha: 1),
                            NSColor(srgbRed: 0.05, green: 0.62, blue: 0.42, alpha: 1)])!
            .draw(in: body, angle: -90)
        NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
            .draw(in: CGRect(x: 100, y: 512, width: 824, height: 412), angle: -90)
        ctx.restoreGState()

        // One shadow for the whole glyph (a transparency layer), so overlapping strokes don't seam.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: NSColor.black.withAlphaComponent(0.18).cgColor)
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(in: CGRect(x: 222, y: 212, width: 580, height: 580), color: .white)
        ctx.endTransparencyLayer()
        ctx.restoreGState()

        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }

    /// `Simmer --render-icon <dir>`: writes AppIcon.iconset (+ a menu bar preview) for iconutil.
    static func renderIconSet(to dir: URL) throws {
        let set = dir.appendingPathComponent("AppIcon.iconset")
        try? FileManager.default.removeItem(at: set)
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        for base in [16, 32, 128, 256, 512] {
            try appIconPNG(px: base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
            try appIconPNG(px: base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
        }
        try appIconPNG(px: 1024).write(to: dir.appendingPathComponent("AppIcon-1024.png"))
        // Menu bar preview at 4x, black on white, for checking legibility.
        let px = 19 * 4
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: px, height: px).fill()
        NSGraphicsContext.current!.cgContext.scaleBy(x: 4, y: 4)
        draw(in: CGRect(x: 0.5, y: 0.5, width: 18, height: 18), color: .black)
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent("menubar-preview.png"))
    }
}
