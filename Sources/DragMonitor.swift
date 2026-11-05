import AppKit

/// Watches system-wide drags and opens a shelf on a shake, a held modifier key, or a drop on
/// the notch. Mouse monitors need no Accessibility permission; a drag is told apart from other
/// mouse-drags by the drag pasteboard changing after the button went down.
final class DragMonitor {
    static let shared = DragMonitor()

    private var monitors: [Any] = []
    private var downChangeCount = 0
    private(set) var dragging = false
    private var firedThisDrag = false
    private var samples: [(t: TimeInterval, x: CGFloat)] = []
    private var direction: CGFloat = 0
    private var extreme: CGFloat = 0
    private var reversals: [TimeInterval] = []
    private var poll: Timer?
    private var notch: NotchWindow?

    func start() {
        stop()
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] _ in self?.mouseDown() } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] e in self?.dragged(e) } as Any)
        monitors.append(NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp]) { [weak self] _ in self?.ended() } as Any)
        // Drags that start in Ledge's own shelves.
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] e in self?.mouseDown(); return e } as Any)
        monitors.append(NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged]) { [weak self] e in self?.dragged(e); return e } as Any)
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
    }

    private func mouseDown() {
        downChangeCount = NSPasteboard(name: .drag).changeCount
        dragging = false
        firedThisDrag = false
        samples.removeAll()
        reversals.removeAll()
        direction = 0
    }

    private func dragged(_ e: NSEvent) {
        if !dragging {
            guard NSPasteboard(name: .drag).changeCount != downChangeCount else { return }
            dragging = true
            began()
        }
        let p = NSEvent.mouseLocation
        if !firedThisDrag, Prefs.modifierEnabled {
            let want = Prefs.modifierKey.flag
            let flags = NSEvent.modifierFlags.intersection([.command, .control, .shift, .option])
            if flags == want { fire(at: p); return }
        }
        if !firedThisDrag, Prefs.shakeEnabled, !ignoredFrontApp(), shook(p.x, at: e.timestamp) {
            fire(at: p)
        }
    }

    private func began() {
        if Prefs.notchEnabled, let screen = NSScreen.screens.first(where: { $0.hasNotch }) {
            if notch == nil { notch = NotchWindow() }
            notch?.present(on: screen)
        }
        // Mouse-up isn't always delivered while another app owns the drag; poll the button too.
        poll?.invalidate()
        poll = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            if NSEvent.pressedMouseButtons & 1 == 0 { self?.ended() }
        }
    }

    func debugEndDrag() { ended() }

    private func ended() {
        poll?.invalidate()
        poll = nil
        dragging = false
        // The dock only lives for the drag that opened it; give a drop on it time to land.
        ActionDock.dismiss(after: 0.4)
        // Files put back (the drag ended without a drop): the shelf it opened goes away too.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            for w in ShelfManager.shared.windows where w.shelf.createdByGesture && w.shelf.drops == 0
                && w.shelf.items.isEmpty && w.shelf.panel == nil && !w.shelf.pinned {
                ShelfManager.shared.close(w, fade: true)
            }
        }
        // Let a drop on the notch land before it goes away.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, !self.dragging else { return }
            self.notch?.dismiss()
        }
    }

    private func ignoredFrontApp() -> Bool {
        guard let id = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return false }
        return Prefs.ignoredApps.contains(id)
    }

    /// Counts horizontal direction changes that travel at least the sensitivity's distance.
    private func shook(_ x: CGFloat, at t: TimeInterval) -> Bool {
        let (dist, needed, window) = Prefs.shakeSensitivity.params
        if direction == 0 {
            if samples.isEmpty { extreme = x }
            samples.append((t, x))
            if abs(x - extreme) > 4 { direction = x > extreme ? 1 : -1; extreme = x }
            return false
        }
        if (x - extreme) * direction > 0 {
            extreme = x  // still heading the same way
        } else if abs(x - extreme) >= dist {
            reversals.append(t)
            direction = -direction
            extreme = x
        }
        reversals.removeAll { t - $0 > window }
        return reversals.count >= needed
    }

    private func fire(at p: NSPoint) {
        firedThisDrag = true
        reversals.removeAll()
        // Put the shelf under the pointer so the drop lands on it.
        let w = ShelfManager.shared.newShelf(at: NSPoint(x: p.x, y: p.y - 40), gesture: true)
        ActionDock.show(below: w)
    }
}

extension NSScreen {
    var hasNotch: Bool { safeAreaInsets.top > 0 && auxiliaryTopLeftArea != nil }

    /// The notch, in screen coordinates.
    var notchRect: NSRect? {
        guard hasNotch, let l = auxiliaryTopLeftArea, let r = auxiliaryTopRightArea else { return nil }
        return NSRect(x: frame.minX + l.maxX, y: frame.maxY - safeAreaInsets.top,
                      width: r.minX - l.maxX, height: safeAreaInsets.top)
    }
}

/// A drop target over the MacBook notch while something is being dragged.
final class NotchWindow: NSPanel {
    private let target = NotchTarget()

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        ignoresMouseEvents = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        contentView = target
    }

    func present(on screen: NSScreen) {
        guard let n = screen.notchRect else { return }
        // A little wider than the notch so it's easy to hit, and a little taller when highlighted.
        let f = NSRect(x: n.minX - 40, y: n.minY - 30, width: n.width + 80, height: n.height + 30)
        setFrame(f, display: false)
        target.notchHeight = n.height
        target.highlight = Prefs.notchHighlight == .always
        target.hovering = false
        alphaValue = 1
        orderFrontRegardless()
    }

    func dismiss() {
        target.hovering = false
        orderOut(nil)
    }
}

final class NotchTarget: NSView {
    var notchHeight: CGFloat = 32
    var highlight = false { didSet { needsDisplay = true } }
    var hovering = false { didSet { needsDisplay = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        registerForDraggedTypes(PasteboardReader.readableTypes)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        // Nearly invisible fill: fully clear pixels let drags fall through to the menu bar.
        NSColor(white: 0, alpha: 0.01).setFill()
        bounds.fill()
        let mode = Prefs.notchHighlight
        let show = (mode == .always) || (mode == .hover && hovering)
        guard show else { return }
        let r = bounds.insetBy(dx: hovering ? 0 : 20, dy: 0)
        let path = NSBezierPath(roundedRect: NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height + 20),
                                xRadius: 18, yRadius: 18)
        NSColor.black.setFill()
        path.fill()
        let icon = NSImage(systemSymbolName: hovering ? "tray.and.arrow.down.fill" : "tray.and.arrow.down",
                           accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 13, weight: .semibold))
        if let icon {
            let tinted = NSImage(size: icon.size, flipped: false) { rect in
                icon.draw(in: rect)
                (self.hovering ? NSColor.controlAccentColor : NSColor.white).set()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(at: NSPoint(x: bounds.midX - icon.size.width / 2, y: (bounds.height - notchHeight - icon.size.height) / 2 + 2),
                        from: .zero, operation: .sourceOver, fraction: 1)
        }
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hovering = true
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) { hovering = false }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hovering = false
        guard let screen = window?.screen, let n = screen.notchRect else { return false }
        let w = ShelfManager.shared.newShelf(at: NSPoint(x: n.midX, y: n.minY - ShelfManager.shelfSize.height / 2 - 8), gesture: true)
        return w.accept(sender.draggingPasteboard, source: sender.draggingSource)
    }
}
