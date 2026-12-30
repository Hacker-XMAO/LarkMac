import AppKit

// Render each resolution directly to avoid resampling the calendar marks.
func icon(_ pixels: Int) throws -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    let scale = CGFloat(pixels) / 1024
    context.cgContext.scaleBy(x: scale, y: scale)

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824),
                            xRadius: 187, yRadius: 187)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.23)
    shadow.shadowBlurRadius = 28 * scale
    shadow.shadowOffset = NSSize(width: 0, height: -16 * scale)
    shadow.set()
    NSColor.white.setFill()
    tile.fill()
    NSGraphicsContext.restoreGraphicsState()
    let blue = NSColor(srgbRed: 0.1, green: 0.36, blue: 0.98, alpha: 1)
    let sky = NSColor(srgbRed: 0.21, green: 0.69, blue: 1, alpha: 1)
    let ink = NSColor(srgbRed: 0.12, green: 0.19, blue: 0.33, alpha: 1)
    NSGradient(starting: .white, ending: NSColor(white: 0.92, alpha: 1))!.draw(in: tile, angle: -90)
    NSGraphicsContext.saveGraphicsState()
    tile.addClip()
    NSGradient(starting: sky, ending: blue)!.draw(in: NSRect(x: 100, y: 653, width: 824, height: 271), angle: -60)
    NSGraphicsContext.restoreGraphicsState()
    for x in [CGFloat(320), 704] {
        NSColor.white.withAlphaComponent(0.95).setFill()
        NSBezierPath(roundedRect: NSRect(x: x - 27, y: 737, width: 54, height: 119),
                     xRadius: 27, yRadius: 27).fill()
    }
    for row in 0..<2 {
        for col in 0..<3 {
            let selected = row == 1 && col == 1
            let r: CGFloat = selected ? 88 : 44
            let x = CGFloat(298 + col * 214)
            let y = CGFloat(484 - row * 202)
            let circle = NSBezierPath(ovalIn: NSRect(x: x-r, y: y-r, width: r*2, height: r*2))
            if selected { NSGradient(starting: sky, ending: blue)!.draw(in: circle, angle: -65) }
            else { ink.setFill(); circle.fill() }
        }
    }
    return bitmap.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try icon(size * scale).write(to: root.appendingPathComponent(name))
    }
}
