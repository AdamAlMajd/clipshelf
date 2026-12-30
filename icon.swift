// Draws the app icon into an .iconset folder: a clipboard with a stack of clippings, on black.
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func rounded(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let unit = CGFloat(pixels) / 1024
    let scale = NSAffineTransform()
    scale.scale(by: unit)
    scale.concat()

    /// Gradient fill, top to bottom, over an optional soft drop shadow (sized in icon units).
    func fill(_ path: NSBezierPath, _ top: NSColor, _ bottom: NSColor, shadow: CGFloat = 0, depth: CGFloat = 0.35) {
        if shadow > 0 {
            NSGraphicsContext.saveGraphicsState()
            let drop = NSShadow()
            drop.shadowColor = color(0x000000, depth)
            drop.shadowBlurRadius = shadow * unit  // shadows are set in pixels
            drop.shadowOffset = NSSize(width: 0, height: -shadow * unit * 0.55)
            drop.set()
            bottom.withAlphaComponent(1).setFill()
            path.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        NSGradient(starting: top, ending: bottom)!.draw(in: path, angle: -90)
    }
    func turned(_ path: NSBezierPath, _ degrees: CGFloat, around point: NSPoint) -> NSBezierPath {
        let turn = NSAffineTransform()
        turn.translateX(by: point.x, yBy: point.y)
        turn.rotate(byDegrees: degrees)
        turn.translateX(by: -point.x, yBy: -point.y)
        return turn.transform(path)
    }

    fill(rounded(100, 100, 824, 824, 186), color(0x000000), color(0x000000), shadow: 24, depth: 0.35)

    // Earlier clippings, fanned out behind the newest one.
    let pivot = NSPoint(x: 512, y: 280)
    fill(turned(rounded(280, 210, 464, 560, 56), 11, around: pivot), color(0x2F7BF6), color(0x2F7BF6))
    fill(turned(rounded(280, 210, 464, 560, 56), -10, around: pivot), color(0x2F7BF6), color(0x2F7BF6))
    fill(rounded(268, 176, 488, 592, 58), color(0xFFFFFF), color(0xFFFFFF), shadow: 40, depth: 0.4)

    // Three clippings on the front sheet: a tag and its text.
    for (y, width) in [(538, 250), (400, 190), (262, 226)] as [(CGFloat, CGFloat)] {
        color(0x2F7BF6).setFill()
        rounded(322, y, 92, 92, 26).fill()
        color(0x111111).setFill()
        rounded(448, y + 26, width, 40, 20).fill()
    }

    // The clip.
    let loop = NSBezierPath(ovalIn: NSRect(x: 446, y: 736, width: 132, height: 132))
    loop.append(NSBezierPath(ovalIn: NSRect(x: 486, y: 776, width: 52, height: 52)))
    loop.windingRule = .evenOdd
    fill(loop, color(0x2F7BF6), color(0x2F7BF6))
    fill(rounded(376, 704, 272, 104, 36), color(0x2F7BF6), color(0x2F7BF6))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: out.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: out.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
