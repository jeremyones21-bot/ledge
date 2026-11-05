import AppKit

/// Development hook, active only when launched with LEDGE_DEBUG=1. Lets a script drive shelves
/// and render them to PNG without screen-recording permission:
///   distributed notification "com.jeremyjones.ledge.debug", object = command
/// Commands: snapshot:<dir> · detail · stack · list · grid · panel:<op id> · customize · commandbar
///           run:<op id> · select:all · dock · undock · close · newshelf
enum Debug {
    static func start() {
        guard ProcessInfo.processInfo.environment["LEDGE_DEBUG"] == "1" else { return }
        if ProcessInfo.processInfo.environment["LEDGE_LIGHT"] == "1" { NSApp.appearance = NSAppearance(named: .aqua) }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.jeremyjones.ledge.debug"), object: nil, queue: .main) { n in
            guard let cmd = n.object as? String else { return }
            handle(cmd)
        }
    }

    static func handle(_ cmd: String) {
        let w = ShelfManager.shared.windows.last
        let s = w?.shelf
        let parts = cmd.split(separator: ":", maxSplits: 1).map(String.init)
        switch parts[0] {
        case "snapshot":
            let dir = URL(fileURLWithPath: parts.count > 1 ? parts[1] : NSTemporaryDirectory())
            for (i, win) in ShelfManager.shared.windows.enumerated() {
                guard let v = win.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { continue }
                v.cacheDisplay(in: v.bounds, to: rep)
                let bg = NSImage(size: v.bounds.size)
                bg.lockFocus()
                // A mid-blue backdrop like Jeremy's wallpaper, to judge the dark glass.
                (ProcessInfo.processInfo.environment["LEDGE_BACKDROP"] == "blue"
                    ? NSColor(srgbRed: 66 / 255, green: 84 / 255, blue: 99 / 255, alpha: 1)
                    : NSColor(calibratedWhite: 0.92, alpha: 1)).setFill()
                NSRect(origin: .zero, size: v.bounds.size).fill()
                rep.draw(in: NSRect(origin: .zero, size: v.bounds.size))
                bg.unlockFocus()
                if let tiff = bg.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                    try? png.write(to: dir.appendingPathComponent("shelf-\(i).png"))
                }
                let info = "frame=\(win.frame) mode=\(win.shelf.mode) items=\(win.shelf.items.count) panel=\(String(describing: win.shelf.panel?.kind)) docked=\(String(describing: win.shelf.docked)) armed=\(win.hoverArmed) title=\(win.shelf.title) msg=\(win.shelf.message ?? "")\n"
                var tree = info
                func walk(_ v: NSView, _ d: Int) {
                    tree += String(repeating: "  ", count: d) + "\(type(of: v)) \(v.convert(v.bounds, to: nil).integral) hidden=\(v.isHidden)\n"
                    for c in v.subviews { walk(c, d + 1) }
                }
                walk(v, 0)
                try? tree.write(to: dir.appendingPathComponent("shelf-\(i).txt"), atomically: true, encoding: .utf8)
            }
        case "settings":
            AppDelegate.shared.openSettings()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard let win = NSApp.windows.first(where: { $0.title == L.settingsTitle }) else { return }
                win.appearance = NSAppearance(named: .aqua)  // offscreen renders lose the dark backing
                win.contentView?.layoutSubtreeIfNeeded()
                guard let v = win.contentView,
                      let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: parts[1]))
            }
        case "detail": s?.mode = .detail
        case "stack": s?.mode = .stack
        case "list": s?.listMode = true
        case "grid": s?.listMode = false
        case "customize": s?.showCustomize = true
        case "commandbar": s?.panel = ActionPanel(kind: .commandBar, items: s?.items ?? [])
        case "panel": if let s, let op = FileOp.find(parts[1]) { Menus.invoke(op, items: s.targetItems, in: w) }
        case "run": if let s, let op = FileOp.find(parts[1]) { Operations.run(op, items: s.targetItems, config: OpConfig(), shelf: s) }
        case "select": if let s { s.selection = Set(s.items.map(\.id)) }
        case "dock": w?.dock(nil)
        case "key": NSApp.activate(ignoringOtherApps: true); w?.makeKeyAndOrderFront(nil)
        case "resign": NSApp.hide(nil); w?.orderFrontRegardless()
        case "hover": w?.setPeeking(true, hover: true)
        case "unhover": w?.setPeeking(false)
        case "undock": w?.undock()
        case "close": if let w { ShelfManager.shared.close(w) }
        case "newshelf": ShelfManager.shared.newShelf()
        case "nopanel": s?.panel = nil
        case "s3selftest":
            // AWS SigV4 docs, "Example: presigned URL" (examplebucket, us-east-1, 2013-05-24, 86400 s).
            var c = S3Config()
            c.accessKey = "AKIAIOSFODNN7EXAMPLE"; c.bucket = "examplebucket"; c.region = "us-east-1"
            S3Client.testSecret = "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"
            S3Client.testDate = ISO8601DateFormatter().date(from: "2013-05-24T00:00:00Z")
            let u = S3Client.presign(URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")!, config: c, expires: 86400)
            // GET object example with headers: Range bytes=0-9, empty payload hash.
            var req = URLRequest(url: URL(string: "https://examplebucket.s3.amazonaws.com/test.txt")!)
            req.httpMethod = "GET"
            S3Client.sign(&req, config: c, headers: ["range": "bytes=0-9"], payloadHash: S3Client.sha256Hex(Data()))
            var lc = URLRequest(url: URL(string: "https://examplebucket.s3.amazonaws.com/?lifecycle")!)
            lc.httpMethod = "GET"
            S3Client.sign(&lc, config: c, headers: [:], payloadHash: S3Client.sha256Hex(Data()))
            var ls = URLRequest(url: URL(string: "https://examplebucket.s3.amazonaws.com/?max-keys=2&prefix=J")!)
            ls.httpMethod = "GET"
            S3Client.sign(&ls, config: c, headers: [:], payloadHash: S3Client.sha256Hex(Data()))
            S3Client.testDate = nil; S3Client.testSecret = nil
            try? "\(u.absoluteString)\n\(req.value(forHTTPHeaderField: "Authorization") ?? "")\n\(lc.value(forHTTPHeaderField: "Authorization") ?? "")\n\(ls.value(forHTTPHeaderField: "Authorization") ?? "")\n".write(toFile: parts[1], atomically: true, encoding: .utf8)
        case "pane": NotificationCenter.default.post(name: .init("LedgeSettingsPane"), object: parts[1])
        case "instant": if let w { ActionDock.show(below: w) }
        case "instantexpand": ActionDock.current?.expand(urls: (parts.count > 1 ? parts[1] : "").split(separator: ",").map { URL(fileURLWithPath: String($0)) })
        case "instanthover": ActionDock.current?.setHover(Int(parts[1]))
        case "dragend": DragMonitor.shared.debugEndDrag()
        case "drop":
            let pb = NSPasteboard(name: .init("ledge.debug"))
            pb.clearContents()
            pb.writeObjects(parts[1].split(separator: ",").map { URL(fileURLWithPath: String($0)) as NSURL })
            _ = w?.accept(pb, source: nil)
        case "appswitch": w?.retract()
        case "redacttest":
            guard let m = RedactModel(url: URL(fileURLWithPath: parts[1]), shelf: nil) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
                let out = (try? m.write())?.path ?? "fail"
                try? "boxes=\(m.boxes.count) out=\(out)".write(toFile: "/private/tmp/ledge-debug/redact.txt", atomically: true, encoding: .utf8)
                _ = m
            }
        case "ocrtest":
            DispatchQueue.global().async {
                let r: String
                do { r = try Operations.recognize(URL(fileURLWithPath: parts[1])) } catch { r = "error \(error)" }
                try? "ocr=[\(r)]".write(toFile: "/private/tmp/ledge-debug/ocr.txt", atomically: true, encoding: .utf8)
            }
        case "urltest": URLCommands.handle(URL(string: parts[1])!)
        case "watch":
            let m = FolderMonitor.shared
            var f = WatchedFolder(path: parts[1])
            var r = FolderRule(); r.criterion = .fileextension; r.op = .equals; r.value = "png"
            f.rules = [r]
            m.folders.append(f); m.restart()
            try? "status=\(m.status[f.id].map { $0.title } ?? "-")".write(toFile: "/private/tmp/ledge-debug/watch.txt", atomically: true, encoding: .utf8)
        case "unwatch":
            FolderMonitor.shared.folders.removeAll { $0.path == parts[1] }; FolderMonitor.shared.restart()
        case "scripttest":
            Task {
                guard let sc = CustomScripts.find(parts[1]) else { return }
                let (ok, out) = await sc.run(s?.items.compactMap(\.url) ?? [])
                try? "ok=\(ok) out=\(out)".write(toFile: "/private/tmp/ledge-debug/script.txt", atomically: true, encoding: .utf8)
            }
        case "customtest":
            var c = CustomActions.defaults(for: .zip); c.filename = "CustomZip"
            let ca = CustomAction(name: "Zip test", template: .zip, config: c)
            try? "\(ca.summary) applies=\(ca.applies(s?.items ?? []))".write(toFile: "/private/tmp/ledge-debug/custom.txt", atomically: true, encoding: .utf8)
            ca.run(s?.items ?? [], shelf: s)
        case "aitest":
            try? "supported=\(ShelfNames.isSupported) enabled=\(ShelfNames.enabled) title=\(s?.title ?? "-") suggested=\(s?.suggestedName ?? "-")".write(toFile: parts[1], atomically: true, encoding: .utf8)
        case "sharestate":
            let b = parts[1].split(separator: ",").map(String.init)
            let svc = CloudService(rawValue: b[0]) ?? .googleDrive
            switch b[1] {
            case "prep": s?.share = ShareState(service: svc, phase: .preparing)
            case "up": s?.share = ShareState(service: svc, phase: .uploading(0.42))
            case "done": s?.share = ShareState(service: svc, phase: .done(URL(string: "https://example.com")!))
            case "fail": s?.share = ShareState(service: svc, phase: .failed("Test error"))
            default: s?.share = nil
            }
        case "sharesheet": if let s, let svc = CloudService(rawValue: parts[1]) { s.panel = ActionPanel(kind: .share(svc), items: s.items) }
        case "looptest":
            Task {
                do {
                    let l = try LoopbackListener(port: OAuthService.redirectPort)
                    let p = try await l.waitForRedirect(timeout: 20)
                    try? "\(p.sorted { $0.key < $1.key })".write(toFile: parts[1], atomically: true, encoding: .utf8)
                } catch { try? "error \(error)".write(toFile: parts[1], atomically: true, encoding: .utf8) }
            }
        case "droplink":
            let pb = NSPasteboard(name: .init("ledge.debug"))
            pb.clearContents()
            pb.writeObjects([URL(string: parts[1])! as NSURL])
            _ = w?.accept(pb, source: nil)
        case "names":
            try? (s?.items.map { "\($0.kind) \($0.name) thumb=\($0.thumbnail != nil)" }.joined(separator: "\n") ?? "").write(toFile: parts[1], atomically: true, encoding: .utf8)
        case "gestureshelf": ActionDock.show(below: ShelfManager.shared.newShelf(at: NSEvent.mouseLocation, gesture: true))
        case "moveby": if let w { w.setFrameOrigin(NSPoint(x: w.frame.minX + (Double(parts[1]) ?? 0), y: w.frame.minY)) }
        case "count":
            let pops = NSApp.windows.filter { String(describing: type(of: $0)).contains("Popover") && $0.isVisible }
            let details = ShelfManager.shared.windows.last?.shelf.items.map { "\($0.name):\($0.detail ?? "-")" } ?? []
            try? "popovers=\(pops.map { "\($0.frame.size)" }) details=\(details) shelves=\(ShelfManager.shared.windows.count) dock=\(ActionDock.current != nil)\n".write(toFile: parts[1], atomically: true, encoding: .utf8)
        case "instantinfo":
            var out = "dock=\(ActionDock.current.map { "\($0.frame) expanded=\($0.model.expanded) visible=\($0.isVisible)" } ?? "none")\n"
            out += "shelf=\(w.map { "\($0.frame) label=\($0.shelf.instantHoverTitle ?? "Drop files here")" } ?? "none")\n"
            for a in ActionDock.current?.model.actions ?? [] { out += "  \(a.id) \(a.title) applicable=\(ActionDock.current!.model.applicable.contains(a.id))\n" }
            if let d = ActionDock.current, let v = d.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: parts[1] + ".png"))
            }
            try? out.write(toFile: parts[1], atomically: true, encoding: .utf8)
        case "instantrun":
            let bits = parts[1].split(separator: "|").map(String.init)
            if let a = InstantActions.action(bits[0]) {
                InstantActions.run(a, items: bits[1].split(separator: ",").map { ShelfItem(file: URL(fileURLWithPath: String($0))) }, shelf: w)
            }
        case "menudump":
            guard let w else { return }
            var out = ""
            func dump(_ m: NSMenu, _ d: Int) {
                for i in m.items {
                    if i.isSeparatorItem { out += String(repeating: "  ", count: d) + "---\n"; continue }
                    var vis = "-"
                    if #available(macOS 27.0, *) { vis = "\(i.preferredImageVisibility.rawValue)" }
                    out += String(repeating: "  ", count: d) + "\(i.title) image=\(i.image != nil) visibility=\(vis) enabled=\(i.isEnabled)\n"
                    if let sub = i.submenu, d < 1 { dump(sub, d + 1) }
                }
            }
            dump(Menus.shelfMenu(for: w), 0)
            try? out.write(toFile: parts[1], atomically: true, encoding: .utf8)
        case "add": if let s { _ = s.add(parts[1].split(separator: ",").map { ShelfItem(file: URL(fileURLWithPath: String($0))) }) }
        case "clear": s?.remove(s?.items ?? [])
        default: break
        }
    }
}
