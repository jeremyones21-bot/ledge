import AppKit
import QuartzCore

/// Owns every shelf: creating, placing, closing, remembering recent and pinned ones.
final class ShelfManager: ObservableObject {
    static let shared = ShelfManager()

    @Published private(set) var windows: [ShelfWindow] = []
    /// Closed shelves, newest first (menu.item.recent-windows).
    @Published private(set) var recent: [Shelf.Record] = []
    /// Pinned shelves that are currently closed; open pinned shelves live in `windows`.
    @Published private(set) var closedPinned: [Shelf.Record] = []
    private(set) weak var lastActive: ShelfWindow?
    private var saveScheduled = false
    private var diskTimer: Timer?

    static let cardSize = NSSize(width: 196, height: 206)
    static let shelfSize = cardSize
    static let detailSize = NSSize(width: 412, height: 318)
    static let maxRecent = 12

    // MARK: Lifecycle

    func load() {
        guard let data = try? Data(contentsOf: Dirs.shelvesFile),
              let state = try? JSONDecoder().decode(State.self, from: data) else { return }
        recent = state.recent
        closedPinned = []
        for r in state.pinned {
            let s = Shelf.from(r)
            show(s, at: s.savedFrame, activate: false)
        }
        diskTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.checkDisk() }
    }

    struct State: Codable {
        var pinned: [Shelf.Record]
        var recent: [Shelf.Record]
    }

    func scheduleSave() {
        guard !saveScheduled else { return }
        saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            self?.saveScheduled = false
            self?.save()
        }
    }

    func save() {
        let pinned = windows.filter { $0.shelf.pinned }.map { $0.shelf.record(frame: $0.restingFrame) } + closedPinned
        let state = State(pinned: pinned, recent: recent)
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: Dirs.shelvesFile, options: .atomic) }
    }

    // MARK: Creating

    @discardableResult
    func newShelf(items: [ShelfItem] = [], at point: NSPoint? = nil, gesture: Bool = false) -> ShelfWindow {
        let s = Shelf()
        s.keepInSpace = Prefs.restrictSpace
        s.createdByGesture = gesture
        _ = s.add(items)
        let frame = point.map { frameCentered(at: $0) } ?? defaultFrame()
        return show(s, at: frame, activate: !gesture)
    }

    @discardableResult
    func show(_ shelf: Shelf, at frame: NSRect?, activate: Bool) -> ShelfWindow {
        let w = ShelfWindow(shelf: shelf, frame: frame ?? defaultFrame())
        windows.append(w)
        assignColors()
        // Recording 5.95–6.10 s: a new shelf fades in over about 0.15 s.
        w.alphaValue = 0
        defer {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = Motion.appear
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                w.animator().alphaValue = 1
            }
        }
        if activate && Prefs.takesFocus {
            NSApp.activate(ignoringOtherApps: true)
            w.makeKeyAndOrderFront(nil)
        } else {
            w.orderFrontRegardless()
            if Prefs.takesFocus { w.makeKey() }
        }
        lastActive = w
        if shelf.items.isEmpty { w.startIdleTimer() }
        scheduleSave()
        // warning.low-disk-space.*: shown when a shelf opens and the disk is nearly full.
        let free = (try? FileManager.default.homeDirectoryForCurrentUser
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? Int64.max
        if free < 1_000_000_000 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                shelf.flash("Low disk space\n\(L.app) may quit unexpectedly when\nstorage is critically low.")
            }
        }
        return w
    }

    func newShelfFromClipboard() {
        let items = PasteboardReader.read(.general) { [weak self] promised in self?.deliverInbound(promised) }
        guard !items.isEmpty else { newShelf(); return }
        let w = newShelf(items: items)
        w.shelf.flash(L.addedItems(items.count))
    }

    /// Items arriving from a global shortcut, Services, or `open` (Adding Files Behavior).
    func deliverInbound(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }
        let target: ShelfWindow?
        switch Prefs.inbound {
        case .newShelf: target = nil
        case .visible: target = windows.last { $0.isVisible && $0.isOnActiveSpace }
        case .lastActive: target = lastActive.flatMap { w in windows.contains(w) ? w : nil }
        }
        if let target {
            _ = target.shelf.add(items)
            target.reveal()
            target.orderFrontRegardless()
        } else {
            newShelf(items: items)
        }
    }

    func frameCentered(at p: NSPoint) -> NSRect {
        let size = Self.shelfSize
        var f = NSRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height)
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) ?? NSScreen.main {
            f = f.clamped(to: screen.visibleFrame)
        }
        return f
    }

    func defaultFrame() -> NSRect {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let v = screen.visibleFrame
        let s = Self.shelfSize
        let m: CGFloat = 20
        var f: NSRect
        switch Prefs.shelfLocation {
        case .cursor: f = frameCentered(at: NSPoint(x: mouse.x, y: mouse.y - s.height / 2 - 12))
        case .center: f = NSRect(x: v.midX - s.width / 2, y: v.midY - s.height / 2, width: s.width, height: s.height)
        case .topLeft: f = NSRect(x: v.minX + m, y: v.maxY - s.height - m, width: s.width, height: s.height)
        case .topRight: f = NSRect(x: v.maxX - s.width - m, y: v.maxY - s.height - m, width: s.width, height: s.height)
        case .bottomLeft: f = NSRect(x: v.minX + m, y: v.minY + m, width: s.width, height: s.height)
        case .bottomRight: f = NSRect(x: v.maxX - s.width - m, y: v.minY + m, width: s.width, height: s.height)
        }
        return scattered(f.clamped(to: v), in: v)
    }

    /// Shelves opened while others are showing are spread out at random rather than stacked:
    /// random spots around the usual position, on screen, preferring ones that overlap no shelf.
    private func scattered(_ base: NSRect, in v: NSRect) -> NSRect {
        let others = windows.filter(\.isVisible).map(\.frame)
        func overlap(_ r: NSRect) -> CGFloat {
            others.reduce(0) { sum, o in let i = r.intersection(o); return sum + (i.isNull ? 0 : i.width * i.height) }
        }
        guard overlap(base) > 0 else { return base }
        let rx = base.width * 0.8, ry = base.height * 0.8
        var best = base, bestOverlap = overlap(base)
        for attempt in 0..<80 {
            // Widen the search after the first tries so a crowded area still finds a free spot.
            let k: CGFloat = attempt < 40 ? 1 : 1.6
            let c = base.offsetBy(dx: .random(in: -rx...rx) * k, dy: .random(in: -ry...ry) * k).clamped(to: v)
            let o = overlap(c)
            if o == 0 { return c }
            if o < bestOverlap { best = c; bestOverlap = o }
        }
        return best
    }


    // MARK: Closing

    func close(_ w: ShelfWindow, fade: Bool) { close(w) }  // every close fades now

    func close(_ w: ShelfWindow) {
        Log.write("Close shelf \(w.shelf.title)")
        let s = w.shelf
        if !s.items.isEmpty {
            var r = s.record(frame: w.restingFrame, closed: Date())
            r.pinned = false
            recent.removeAll { $0.id == r.id }
            recent.insert(r, at: 0)
            if recent.count > Self.maxRecent { recent.removeLast(recent.count - Self.maxRecent) }
        }
        if s.pinned {
            closedPinned.removeAll { $0.id == s.id }
            closedPinned.append(s.record(frame: w.restingFrame))
        }
        windows.removeAll { $0 === w }
        // Recording 26.65–26.75 s: closing fades out over about 0.12 s.
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = Motion.close
            ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
            w.animator().alphaValue = 0
        }, completionHandler: { w.teardown() })
        assignColors()
        scheduleSave()
    }

    func closeAll() {
        for w in windows where !w.shelf.pinned { close(w) }
    }

    func setPinned(_ on: Bool, _ s: Shelf) {
        s.pinned = on
        if !on { closedPinned.removeAll { $0.id == s.id } }
        scheduleSave()
    }

    // MARK: Recent and pinned

    func reopen(_ r: Shelf.Record) {
        if let w = windows.first(where: { $0.shelf.id == r.id }) { w.reveal(); w.orderFrontRegardless(); return }
        let s = Shelf.from(r)
        if s.items.isEmpty && !r.items.isEmpty {
            let a = NSAlert()
            a.messageText = L.restoreFailureTitle
            a.informativeText = L.restoreFailureBody
            NSApp.activate(ignoringOtherApps: true)
            a.runModal()
            removeRecent(r)
            return
        }
        recent.removeAll { $0.id == r.id }
        closedPinned.removeAll { $0.id == r.id }
        show(s, at: s.savedFrame.map { visibleFrame($0) }, activate: true)
    }

    private func visibleFrame(_ f: NSRect) -> NSRect {
        let screen = NSScreen.screens.first { $0.frame.intersects(f) } ?? NSScreen.main!
        return f.clamped(to: screen.visibleFrame)
    }

    func restorePrevious() {
        guard let r = recent.first else { return }
        reopen(r)
    }

    /// The shelf "Restore" button: puts the last closed shelf's files into `shelf`.
    func restore(into shelf: Shelf) {
        guard let r = recent.first else { return }
        let items = r.items.compactMap(ShelfItem.from)
        guard !items.isEmpty else {
            let a = NSAlert()
            a.messageText = L.restoreFailureTitle
            a.informativeText = L.restoreFailureBody
            a.runModal()
            removeRecent(r)
            return
        }
        _ = shelf.add(items)
        if shelf.customName == nil { shelf.customName = r.customName }
        if shelf.color == nil { shelf.color = r.color }
        recent.removeFirst()
        scheduleSave()
    }

    func removeRecent(_ r: Shelf.Record) {
        recent.removeAll { $0.id == r.id }
        scheduleSave()
    }

    func clearRecent() {
        recent.removeAll()
        scheduleSave()
    }

    func forgetTemporaryItems() {
        let tmp = Dirs.temporary.path
        recent = recent.compactMap { r in
            var r = r
            r.items.removeAll { $0.path?.hasPrefix(tmp) ?? false }
            return r.items.isEmpty ? nil : r
        }
        scheduleSave()
    }

    // MARK: Keyboard actions

    func perform(_ a: KeyAction) {
        switch a {
        case .newShelf: newShelf()
        case .newClipboardShelf:
            let items = PasteboardReader.read(.general) { [weak self] p in self?.deliverInbound(p) }
            if items.isEmpty { newShelf() } else { deliverInbound(items) }
        case .selectShelf: selectNext()
        case .openRecentShelf: restorePrevious()
        case .toggleDockShelves:
            let anyUndocked = windows.contains { $0.shelf.docked == nil }
            for w in windows { anyUndocked ? w.dock(nil) : w.undock() }
        case .closeAllShelves: closeAll()
        default:
            (NSApp.keyWindow as? ShelfWindow)?.perform(a)
        }
    }

    func selectNext() {
        let visible = windows.filter(\.isVisible)
        guard !visible.isEmpty else { return }
        let idx = visible.firstIndex { $0.isKeyWindow }.map { ($0 + 1) % visible.count } ?? visible.count - 1
        let w = visible[idx]
        w.reveal()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func noteActive(_ w: ShelfWindow) { lastActive = w }

    // MARK: Colors

    func assignColors() {
        var used = Set(windows.compactMap { $0.shelf.color })
        for w in windows {
            let s = w.shelf
            guard Prefs.colorLabels, s.color == nil, s.customName == nil else { s.autoColor = nil; continue }
            if let c = s.autoColor, !used.contains(c) { used.insert(c); continue }
            s.autoColor = ShelfColor.allCases.first { !used.contains($0) } ?? ShelfColor.allCases.randomElement()
            if let c = s.autoColor { used.insert(c) }
        }
    }

    // MARK: Disk

    /// Removes items whose files were deleted or moved away behind the shelf's back.
    private func checkDisk() {
        for w in windows {
            let gone = w.shelf.items.filter { !$0.exists }
            guard !gone.isEmpty else { continue }
            w.shelf.remove(gone)
            w.shelf.flash(gone.count == 1 ? L.removedFromDisk(gone[0].name) : L.itemsRemovedFromDisk(gone.count))
        }
    }
}

extension NSRect {
    func clamped(to v: NSRect) -> NSRect {
        var f = self
        f.origin.x = Swift.max(v.minX, Swift.min(f.minX, v.maxX - f.width))
        f.origin.y = Swift.max(v.minY, Swift.min(f.minY, v.maxY - f.height))
        return f
    }
}
