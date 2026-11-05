import AppKit
import SwiftUI

enum InstantActions {
    static let defaultIDs = ["share:AirDrop", "share:Messages", "share:Mail", "img_convert"]

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: PK.instantEnabled) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: PK.instantEnabled) }
    }
    /// preferences.instant-actions.after-success: close the shelf (default) or keep it open.
    static var closeShelfAfterSuccess: Bool {
        get { UserDefaults.standard.object(forKey: PK.instantClose) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: PK.instantClose) }
    }
    static var ids: [String] {
        get { UserDefaults.standard.stringArray(forKey: PK.instantActions) ?? defaultIDs }
        set { UserDefaults.standard.set(newValue, forKey: PK.instantActions) }
    }
    static var actions: [Action] { ids.compactMap(action).map(withIcon) }

    /// preferences.instant-actions.change-icon: a picture chosen for an action replaces its icon.
    static func icon(_ id: String) -> NSImage? {
        guard let p = UserDefaults.standard.string(forKey: "InstantActionIcon.\(id)") else { return nil }
        return NSImage(contentsOfFile: p)
    }
    static func setIcon(_ url: URL?, for id: String) {
        guard let url else { UserDefaults.standard.removeObject(forKey: "InstantActionIcon.\(id)"); return }
        // Keep a copy so moving the original doesn't break it.
        let dir = Dirs.ensure(Dirs.support.appendingPathComponent("Icons", isDirectory: true))
        let dest = dir.appendingPathComponent("\(abs(id.hashValue)).\(url.pathExtension)")
        try? FileManager.default.removeItem(at: dest)
        try? FileManager.default.copyItem(at: url, to: dest)
        UserDefaults.standard.set(dest.path, forKey: "InstantActionIcon.\(id)")
    }
    static func withIcon(_ a: Action) -> Action {
        guard let img = icon(a.id) else { return a }
        var b = Action(id: a.id, title: a.title, image: img, op: nil, shareTitle: a.shareTitle, cloud: a.cloud, custom: a.custom, script: a.script)
        if a.op != nil { b = Action(id: a.id, title: a.title, image: img, op: a.op, shareTitle: a.shareTitle, cloud: a.cloud, custom: a.custom, script: a.script) }
        return b
    }

    static func closeAfterUpload(_ shelf: Shelf) {
        guard shelf.closeAfterShare else { return }
        shelf.closeAfterShare = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            guard let w = ShelfManager.shared.windows.first(where: { $0.shelf === shelf }),
                  shelf.items.isEmpty, !shelf.pinned else { return }
            ShelfManager.shared.close(w)
        }
    }

    static func adoptConfiguredServices() {
        for svc in CloudService.allCases where svc != .icloud && svc.isAvailable {
            let flag = "InstantActionAdopted.\(svc.rawValue)"
            guard !UserDefaults.standard.bool(forKey: flag) else { continue }
            UserDefaults.standard.set(true, forKey: flag)
            let id = "cloud:\(svc.rawValue)"
            if !ids.contains(id) { ids = ids + [id] }
        }
    }

    struct Action: Identifiable {
        let id: String
        let title: String
        let image: NSImage
        let op: FileOp?
        let shareTitle: String?
        var cloud: CloudService? = nil
        var custom: CustomAction? = nil
        var script: CustomScript? = nil
    }

    static func action(_ id: String) -> Action? {
        if id.hasPrefix("script:") {
            guard let sc = CustomScripts.find(id), sc.isAccessible else { return nil }
            return Action(id: id, title: sc.name, image: icon(id) ?? tile(sc.isWorkflow ? "gearshape.2" : "terminal"), op: nil, shareTitle: nil, script: sc)
        }
        if id.hasPrefix("custom:") {
            guard let ca = CustomActions.find(id) else { return nil }
            return Action(id: id, title: ca.name, image: tile(ca.template.op.symbol), op: nil, shareTitle: nil, custom: ca)
        }
        if id.hasPrefix("cloud:") {
            // Only services that are set up; others are hidden rather than shown dead.
            guard let svc = CloudService(rawValue: String(id.dropFirst(6))), svc.isAvailable else { return nil }
            return Action(id: id, title: svc.actionTitle, image: svc.logoTile, op: nil, shareTitle: nil, cloud: svc)
        }
        if id.hasPrefix("share:") {
            let title = String(id.dropFirst(6))
            guard let svc = shareServices().first(where: { $0.title == title }) else { return nil }
            return Action(id: id, title: svc.title, image: svc.image, op: nil, shareTitle: svc.title)
        }
        guard let op = FileOp.find(id) else { return nil }
        return Action(id: id, title: op.title, image: tile(op.symbol), op: op, shareTitle: nil)
    }

    static func cloudColor(_ s: CloudService) -> NSColor {
        switch s {
        case .icloud: .systemBlue
        case .s3: .systemOrange
        case .dropbox: NSColor(srgbRed: 0, green: 0.38, blue: 1, alpha: 1)
        case .googleDrive: .systemGreen
        case .oneDrive: NSColor(srgbRed: 0.05, green: 0.45, blue: 0.85, alpha: 1)
        case .imgur: NSColor(srgbRed: 0.11, green: 0.73, blue: 0.4, alpha: 1)
        }
    }

    static func tile(_ symbol: String, color: NSColor? = nil) -> NSImage {
        NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in
            let bg = NSBezierPath(roundedRect: r.insetBy(dx: 4, dy: 4), xRadius: 14, yRadius: 14)
            if let color {
                NSGradient(starting: color.blended(withFraction: 0.15, of: .white) ?? color, ending: color)?.draw(in: bg, angle: -90)
            } else {
                NSGradient(starting: NSColor(white: 0.62, alpha: 1), ending: NSColor(white: 0.48, alpha: 1))?.draw(in: bg, angle: -90)
            }
            guard let sym = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 28, weight: .semibold)) else { return true }
            let white = NSImage(size: sym.size, flipped: false) { sr in
                sym.draw(in: sr)
                NSColor.white.set()
                sr.fill(using: .sourceAtop)
                return true
            }
            white.draw(in: NSRect(x: r.midX - sym.size.width / 2, y: r.midY - sym.size.height / 2,
                                  width: sym.size.width, height: sym.size.height))
            return true
        }
    }

    /// System share services available for files (AirDrop, Mail, Messages, Notes, …).
    static func shareServices() -> [NSSharingService] {
        let probe = Dirs.temporary.appendingPathComponent("Ledge.txt")
        if !FileManager.default.fileExists(atPath: probe.path) { try? "Ledge".write(to: probe, atomically: true, encoding: .utf8) }
        return NSSharingService.sharingServices(forItems: [probe as NSURL])
    }

    /// The "Add New..." picker (preferences.instant-actions.picker.category.*).
    static func catalog() -> [(String, [Action])] {
        let share = shareServices().map { Action(id: "share:\($0.title)", title: $0.title, image: $0.image, op: nil, shareTitle: $0.title) }
        func ops(_ cat: OpCategory) -> [Action] {
            FileOp.all.filter { $0.category == cat && $0.id != "file_op_singleRename" }.compactMap { action($0.id) }
        }
        // preferences.instant-actions.picker.category.cloud: connected services only.
        let cloud = CloudService.allCases.compactMap { action("cloud:\($0.rawValue)") }
        let customs = CustomActions.all.compactMap { action($0.instantID) }
        let scripts = CustomScripts.all.compactMap { action($0.instantID) }
        return [("Share Actions", share), ("Cloud Actions", cloud), ("Custom Actions", customs), ("Custom Scripts", scripts), ("Image Actions", ops(.image)), ("Text Actions", ops(.text)),
                ("Other Actions", ops(.general) + ops(.pdf))].filter { !$0.1.isEmpty }
    }

    /// Whether `a` can act on files of these kinds (for dimming rows during the drag).
    static func applies(_ a: Action, to urls: [URL]) -> Bool {
        if let c = a.cloud { return c.accepts(urls.map { ShelfItem(file: $0) }) }
        if let ca = a.custom { return ca.applies(urls.map { ShelfItem(file: $0) }) }
        if a.script != nil { return !urls.isEmpty }
        guard let op = a.op else { return true }
        return op.applies(urls.map { ShelfItem(file: $0) })
    }

    /// Performs `a` on dropped `items` for the shelf the dock belongs to.
    static func run(_ a: Action, items: [ShelfItem], shelf w: ShelfWindow?) {
        guard !items.isEmpty else {
            w?.shelf.flash("Failed to perform the operation because there are no files or the files are not accessible by \(L.app)")
            return
        }
        // A drop on an action counts as the shelf's drop, so it isn't treated as "put back".
        w?.shelf.drops += 1
        func finished(_ ok: Bool) {
            guard ok, closeShelfAfterSuccess, let w, w.shelf.items.isEmpty, !w.shelf.pinned,
                  w.shelf.panel == nil, ShelfManager.shared.windows.contains(w) else { return }
            ShelfManager.shared.close(w)
        }
        if let sc = a.script {
            sc.perform(items, shelf: w?.shelf)
            return
        }
        if let ca = a.custom {
            guard ca.applies(items) else {
                w?.shelf.flash("The operation cannot be performed with this type of files")
                return
            }
            ca.run(items, shelf: w?.shelf, completion: finished)
            return
        }
        if let svc = a.cloud, let w {
            guard svc.accepts(items) else {
                w.shelf.flash("The operation cannot be performed with this type of files")
                return
            }
            // Same as the menu: the options sheet if "Ask me for each upload" is on, then the upload
            // with its progress and "Link copied to clipboard"; the shelf closes after success.
            w.shelf.closeAfterShare = closeShelfAfterSuccess
            CloudShare.begin(svc, items: items, shelf: w.shelf, window: w)
            return
        }
        if let title = a.shareTitle {
            let objects = items.map(Menus.shareObject)
            let svc = NSSharingService.sharingServices(forItems: objects).first { $0.title == title }
            guard let svc, svc.canPerform(withItems: objects) else {
                w?.shelf.flash("The operation cannot be performed with this type of files")
                return
            }
            svc.perform(withItems: objects)
            finished(true)
            return
        }
        guard let op = a.op else { return }
        guard op.applies(items) else {
            w?.shelf.flash("The operation cannot be performed with this type of files")
            return
        }
        if op.id == "img_redact" {
            RedactEditor.open(items[0], shelf: w?.shelf)
            return
        }
        if op.configurable, let w {
            // Options open in the shelf; the files stay off it, as with any Instant Action.
            w.shelf.panel = ActionPanel(kind: .configure(op.id), items: items, instant: true)
            w.orderFrontRegardless()
            w.makeKey()
        } else {
            Operations.run(op, items: items, config: OpConfig(), shelf: w?.shelf, completion: finished)
        }
    }
}

// MARK: - The dock window

final class ActionDockModel: ObservableObject {
    @Published var expanded = false
    @Published var hover: Int?
    @Published var actions: [InstantActions.Action] = []
    @Published var applicable: Set<String> = []
}

/// The bolt under a new shelf; a drag over it expands it into the list of Instant Actions.
final class ActionDock: NSPanel {
    static private(set) var current: ActionDock?
    let model = ActionDockModel()
    var observers: [NSObjectProtocol] = []
    private(set) weak var shelfWindow: ShelfWindow?

    // From the recording (frames 7.0–8.2 s): the bolt fans out into a row of round glass
    // buttons the width of the shelf, about 12 pt below it; the hovered one turns blue.
    static let gap: CGFloat = 12
    static let boltSize: CGFloat = 36
    static let button: CGFloat = 36

    static func show(below w: ShelfWindow) {
        guard InstantActions.enabled, w.shelf.items.isEmpty, w.shelf.docked == nil else { return }
        current?.close()
        let dock = ActionDock(shelf: w)
        current = dock
        dock.layoutBelowShelf()
        // Recording 6.10–6.15 s: the bolt fades in about 0.1 s after the shelf.
        dock.alphaValue = 0
        dock.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.1
            dock.animator().alphaValue = 1
        }
        // A child window moves with the shelf, including while it is being dragged.
        w.addChildWindow(dock, ordered: .above)
        dock.observers = [NSWindow.didMoveNotification, NSWindow.didResizeNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { [weak dock] _ in
                dock?.layoutBelowShelf()
            }
        }
    }

    static func dismiss(after delay: TimeInterval = 0) {
        guard let d = current else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            guard current === d else { return }
            d.shelfWindow?.shelf.instantHoverTitle = nil
            d.observers.forEach(NotificationCenter.default.removeObserver)
            d.observers = []
            d.shelfWindow?.removeChildWindow(d)
            d.orderOut(nil)
            current = nil
        }
    }

    init(shelf w: ShelfWindow) {
        shelfWindow = w
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isFloatingPanel = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        model.actions = InstantActions.actions
        let drop = ActionDockDropView(dock: self)
        let host = NSHostingView(rootView: ActionDockView(model: model, spacing: { [weak self] in self?.spacing ?? 12 }))
        host.safeAreaRegions = []
        host.sizingOptions = []
        host.autoresizingMask = [.width, .height]
        drop.addSubview(host)
        contentView = drop
    }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Spacing that spreads the buttons across the shelf's width (at most 22 pt apart).
    var spacing: CGFloat {
        let n = CGFloat(model.actions.count)
        guard n > 1 else { return 0 }
        return min(22, max(8, (ShelfManager.shelfSize.width - n * Self.button) / (n - 1)))
    }

    var expandedSize: NSSize {
        let n = CGFloat(max(1, model.actions.count))
        let w = n * Self.button + (n - 1) * spacing
        return NSSize(width: max(w, ShelfManager.shelfSize.width), height: Self.button)
    }

    /// Centered under the shelf, top-anchored so the list grows downward.
    func layoutBelowShelf() {
        guard let w = shelfWindow else { return }
        // A docked or detail-mode shelf has no Instant Actions.
        if w.shelf.docked != nil || w.shelf.mode != .stack || !w.shelf.items.isEmpty { ActionDock.dismiss(); return }
        // Always row-sized: the buttons fan out from the bolt in place, so the window doesn't change.
        let size = expandedSize
        let top = w.frame.minY - Self.gap
        var f = NSRect(x: w.frame.midX - size.width / 2, y: top - size.height, width: size.width, height: size.height)
        // Not enough room below: put it above the shelf instead.
        if let v = (w.screen ?? NSScreen.main)?.visibleFrame, f.minY < v.minY {
            f.origin.y = w.frame.maxY + Self.gap
        }
        setFrame(f, display: true, animate: false)  // SwiftUI animates the buttons fanning out
        contentView?.subviews.first?.frame = NSRect(origin: .zero, size: f.size)
    }

    func expand(urls: [URL]) {
        model.applicable = Set(model.actions.filter { InstantActions.applies($0, to: urls) }.map(\.id))
        guard !model.expanded else { return }
        model.expanded = true
    }

    /// Button under a point in the dock's content view (left to right).
    func row(at p: NSPoint) -> Int? {
        guard model.expanded, let width = contentView?.bounds.width else { return nil }
        let n = CGFloat(model.actions.count)
        let total = n * Self.button + (n - 1) * spacing
        let x = p.x - (width - total) / 2 + spacing / 2
        guard x >= 0 else { return nil }
        let i = Int(x / (Self.button + spacing))
        return model.actions.indices.contains(i) ? i : nil
    }

    func setHover(_ i: Int?) {
        guard model.hover != i else { return }
        model.hover = i
        // The shelf shows the name of the action under the pointer ("Mail") in place of "Drop files here".
        shelfWindow?.shelf.instantHoverTitle = i.map { model.actions[$0].title }
    }
}

final class ActionDockDropView: NSView {
    weak var dock: ActionDock?
    init(dock: ActionDock) {
        self.dock = dock
        super.init(frame: .zero)
        registerForDraggedTypes(PasteboardReader.readableTypes)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func urls(_ info: NSDraggingInfo) -> [URL] {
        (info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { draggingUpdated(sender) }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard let dock else { return [] }
        if !dock.model.expanded {
            // Opens when the files are over the bolt itself, not the empty space beside it.
            let p = convert(sender.draggingLocation, from: nil)
            guard hypot(p.x - bounds.midX, p.y - bounds.midY) <= ActionDock.boltSize / 2 + 6 else { return [] }
            dock.expand(urls: urls(sender))
        }
        let i = dock.row(at: convert(sender.draggingLocation, from: nil))
        dock.setHover(i)
        guard let i, dock.model.applicable.contains(dock.model.actions[i].id) else { return [] }
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { dock?.setHover(nil) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let dock, let i = dock.row(at: convert(sender.draggingLocation, from: nil)) else { return false }
        let action = dock.model.actions[i]
        let shelf = dock.shelfWindow
        dock.setHover(nil)
        let items = PasteboardReader.read(sender.draggingPasteboard) { promised in
            InstantActions.run(action, items: promised, shelf: shelf)
        }
        ActionDock.dismiss()
        if !items.isEmpty { InstantActions.run(action, items: items, shelf: shelf) }
        return true
    }
}

struct ActionDockView: View {
    @ObservedObject var model: ActionDockModel
    let spacing: () -> CGFloat

    /// Measured from the recording at 60 fps (7.10–7.40 s): the buttons slide out sideways from the
    /// bolt, reach their places in about 0.1 s, overshoot a little and settle by about 0.3 s.
    static let fan = Animation.spring(response: 0.3, dampingFraction: 0.7)

    var body: some View {
        let n = CGFloat(model.actions.count)
        let s = spacing()
        let total = n * ActionDock.button + max(0, n - 1) * s
        ZStack {
            ForEach(Array(model.actions.enumerated()), id: \.element.id) { i, a in
                let on = model.hover == i
                let x = -total / 2 + ActionDock.button / 2 + CGFloat(i) * (ActionDock.button + s)
                Group {
                    if let op = a.op, InstantActions.icon(a.id) == nil {
                        Image(systemName: op.symbol).font(.system(size: 15, weight: .semibold))
                    } else {
                        Image(nsImage: a.image).resizable().aspectRatio(contentMode: .fit)
                    }
                }
                .frame(width: 22, height: 22)
                .frame(width: ActionDock.button, height: ActionDock.button)
                .background(on ? Color.accentColor : .clear, in: Circle())
                .glass(Circle())
                .opacity(model.expanded ? (model.applicable.contains(a.id) ? 1 : 0.4) : 0)
                .offset(x: model.expanded ? x : 0)
            }
            Image(systemName: "bolt.fill")
                .font(.system(size: 15, weight: .bold))
                .frame(width: ActionDock.boltSize, height: ActionDock.boltSize)
                .glass(Circle())
                .opacity(model.expanded ? 0 : 1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(Self.fan, value: model.expanded)
        .animation(.easeOut(duration: 0.08), value: model.hover)
    }
}
