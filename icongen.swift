// Draws the app icon: a frosted shelf holding a small fanned stack of documents.
// Usage: icongen <out.icns>
import AppKit

func draw(_ size: CGFloat) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = size / 1024
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect { NSRect(x: x * s, y: y * s, width: w * s, height: h * s) }

    // Tile: a warm teal gradient.
    let tile = NSBezierPath(roundedRect: r(100, 100, 824, 824), xRadius: 185 * s, yRadius: 185 * s)
    NSGradient(starting: NSColor(calibratedRed: 0.12, green: 0.62, blue: 0.66, alpha: 1),
               ending: NSColor(calibratedRed: 0.06, green: 0.33, blue: 0.47, alpha: 1))!.draw(in: tile, angle: -90)

    // The shelf: a translucent panel.
    let panel = NSBezierPath(roundedRect: r(230, 220, 564, 600), xRadius: 90 * s, yRadius: 90 * s)
    NSColor(calibratedWhite: 1, alpha: 0.22).setFill()
    panel.fill()
    NSColor(calibratedWhite: 1, alpha: 0.45).setStroke()
    panel.lineWidth = 8 * s
    panel.stroke()

    // Three documents, fanned.
    func doc(_ angle: CGFloat, _ dx: CGFloat, _ shade: CGFloat) {
        NSGraphicsContext.saveGraphicsState()
        let t = NSAffineTransform()
        t.translateX(by: (512 + dx) * s, yBy: 560 * s)
        t.rotate(byDegrees: angle)
        t.concat()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(calibratedWhite: 0, alpha: 0.3)
        shadow.shadowBlurRadius = 18 * s
        shadow.shadowOffset = NSSize(width: 0, height: -6 * s)
        shadow.set()
        NSColor(calibratedWhite: shade, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: -120 * s, y: -160 * s, width: 240 * s, height: 320 * s), xRadius: 24 * s, yRadius: 24 * s).fill()
        NSShadow().set()
        NSColor(calibratedWhite: shade - 0.18, alpha: 1).setFill()
        for (i, w) in [160.0, 190.0, 130.0].enumerated() {
            NSBezierPath(roundedRect: NSRect(x: -90 * s, y: (70 - CGFloat(i) * 50) * s, width: CGFloat(w) * s, height: 20 * s),
                         xRadius: 10 * s, yRadius: 10 * s).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }
    doc(12, 50, 0.86)
    doc(-10, -50, 0.92)
    doc(0, 0, 1.0)

    // Ledge lip under the stack.
    NSColor(calibratedWhite: 1, alpha: 0.9).setFill()
    NSBezierPath(roundedRect: r(300, 300, 424, 36), xRadius: 18 * s, yRadius: 18 * s).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let out = CommandLine.arguments[1]
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("Ledge.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let px = CGFloat(base * scale)
        let name = scale == 1 ? "icon_\(base)x\(base).png" : "icon_\(base)x\(base)@2x.png"
        try! draw(px).representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out]
try! p.run()
p.waitUntilExit()
print(out)
