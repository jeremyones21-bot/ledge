import AppKit

/// Service marks: the official Google Drive, Dropbox, OneDrive and Imgur icons are bundled; the
/// drawn versions below are only a fallback if a file is missing. iCloud and S3 use SF Symbols.
/// iCloud and S3 use SF Symbols; Imgur gets a simple green mark.
extension CloudService {
    /// Official marks bundled in Resources/brand (sources in docs/cloud-setup.md).
    private var brandFile: (String, String)? {
        switch self {
        case .googleDrive: ("google-drive", "png")
        case .dropbox: ("dropbox", "svg")
        case .oneDrive: ("onedrive", "svg")
        case .imgur: ("imgur", "png")
        default: nil
        }
    }

    var logo: NSImage {
        if let (name, ext) = brandFile, let u = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "brand"),
           let img = NSImage(contentsOf: u) {
            // Fit into a square canvas so every logo sizes the same way.
            let side: CGFloat = 64
            return NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
                let s = img.size
                let scale = min(r.width / s.width, r.height / s.height)
                let w = s.width * scale, h = s.height * scale
                img.draw(in: NSRect(x: (r.width - w) / 2, y: (r.height - h) / 2, width: w, height: h))
                return true
            }
        }
        let size = NSSize(width: 64, height: 64)
        return NSImage(size: size, flipped: true) { r in
            let w = r.width, h = r.height
            func poly(_ pts: [(CGFloat, CGFloat)], _ hex: UInt32) {
                let p = NSBezierPath()
                p.move(to: NSPoint(x: pts[0].0 * w, y: pts[0].1 * h))
                for q in pts.dropFirst() { p.line(to: NSPoint(x: q.0 * w, y: q.1 * h)) }
                p.close()
                NSColor(hex: hex).setFill()
                p.fill()
            }
            switch self {
            case .googleDrive:
                poly([(0.355, 0.10), (0.645, 0.10), (0.985, 0.69), (0.695, 0.69)], 0xFFBA00)  // yellow
                poly([(0.355, 0.10), (0.50, 0.35), (0.16, 0.94), (0.015, 0.69)], 0x0F9D58)    // green
                poly([(0.16, 0.94), (0.305, 0.69), (0.985, 0.69), (0.84, 0.94)], 0x4285F4)    // blue
            case .dropbox:
                let blue: UInt32 = 0x0061FF
                func diamond(_ cx: CGFloat, _ cy: CGFloat, _ dw: CGFloat, _ dh: CGFloat) {
                    poly([(cx, cy - dh / 2), (cx + dw / 2, cy), (cx, cy + dh / 2), (cx - dw / 2, cy)], blue)
                }
                diamond(0.29, 0.25, 0.42, 0.28)
                diamond(0.71, 0.25, 0.42, 0.28)
                diamond(0.29, 0.53, 0.42, 0.28)
                diamond(0.71, 0.53, 0.42, 0.28)
                diamond(0.50, 0.80, 0.40, 0.24)
            case .oneDrive:
                let cloud = NSBezierPath()
                cloud.appendOval(in: NSRect(x: 0.08 * w, y: 0.42 * h, width: 0.42 * w, height: 0.34 * h))
                cloud.appendOval(in: NSRect(x: 0.26 * w, y: 0.22 * h, width: 0.46 * w, height: 0.46 * h))
                cloud.appendOval(in: NSRect(x: 0.52 * w, y: 0.40 * h, width: 0.40 * w, height: 0.36 * h))
                cloud.appendRect(NSRect(x: 0.25 * w, y: 0.56 * h, width: 0.52 * w, height: 0.20 * h))
                cloud.windingRule = .nonZero
                NSGraphicsContext.saveGraphicsState()
                cloud.addClip()
                NSGradient(starting: NSColor(hex: 0x28A8EA), ending: NSColor(hex: 0x0364B8))?.draw(in: r, angle: -90)
                NSGraphicsContext.restoreGraphicsState()
            case .imgur:
                NSColor(hex: 0x1BB76E).setFill()
                NSBezierPath(roundedRect: r.insetBy(dx: 0.12 * w, dy: 0.12 * h), xRadius: 0.18 * w, yRadius: 0.18 * h).fill()
                NSColor.white.setFill()
                NSBezierPath(ovalIn: NSRect(x: 0.44 * w, y: 0.24 * h, width: 0.12 * w, height: 0.12 * h)).fill()
                NSBezierPath(roundedRect: NSRect(x: 0.445 * w, y: 0.42 * h, width: 0.11 * w, height: 0.34 * h), xRadius: 0.05 * w, yRadius: 0.05 * w).fill()
            case .icloud, .s3:
                let sym = NSImage(systemSymbolName: self == .icloud ? "icloud.fill" : "externaldrive.connected.to.line.below.fill",
                                  accessibilityDescription: title)?.withSymbolConfiguration(.init(pointSize: 34, weight: .regular))
                if let sym {
                    let tinted = NSImage(size: sym.size, flipped: false) { sr in
                        sym.draw(in: sr)
                        (self == .icloud ? NSColor.systemBlue : NSColor.systemOrange).set()
                        sr.fill(using: .sourceAtop)
                        return true
                    }
                    tinted.draw(in: NSRect(x: (w - sym.size.width) / 2, y: (h - sym.size.height) / 2,
                                           width: sym.size.width, height: sym.size.height))
                }
            }
            return true
        }
    }

    var logoTile: NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: r.insetBy(dx: 3, dy: 3), xRadius: 14, yRadius: 14).fill()
            self.logo.draw(in: r.insetBy(dx: 12, dy: 12))
            return true
        }
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}
