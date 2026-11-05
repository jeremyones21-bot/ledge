import AppKit
import SwiftUI
import Combine
import Quartz

/// The floating shelf: a non-activating panel that takes drops, drags its items out,
/// docks to screen edges and snaps into place.
final class ShelfWindow: NSPanel, NSDraggingSource, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    let shelf: Shelf
    private var hosting: NSHostingView<ShelfRootView>!
    private var bag = Set<AnyCancellable>()
    private var undockedFrame: NSRect?
    private var peeking = false
    private var outsideClickMonitor: Any?
    private var draggedItems: [ShelfItem] = []
    /// Where the overflow button is, for the Action Menu shortcut (window coordinates).
    var actionMenuAnchor: NSPoint?

    static let peek: CGFloat = 18

    init(shelf: Shelf, frame: NSRect) {
        self.shelf = shelf
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        isMovable = true
        animationBehavior = .utilityWindow
        becomesKeyOnlyIfNeeded = false
        applySpaces()

        let container = ShelfContainerView(window: self)
        container.frame = NSRect(origin: .zero, size: frame.size)
        container.autoresizingMask = [.width, .height]
        let root = ShelfRootView(shelf: shelf, window: self)
        hosting = NSHostingView(rootView: root)
        hosting.safeAreaRegions = []
        hosting.sizingOptions = []
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        contentView = container
        lockSize(for: shelf.mode)

        shelf.$mode.dropFirst().sink { [weak self] m in DispatchQueue.main.async { self?.modeChanged(m) } }.store(in: &bag)
        shelf.$panel.removeDuplicates().dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.fitToContent() } }.store(in: &bag)
        shelf.$keepInSpace.dropFirst().sink { [weak self] _ in DispatchQueue.main.async { self?.applySpaces() } }.store(in: &bag)
        shelf.objectWillChange.sink { ShelfManager.shared.scheduleSave() }.store(in: &bag)
    }

    override var canBecomeKey: Bool { true }

    func animateFrame(_ f: NSRect, _ s: Motion.Spring) { FrameSpring.animate(self, to: f, s) }

    func animateFrame(_ f: NSRect, _ m: Motion.Timing) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = m.duration
            ctx.timingFunction = m.curve
            animator().setFrame(f, display: true)
        }
    }
    /// Docking parks most of the shelf off screen; AppKit would otherwise pull it back on.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeMain: Bool { false }

    /// Frame to remember: the undocked position.
    var restingFrame: NSRect { shelf.docked != nil ? (undockedFrame ?? frame) : frame }

    func teardown() {
        noteInteraction()
        cancelRetraction()
        if ActionDock.current?.shelfWindow === self { ActionDock.dismiss() }
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m) }
        outsideClickMonitor = nil
        if QLPreviewPanel.sharedPreviewPanelExists(), QLPreviewPanel.shared().isVisible,
           QLPreviewPanel.shared().dataSource === self { QLPreviewPanel.shared().orderOut(nil) }
        bag.removeAll()
        orderOut(nil)
    }

    private func applySpaces() {
        collectionBehavior = shelf.keepInSpace ? [.fullScreenAuxiliary, .managed] : [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    override func resignKey() {
        super.resignKey()
        shelf.isKey = false
        shelf.showRecentActions = false
    }

    /// AppKit redraws Liquid Glass lighter and flatter when a window becomes active, so a shelf
    /// changed look the moment it was clicked. Shelves keep the inactive glass in both states.
    @objc func _hasActiveAppearance() -> Bool { false }
    @objc func _hasActiveAppearanceIgnoringKeyFocus() -> Bool { false }

    override func becomeKey() {
        super.becomeKey()
        shelf.isKey = true
        ShelfManager.shared.noteActive(self)
    }

    // MARK: Size

    private func lockSize(for mode: Shelf.Mode) {
        if mode == .detail && shelf.panel == nil {
            minSize = NSSize(width: 260, height: 260)
            maxSize = NSSize(width: 1200, height: 1200)
        } else {
            minSize = frame.size
            maxSize = frame.size
        }
    }

    private func modeChanged(_ m: Shelf.Mode) {
        if m == .detail, shelf.docked != nil { undock() }
        installOutsideClickMonitor(m == .detail)
        if shelf.docked != nil { return }
        resize(to: m == .detail ? ShelfManager.detailSize : ShelfManager.shelfSize)
    }

    /// Grows the shelf for an in-shelf panel (an action's options, Customize, the command bar).
    func fitToContent() {
        if shelf.docked != nil { return }  // a docked shelf keeps its parked frame
        if shelf.panel == nil {
            resize(to: shelf.mode == .detail ? ShelfManager.detailSize : ShelfManager.shelfSize)
            return
        }
        let panelWidth = panelWidthFor(shelf.panel)
        // Measure the panel on its own; the window's hosting view doesn't size itself.
        let measure = NSHostingController(rootView: PanelView(shelf: shelf, panel: shelf.panel!, window: self)
            .frame(width: panelWidth).fixedSize(horizontal: false, vertical: true))
        let fit = measure.sizeThatFits(in: NSSize(width: panelWidth, height: 2000))
        resize(to: NSSize(width: max(panelWidth, fit.width), height: min(max(200, fit.height), 640)))
    }

    func resize(to size: NSSize) {
        var f = frame
        f.origin.y = f.maxY - size.height
        f.size = size
        if let v = (screen ?? NSScreen.main)?.visibleFrame { f = f.clamped(to: v) }
        minSize = NSSize(width: 100, height: 100)
        maxSize = NSSize(width: 4000, height: 4000)
        // Opening the detail view or an action's options pushes (PopFromView spring); going back pops.
        let pushing = shelf.mode == .detail || shelf.panel != nil
        animateFrame(f, pushing ? Motion.push : Motion.pop)
        lockSize(for: shelf.mode)
    }

    private func installOutsideClickMonitor(_ on: Bool) {
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
        guard on else { return }
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, Prefs.autoCloseDetail, self.shelf.mode == .detail, self.shelf.panel == nil else { return }
            if !NSMouseInRect(NSEvent.mouseLocation, self.frame, false) { self.shelf.mode = .stack }
        }
    }

    // MARK: Moving, snapping, docking

    /// Called from the header's drag handle.
    func dragWindow(with event: NSEvent) {
        cancelRetraction()  // moving the shelf yourself counts as interacting with it
        if shelf.docked != nil { shelf.docked = nil; undockedFrame = nil; peeking = false }
        performDrag(with: event)
        if Prefs.snap && !NSEvent.modifierFlags.contains(.command) { snap() }
        if ActionDock.current?.shelfWindow === self { ActionDock.current?.layoutBelowShelf() }
        ShelfManager.shared.scheduleSave()
    }

    func snap() {
        guard let v = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let t: CGFloat = 18, gap: CGFloat = 8
        var f = frame
        if abs(f.minX - v.minX) < t { f.origin.x = v.minX }
        if abs(f.maxX - v.maxX) < t { f.origin.x = v.maxX - f.width }
        if abs(f.minY - v.minY) < t { f.origin.y = v.minY }
        if abs(f.maxY - v.maxY) < t { f.origin.y = v.maxY - f.height }
        for o in ShelfManager.shared.windows where o !== self && o.isVisible && o.shelf.docked == nil {
            let g = o.frame
            let vOverlap = f.maxY > g.minY - t && f.minY < g.maxY + t
            let hOverlap = f.maxX > g.minX - t && f.minX < g.maxX + t
            if vOverlap {
                if abs(f.minX - (g.maxX + gap)) < t { f.origin.x = g.maxX + gap }
                if abs(f.maxX - (g.minX - gap)) < t { f.origin.x = g.minX - gap - f.width }
                if abs(f.maxY - g.maxY) < t { f.origin.y = g.maxY - f.height }
            }
            if hOverlap {
                if abs(f.maxY - (g.minY - gap)) < t { f.origin.y = g.minY - gap - f.height }
                if abs(f.minY - (g.maxY + gap)) < t { f.origin.y = g.maxY + gap }
                if abs(f.minX - g.minX) < t { f.origin.x = g.minX }
            }
        }
        if f != frame { animateFrame(f.clamped(to: v), Motion.move) }
    }

    func edgeDoubleClicked() {
        switch Prefs.doubleClickEdge {
        case .dock: shelf.docked == nil ? dock(nil) : undock()
        case .retract: retract()
        case .none: break
        }
    }

    func dock(_ edge: DockEdge?) {
        guard let v = (screen ?? NSScreen.main)?.visibleFrame else { return }
        if shelf.panel != nil { shelf.panel = nil }
        if shelf.mode == .detail { shelf.mode = .stack }
        if shelf.docked == nil {
            // Remember where the compact shelf sat (top-left anchored), even if docking from the detail view.
            undockedFrame = NSRect(x: frame.minX, y: frame.maxY - ShelfManager.shelfSize.height,
                                   width: ShelfManager.shelfSize.width, height: ShelfManager.shelfSize.height)
        }
        let e = edge ?? (frame.midX < v.midX ? .left : .right)
        shelf.docked = e
        peeking = false
        animateFrame(dockedFrame(e, peek: false), Motion.move)
        armHoverWhenPointerLeaves()
        ShelfManager.shared.scheduleSave()
    }

    func undock() {
        guard shelf.docked != nil else { return }
        shelf.docked = nil
        peeking = false
        let v = (screen ?? NSScreen.main)?.visibleFrame ?? frame
        let base = undockedFrame ?? dockedFrame(.left, peek: true)
        undockedFrame = nil
        animateFrame(base.clamped(to: v), Motion.move)
        ShelfManager.shared.scheduleSave()
    }

    private func dockedFrame(_ e: DockEdge, peek out: Bool) -> NSRect {
        let v = (screen ?? NSScreen.main)?.visibleFrame ?? frame
        var f = frame
        f.size = ShelfManager.shelfSize
        f.origin.y = max(v.minY, min(f.minY, v.maxY - f.height))
        switch e {
        case .left: f.origin.x = out ? v.minX : v.minX - f.width + Self.peek
        case .right: f.origin.x = out ? v.maxX - f.width : v.maxX - Self.peek
        }
        return f
    }

    /// Hover only slides a docked shelf out once the pointer has left it after docking;
    /// otherwise the pointer that clicked "Dock to Edge" pops it straight back out.
    private(set) var hoverArmed = true

    private func armHoverWhenPointerLeaves() {
        hoverArmed = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, self.shelf.docked != nil else { return }
            if NSMouseInRect(NSEvent.mouseLocation, self.frame, false) {
                self.armHoverWhenPointerLeaves()
            } else {
                self.hoverArmed = true
            }
        }
    }

    /// Slides a docked shelf out while the pointer (`hover`) or a drag is over its visible sliver.
    func setPeeking(_ out: Bool, hover: Bool = false) {
        guard let e = shelf.docked, peeking != out else { return }
        if out && hover {
            guard hoverArmed else { return }
            // Only the sliver on screen counts, not the off-screen part of the window.
            let sliver = dockedFrame(e, peek: false).intersection((screen ?? NSScreen.main)?.frame ?? frame)
            guard NSMouseInRect(NSEvent.mouseLocation, sliver.insetBy(dx: -2, dy: 0), false) else { return }
        }
        peeking = out
        animateFrame(dockedFrame(e, peek: out), Motion.move)
    }

    /// Brings a docked or hidden shelf into view.
    func reveal() {
        if shelf.docked != nil { undock() }
    }

    func mouseLeft() {
        guard shelf.docked != nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, !NSMouseInRect(NSEvent.mouseLocation, self.frame, false) else { return }
            self.setPeeking(false)
        }
    }

    // MARK: Dropping in

    func accept(_ pb: NSPasteboard, source: Any?) -> Bool {
        if let src = source as? ShelfWindow, src === self { return false }
        let items = PasteboardReader.read(pb) { [weak self] promised in
            guard let self else { return }
            if self.shelf.add(promised) == 0, !promised.isEmpty { self.shelf.flash(L.alreadyPresent) }
            self.afterDrop()
        }
        if items.isEmpty { return pb.canReadObject(forClasses: [NSFilePromiseReceiver.self], options: nil) }
        if shelf.add(items) == 0 { shelf.flash(L.alreadyPresent) }
        afterDrop()
        return true
    }

    private func afterDrop() {
        // Instant Actions are for the first drop only; once the shelf has files the bolt goes.
        if ActionDock.current?.shelfWindow === self { ActionDock.dismiss() }
        shelf.drops += 1
        if shelf.drops == 1, Prefs.retract, shelf.createdByGesture {
            scheduleRetraction()
        } else if shelf.docked != nil {
            mouseLeft()
        }
    }

    // MARK: Retraction ("Retract after first drop")

    private var retractMonitors: [Any] = []
    private var retractObserver: NSObjectProtocol?

    func scheduleRetraction() {
        cancelRetraction()
        let check: (NSEvent?) -> Void = { [weak self] _ in
            guard let self else { return }
            if NSMouseInRect(NSEvent.mouseLocation, self.frame, false) {
                self.cancelRetraction()  // "User has interacted with the window, will cancel retractor"
            } else {
                self.retract()
            }
        }
        retractMonitors = [
            NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { check($0) } as Any,
            NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { e in check(e); return e } as Any,
        ]
        retractObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if app?.processIdentifier != ProcessInfo.processInfo.processIdentifier { self?.retract() }
        }
    }

    func cancelRetraction() {
        retractMonitors.forEach(NSEvent.removeMonitor)
        retractMonitors = []
        if let o = retractObserver { NSWorkspace.shared.notificationCenter.removeObserver(o) }
        retractObserver = nil
    }

    func retract() {
        // Not while something is being dragged or the shelf is busy with a panel or popover.
        guard !DragMonitor.shared.dragging, shelf.panel == nil, !shelf.showCustomize, shelf.docked == nil else { return }
        cancelRetraction()
        if shelf.mode == .detail { shelf.mode = .stack }
        guard let v = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let m: CGFloat = 12
        var f = NSRect(x: v.minX + m, y: v.maxY - m - frame.height, width: frame.width, height: frame.height)
        // Stack below shelves already parked there.
        while ShelfManager.shared.windows.contains(where: { $0 !== self && abs($0.frame.minX - f.minX) < 4 && abs($0.frame.maxY - f.maxY) < 4 }) {
            f.origin.y -= frame.height + 8
        }
        animateFrame(f.clamped(to: v), Motion.move)
        ShelfManager.shared.scheduleSave()
    }

    // MARK: Dragging out

    /// Set once an outbound drag has left the shelf (for "Keep open").
    var ownDragLeft = false

    func beginDrag(_ items: [ShelfItem], event: NSEvent, from view: NSView) {
        ownDragLeft = false
        guard !items.isEmpty else { return }
        draggedItems = items
        let p = view.convert(event.locationInWindow, from: nil)
        let dragging: [NSDraggingItem] = items.prefix(50).enumerated().map { i, item in
            let d = NSDraggingItem(pasteboardWriter: item.pasteboardWriter)
            let img = item.thumbnail ?? item.icon
            let s: CGFloat = 64
            let off = CGFloat(min(i, 4)) * 4
            d.setDraggingFrame(NSRect(x: p.x - s / 2 + off, y: p.y - s / 2 - off, width: s, height: s), contents: img)
            return d
        }
        // Items past the first 50 still go along, without their own drag image.
        let rest = items.dropFirst(50).map { item -> NSDraggingItem in
            let d = NSDraggingItem(pasteboardWriter: item.pasteboardWriter)
            d.setDraggingFrame(NSRect(x: p.x, y: p.y, width: 1, height: 1), contents: nil)
            return d
        }
        let session = view.beginDraggingSession(with: dragging + rest, event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .pile
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        if context == .withinApplication { return .copy }
        return Prefs.alwaysCopy ? [.copy] : [.copy, .move, .generic, .link, .delete]
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        let items = draggedItems
        draggedItems = []
        let keepOpen = shelf.keepOpenHint
        shelf.keepOpenHint = false
        guard operation != [] else { return }
        // A file that left its place (moved, trashed) leaves the shelf too.
        let gone = items.filter { $0.kind == .file && !$0.exists }
        if !gone.isEmpty { shelf.remove(gone) }
        guard !shelf.pinned, !keepOpen else { return }
        switch Prefs.outboundDrag {
        case .close: ShelfManager.shared.close(self)
        case .automatic: if !gone.isEmpty && shelf.items.isEmpty { ShelfManager.shared.close(self) }
        case .open: if shelf.items.isEmpty && !gone.isEmpty { ShelfManager.shared.close(self) }
        }
    }

    // MARK: Keys

    /// Holding ⌥ on the active shelf shows its Recent Actions.
    override func flagsChanged(with event: NSEvent) {
        let only = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option
        let show = only && !shelf.items.isEmpty && shelf.panel == nil && !Prefs.recentActions.isEmpty
        if shelf.showRecentActions != show { shelf.showRecentActions = show }
        super.flagsChanged(with: event)
    }

    // MARK: Idle dismissal

    private var idleTimer: Timer?
    private var interacted = false

    func startIdleTimer() {
        idleTimer?.invalidate()
        guard !interacted else { return }
        idleTimer = Timer.scheduledTimer(withTimeInterval: 4, repeats: false) { [weak self] _ in self?.idleFired() }
    }

    func noteInteraction() {
        interacted = true
        idleTimer?.invalidate()
        idleTimer = nil
    }

    private func idleFired() {
        guard !interacted, shelf.items.isEmpty, !shelf.pinned, shelf.docked == nil, shelf.panel == nil,
              shelf.share == nil, ShelfManager.shared.windows.contains(self) else { return }
        // Not mid-drag, and not while the bolt is open under it: check again shortly.
        if DragMonitor.shared.dragging || ActionDock.current?.shelfWindow === self {
            idleTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in self?.idleFired() }
            return
        }
        Log.write("Empty shelf closed after 4 s without interaction")
        ShelfManager.shared.close(self)
    }

    override func sendEvent(_ event: NSEvent) {
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown].contains(event.type) { noteInteraction() }
        if event.type == .keyDown {
            let editing = firstResponder is NSTextView
            if event.keyCode == 53, !editing || shelf.panel != nil { // Escape
                if shelf.panel != nil { shelf.panel = nil } else if shelf.mode == .detail { shelf.mode = .stack }
                return
            }
            if !editing, shelf.panel == nil, let a = Keys.shared.shelfAction(for: event) {
                perform(a)
                return
            }
        }
        super.sendEvent(event)
    }

    func perform(_ a: KeyAction) {
        switch a {
        case .close: ShelfManager.shared.close(self)
        case .quickLook: toggleQuickLook()
        case .dock: shelf.docked == nil ? dock(nil) : undock()
        case .dockLeft: dock(.left)
        case .dockRight: dock(.right)
        case .commandBar: shelf.panel = ActionPanel(kind: .commandBar, items: shelf.targetItems)
        case .clearContents:
            if shelf.mode == .detail && !shelf.selection.isEmpty { shelf.remove(shelf.selectedItems) } else { shelf.remove(shelf.items) }
        case .copyContents:
            let items = shelf.targetItems
            guard !items.isEmpty else { return }
            PasteboardReader.write(items, to: .general)
            shelf.flash(L.copiedItems(items.count))
        case .pasteContents: pasteFromClipboard()
        case .actionMenu: showActionMenu()
        case .openDetailView: if !shelf.items.isEmpty { shelf.mode = shelf.mode == .detail ? .stack : .detail }
        default: ShelfManager.shared.perform(a)
        }
    }

    func pasteFromClipboard() {
        let items = PasteboardReader.read(.general) { [weak self] p in _ = self?.shelf.add(p) }
        let n = shelf.add(items)
        if n > 0 { shelf.flash(L.addedItems(n)) } else if !items.isEmpty { shelf.flash(L.alreadyPresent) }
    }

    func showActionMenu() {
        guard let view = contentView else { return }
        let menu = Menus.shelfMenu(for: self)
        let p = actionMenuAnchor ?? NSPoint(x: view.bounds.maxX - 30, y: view.bounds.maxY - 34)
        menu.popUp(positioning: nil, at: p, in: view)
    }

    // MARK: Quick Look

    private var previewItems: [URL] { shelf.targetItems.compactMap(\.url) }

    func toggleQuickLook() {
        let p = QLPreviewPanel.shared()!
        if p.isVisible { p.orderOut(nil); return }
        guard !previewItems.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        makeKey()
        p.makeKeyAndOrderFront(nil)
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }
    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }
    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }
    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { previewItems.count }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! { previewItems[index] as NSURL }
}

/// Content view: takes drops anywhere on the shelf and tracks the pointer for docked shelves.
final class ShelfContainerView: NSView {
    weak var shelfWindow: ShelfWindow?

    init(window: ShelfWindow) {
        shelfWindow = window
        super.init(frame: .zero)
        registerForDraggedTypes(PasteboardReader.readableTypes)
        wantsLayer = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    /// ⌘-shortcuts reach key equivalents before `sendEvent`, so shelf shortcuts like ⌘W, ⌘C
    /// and ⌘K are caught here first.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard let w = shelfWindow, w.isKeyWindow, w.shelf.panel == nil, !(w.firstResponder is NSTextView),
              let a = Keys.shared.shelfAction(for: event) else { return super.performKeyEquivalent(with: event) }
        w.perform(a)
        return true
    }
    override func mouseEntered(with event: NSEvent) { shelfWindow?.setPeeking(true, hover: true) }
    override func mouseExited(with event: NSEvent) { shelfWindow?.mouseLeft() }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if let w = shelfWindow, (sender.draggingSource as? ShelfWindow) === w {
            // The shelf's own items, dragged out and back over it: keep it open after this drag.
            if w.ownDragLeft { w.shelf.keepOpenHint = true }
            return []
        }
        guard let w = shelfWindow, (sender.draggingSource as? ShelfWindow) !== w else { return [] }
        w.noteInteraction()
        w.setPeeking(true)
        w.shelf.isDropTarget = true
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let w = shelfWindow, (sender.draggingSource as? ShelfWindow) !== w else { return [] }
        return .copy
    }
    override func draggingExited(_ sender: NSDraggingInfo?) {
        if let w = shelfWindow, (sender?.draggingSource as? ShelfWindow) === w { w.ownDragLeft = true }
        shelfWindow?.shelf.isDropTarget = false
        shelfWindow?.mouseLeft()
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let w = shelfWindow else { return false }
        w.shelf.isDropTarget = false
        return w.accept(sender.draggingPasteboard, source: sender.draggingSource)
    }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { shelfWindow?.shelf.isDropTarget = false }
}
