import AppKit
import QuartzCore
import SwiftUI

enum Motion {
    struct Timing {
        let duration: TimeInterval
        let curve: CAMediaTimingFunction
    }

    static let resize = Timing(duration: 0.2, curve: CAMediaTimingFunction(name: .easeInEaseOut))
    static let contentFade = Animation.easeInOut(duration: 0.2)

    static let settle = Timing(duration: 0.32, curve: CAMediaTimingFunction(name: .easeOut))

    static let addToShelf = Animation.interpolatingSpring(mass: 0.4, stiffness: 130, damping: 10, initialVelocity: 0.02)

    static let appear: TimeInterval = 0.15
    static let close: TimeInterval = 0.12
}

extension Motion {
    struct Spring {
        let mass: Double, stiffness: Double, damping: Double, initialVelocity: Double
        var swiftUI: Animation {
            .interpolatingSpring(mass: mass, stiffness: stiffness, damping: damping, initialVelocity: initialVelocity)
        }
    }
    static let push = Spring(mass: 1.1, stiffness: 160, damping: 21, initialVelocity: 1)
    static let pop = Spring(mass: 0.92, stiffness: 175, damping: 19.5, initialVelocity: 1.4)
    static let move = Spring(mass: 0.4, stiffness: 130, damping: 10, initialVelocity: 0)

    static let grabberPulse = Animation.easeInOut(duration: 0.8).repeatForever(autoreverses: true).delay(0.2)
}

/// Drives a window frame with a real spring (windows can't take a CASpringAnimation), stepping
/// the same equation CASpringAnimation uses at display rate.
final class FrameSpring {
    private static var running: [ObjectIdentifier: FrameSpring] = [:]
    private weak var window: NSWindow?
    private var pos: [Double], vel: [Double], target: [Double]
    private let s: Motion.Spring
    private var timer: Timer?
    private var last = CACurrentMediaTime()

    static func animate(_ w: NSWindow, to f: NSRect, _ s: Motion.Spring) {
        running[ObjectIdentifier(w)]?.timer?.invalidate()
        let fs = FrameSpring(w, f, s)
        running[ObjectIdentifier(w)] = fs
        fs.start()
    }

    private init(_ w: NSWindow, _ f: NSRect, _ s: Motion.Spring) {
        window = w
        self.s = s
        let a = w.frame
        pos = [a.minX, a.minY, a.width, a.height]
        target = [f.minX, f.minY, f.width, f.height]
        // CASpringAnimation's initialVelocity is in units of the total distance per second.
        vel = zip(pos, target).map { (p, t) in (t - p) * s.initialVelocity }
    }

    private func start() {
        last = CACurrentMediaTime()
        let t = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in self?.step() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func step() {
        guard let w = window else { timer?.invalidate(); return }
        let now = CACurrentMediaTime()
        var dt = min(now - last, 1.0 / 30)
        last = now
        // Small fixed substeps keep the integration stable for stiff springs.
        while dt > 0 {
            let h = min(dt, 1.0 / 480)
            for i in 0..<4 {
                let a = (-s.stiffness * (pos[i] - target[i]) - s.damping * vel[i]) / s.mass
                vel[i] += a * h
                pos[i] += vel[i] * h
            }
            dt -= h
        }
        let done = (0..<4).allSatisfy { abs(pos[$0] - target[$0]) < 0.3 && abs(vel[$0]) < 2 }
        if done { pos = target }
        w.setFrame(NSRect(x: pos[0], y: pos[1], width: max(1, pos[2]), height: max(1, pos[3])), display: true)
        if done {
            timer?.invalidate()
            FrameSpring.running[ObjectIdentifier(w)] = nil
        }
    }
}
