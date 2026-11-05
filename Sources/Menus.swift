import AppKit

/// NSMenuItem that runs a closure.
final class BlockItem: NSMenuItem {
    private let block: () -> Void
    init(_ title: String, symbol: String? = nil, key: String = "", _ block: @escaping () -> Void) {
        self.block = block
        super.init(title: title, action: #selector(fire), keyEquivalent: key)
        target = self
        if let symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) }
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { block() }

    /// Uses an app's real icon (Finder, for Show in Finder) instead of a symbol.
    func withAppIcon(_ bundleID: String) -> BlockItem {
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            let i = NSWorkspace.shared.icon(forFile: u.path)
            i.size = NSSize(width: 16, height: 16)
            image = i
        }
        return self
    }
}

/// An in-shelf panel: an action's options, Customize, or the command bar.
struct ActionPanel: Equatable {
    enum Kind: Equatable { case configure(String), customize, commandBar, share(CloudService) }
    let id = UUID()
    let kind: Kind
    let items: [ShelfItem]
    /// Opened from an Instant Action: the files aren't on the shelf, and success may close it.
    var instant = false
    static func == (a: ActionPanel, b: ActionPanel) -> Bool { a.id == b.id }
}

enum Menus {
    @discardableResult
    static func showingImages(_ menu: NSMenu) -> NSMenu {
        for item in menu.items {
            if #available(macOS 27.0, *), item.image != nil { item.preferredImageVisibility = .visible }
            if let sub = item.submenu { showingImages(sub) }
        }
        return menu
    }

    // MARK: Running things

    static func invoke(_ op: FileOp, items: [ShelfItem], in w: ShelfWindow?) {
        if op.id == "img_redact", let item = items.first {
            Prefs.noteRecentAction(op.id)
            RedactEditor.open(item, shelf: w?.shelf)
            return
        }
        if op.configurable, let w {
            w.shelf.panel = ActionPanel(kind: .configure(op.id), items: items)
            if w.shelf.docked != nil { w.undock() }
            w.orderFrontRegardless()
            w.makeKey()
        } else if op.configurable {
            // No shelf to show the options in (shouldn't happen); open one.
            let nw = ShelfManager.shared.newShelf(items: items)
            nw.shelf.panel = ActionPanel(kind: .configure(op.id), items: nw.shelf.items)
        } else {
            Operations.run(op, items: items, config: OpConfig(), shelf: w?.shelf)
        }
    }

    static func open(_ items: [ShelfItem]) {
        let files = items.compactMap(\.url)
        if files.count > 5 {
            let a = NSAlert()
            a.messageText = L.openFilesTitle(files.count)
            a.informativeText = L.openFilesBody
            a.addButton(withTitle: L.openFilesProceed)
            a.addButton(withTitle: L.cancel)
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        for item in items {
            switch item.kind {
            case .file: if let u = item.url { NSWorkspace.shared.open(u) }
            case .link: if let u = item.link { NSWorkspace.shared.open(u) }
            case .text:
                let f = Dirs.unique("Text \(PasteboardReader.stamp()).txt", in: Dirs.temp("Text Files"))
                try? (item.text ?? "").write(to: f, atomically: true, encoding: .utf8)
                NSWorkspace.shared.open(f)
            }
        }
    }

    static func reveal(_ items: [ShelfItem]) {
        let files = items.compactMap(\.url)
        guard !files.isEmpty else { return }
        let folders = Set(files.map { $0.deletingLastPathComponent() })
        if folders.count > 5 {
            let a = NSAlert()
            a.messageText = L.revealFilesTitle(files.count)
            a.informativeText = L.revealFilesBody
            a.addButton(withTitle: L.revealFilesProceed)
            a.addButton(withTitle: L.cancel)
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        NSWorkspace.shared.activateFileViewerSelecting(files)
    }

    static func doubleClick(_ items: [ShelfItem], in w: ShelfWindow) {
        switch Prefs.doubleClick {
        case .open: open(items)
        case .quickLook: w.toggleQuickLook()
        case .reveal: reveal(items)
        case .nothing: break
        }
    }

    // MARK: Shared pieces

    /// Favorite actions directly, then "All Actions" by category, then Share.
    static func addActions(to menu: NSMenu, items: [ShelfItem], window w: ShelfWindow?) {
        let available = FileOp.available(for: items)
        guard !available.isEmpty || !items.isEmpty else { return }
        let favorites = Prefs.favoriteActions.compactMap(FileOp.find).filter { $0.applies(items) }
        for op in favorites {
            menu.addItem(BlockItem(title(op, items), symbol: op.symbol) { invoke(op, items: items, in: w) })
        }
        if !available.isEmpty {
            let all = NSMenuItem(title: "All Actions", action: nil, keyEquivalent: "")
            all.image = NSImage(systemSymbolName: "ellipsis.circle", accessibilityDescription: nil)
            let sub = NSMenu()
            for cat in OpCategory.allCases {
                let ops = available.filter { $0.category == cat }
                guard !ops.isEmpty else { continue }
                if sub.items.count > 0 { sub.addItem(.separator()) }
                sub.addItem(NSMenuItem.sectionHeader(title: cat.title))
                for op in ops { sub.addItem(BlockItem(title(op, items), symbol: op.symbol) { invoke(op, items: items, in: w) }) }
            }
            all.submenu = sub
            menu.addItem(all)
        }
        let share = NSSharingServicePicker(items: items.map(shareObject)).standardShareMenuItem
        menu.addItem(share)
    }

    static func shareObject(_ i: ShelfItem) -> Any {
        switch i.kind {
        case .file: return i.url! as NSURL
        case .link: return i.link! as NSURL
        case .text: return (i.text ?? "") as NSString
        }
    }

    /// "Copy to" shows the last folder when there is one ("Copy to Desktop").
    static func title(_ op: FileOp, _ items: [ShelfItem]) -> String {
        if op.id == "file_op_copy" || op.id == "file_op_move",
           let p = UserDefaults.standard.string(forKey: PK.lastDestination + "." + op.id) {
            let name = FileManager.default.displayName(atPath: p)
            return op.id == "file_op_copy" ? "Copy to \(name)" : "Move to \(name)"
        }
        return op.title
    }

    // MARK: Shelf action menu (the ••• button)

    static func shelfMenu(for w: ShelfWindow) -> NSMenu {
        let s = w.shelf
        let menu = NSMenu()
        let items = s.targetItems
        let files = items.compactMap(\.url)

        // Open With, Show in Finder, Quick Look
        if !files.isEmpty, files.count == items.count {
            menu.addItem(openWithItem(files))
            menu.addItem(BlockItem(L.showInFinder, symbol: "finder") { reveal(items) }.withAppIcon("com.apple.finder"))
            menu.addItem(BlockItem(L.quickLook, symbol: "eye") { w.toggleQuickLook() })
            menu.addItem(.separator())
        }

        // System share services, with their own icons; the rest under More.
        if !items.isEmpty {
            let services = sharingServices(for: items)
            for svc in services.prefix(4) { menu.addItem(shareItem(svc, items)) }
            if services.count > 4 {
                let more = NSMenuItem(title: L.shareMore, action: nil, keyEquivalent: "")
                more.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)
                let sub = NSMenu()
                for svc in services.dropFirst(4) { sub.addItem(shareItem(svc, items)) }
                more.submenu = sub
                menu.addItem(more)
            }
            menu.addItem(.separator())

            for svc in CloudService.allCases where (svc == .icloud || svc.isAvailable) && svc.accepts(items) {
                let item = BlockItem(svc.actionTitle, symbol: svc.symbol) { CloudShare.begin(svc, items: items, shelf: s, window: w) }
                let logo = svc.logo.copy() as! NSImage
                logo.size = NSSize(width: 16, height: 16)
                item.image = logo
                if !svc.isAvailable {
                    item.isEnabled = false
                    item.action = nil
                    item.toolTip = "Disabled because you are either not signed in to iCloud or iCloud Drive is turned off in System Settings."
                }
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }

        // Clipboard, favorite actions, All Actions
        menu.addItem(BlockItem(L.addFromClipboard, symbol: "doc.on.clipboard") { w.pasteFromClipboard() })
        if !items.isEmpty {
            let copyTitle = items.count == 1 ? L.copyItem("\"\(items[0].url?.lastPathComponent ?? items[0].name)\"")
                                              : L.copyItem(Shelf.describe(items))
            menu.addItem(BlockItem(copyTitle, symbol: "doc.on.doc") {
                PasteboardReader.write(items, to: .general)
                s.flash(L.copiedItems(items.count))
            })
            for op in Prefs.favoriteActions.compactMap(FileOp.find) where op.applies(items) {
                if op.id == "file_op_copy" || op.id == "file_op_move" {
                    menu.addItem(destinationItem(op, items, w))
                } else {
                    menu.addItem(BlockItem(title(op, items), symbol: op.symbol) { invoke(op, items: items, in: w) })
                }
            }
            for ca in CustomActions.all where ca.showInMenu && ca.applies(items) {
                menu.addItem(BlockItem(ca.name, symbol: ca.template.op.symbol) { ca.run(items, shelf: s) })
            }
            if let all = allActionsItem(items, w) { menu.addItem(all) }
        }
        menu.addItem(.separator())

        // Shelf
        if !s.items.isEmpty {
            menu.addItem(BlockItem(L.clearShelf, symbol: "delete.left") { s.remove(s.items) })
        }
        let dock = BlockItem(L.dockToEdge, symbol: "rectangle.lefthalf.inset.filled.arrow.left") { s.docked == nil ? w.dock(nil) : w.undock() }
        dock.state = s.docked == nil ? .off : .on
        menu.addItem(dock)
        menu.addItem(customizeItem(s, w))
        menu.addItem(BlockItem(L.settings, symbol: "gearshape") { AppDelegate.shared.openSettings() })
        return showingImages(menu)
    }

    static func openWithItem(_ files: [URL]) -> NSMenuItem {
        let ow = NSMenuItem(title: L.openWith, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        let first = files[0]
        let apps = NSWorkspace.shared.urlsForApplications(toOpen: first)
        let def = NSWorkspace.shared.urlForApplication(toOpen: first)
        if let def {
            let icon = NSWorkspace.shared.icon(forFile: def.path)
            icon.size = NSSize(width: 16, height: 16)
            ow.image = icon
        }
        for app in ([def].compactMap { $0 } + apps.filter { $0 != def }).prefix(20) {
            let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            let mi = BlockItem(app == def ? "\(name) (default)" : name) {
                NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
            let icon = NSWorkspace.shared.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            mi.image = icon
            sub.addItem(mi)
            if app == def && apps.count > 1 { sub.addItem(.separator()) }
        }
        ow.submenu = sub
        return ow
    }

    static func sharingServices(for items: [ShelfItem]) -> [NSSharingService] {
        let all = NSSharingService.sharingServices(forItems: items.map(shareObject))
        let first: [NSSharingService.Name] = [.sendViaAirDrop, .composeEmail, .composeMessage]
        func rank(_ s: NSSharingService) -> Int {
            if let i = first.firstIndex(where: { NSSharingService(named: $0)?.title == s.title }) { return i }
            if s.title == "Notes" || s.menuItemTitle == "Notes" { return first.count }
            return first.count + 1
        }
        return all.enumerated().sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    static func shareItem(_ svc: NSSharingService, _ items: [ShelfItem]) -> NSMenuItem {
        let mi = BlockItem(svc.menuItemTitle) { svc.perform(withItems: items.map(shareObject)) }
        let icon = svc.image.copy() as! NSImage
        icon.size = NSSize(width: 16, height: 16)
        mi.image = icon
        return mi
    }

    static func allActionsItem(_ items: [ShelfItem], _ w: ShelfWindow?) -> NSMenuItem? {
        let available = FileOp.available(for: items)
        let customs = CustomActions.all.filter { $0.applies(items) }
        guard !available.isEmpty || !customs.isEmpty || (FileOp.files(items) && !CustomScripts.all.isEmpty) else { return nil }
        let all = NSMenuItem(title: L.allActions, action: nil, keyEquivalent: "")
        all.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)
        let sub = NSMenu()
        for cat in OpCategory.allCases {
            let ops = available.filter { $0.category == cat }
            guard !ops.isEmpty else { continue }
            if sub.items.count > 0 { sub.addItem(.separator()) }
            sub.addItem(NSMenuItem.sectionHeader(title: cat.title))
            for op in ops { sub.addItem(BlockItem(op.title, symbol: op.symbol) { invoke(op, items: items, in: w) }) }
        }
        let scripts = CustomScripts.all.filter(\.isAccessible)
        if !scripts.isEmpty && FileOp.files(items) {
            if sub.items.count > 0 { sub.addItem(.separator()) }
            sub.addItem(NSMenuItem.sectionHeader(title: "Custom Scripts"))  // operations.category.application-script
            for sc in scripts { sub.addItem(BlockItem(sc.name, symbol: sc.isWorkflow ? "gearshape.2" : "terminal") { sc.perform(items, shelf: w?.shelf) }) }
        }
        if !customs.isEmpty {
            if sub.items.count > 0 { sub.addItem(.separator()) }
            sub.addItem(NSMenuItem.sectionHeader(title: "Custom Actions"))  // operations.category.user-operations
            for ca in customs { sub.addItem(BlockItem(ca.name, symbol: ca.template.op.symbol) { ca.run(items, shelf: w?.shelf) }) }
        }
        all.submenu = sub
        return all
    }

    /// "Copy to..." / "Move to..." ▸ recent folders, Desktop, Documents, Downloads, Choose Folder...
    static func destinationItem(_ op: FileOp, _ items: [ShelfItem], _ w: ShelfWindow) -> NSMenuItem {
        let copy = op.id == "file_op_copy"
        let item = NSMenuItem(title: copy ? "Copy to..." : "Move to...", action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: copy ? "arrow.right.circle.fill" : "arrow.right.circle", accessibilityDescription: nil)
        let sub = NSMenu()
        let key = "RecentDestinations." + op.id
        let recent = (UserDefaults.standard.stringArray(forKey: key) ?? []).map { URL(fileURLWithPath: $0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        let fm = FileManager.default
        let standard = [fm.urls(for: .desktopDirectory, in: .userDomainMask)[0],
                        fm.urls(for: .documentDirectory, in: .userDomainMask)[0],
                        fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]]
        func run(_ dest: URL) {
            var r = recent.map(\.path).filter { $0 != dest.path }
            r.insert(dest.path, at: 0)
            UserDefaults.standard.set(Array(r.prefix(5)), forKey: key)
            UserDefaults.standard.set(dest.path, forKey: PK.lastDestination + "." + op.id)
            var c = OpConfig()
            c.destination = dest
            Operations.run(op, items: items, config: c, shelf: w.shelf)
        }
        func folderItem(_ u: URL) -> NSMenuItem {
            let mi = BlockItem(fm.displayName(atPath: u.path)) { run(u) }
            let icon = NSWorkspace.shared.icon(forFile: u.path)
            icon.size = NSSize(width: 16, height: 16)
            mi.image = icon
            mi.toolTip = u.path
            return mi
        }
        for u in recent where !standard.contains(u) { sub.addItem(folderItem(u)) }
        if sub.items.count > 0 { sub.addItem(.separator()) }
        for u in standard { sub.addItem(folderItem(u)) }
        sub.addItem(.separator())
        sub.addItem(BlockItem(L.chooseFolder, symbol: "folder.badge.plus") {
            let p = NSOpenPanel()
            p.canChooseDirectories = true
            p.canChooseFiles = false
            p.canCreateDirectories = true
            p.prompt = L.selectFolder
            p.message = copy ? "Select the folder where the files should be copied to"
                             : "Select the folder where the files should be moved to"
            NSApp.activate(ignoringOtherApps: true)
            if p.runModal() == .OK, let u = p.url { run(u) }
        })
        item.submenu = sub
        return item
    }

    /// Customize ▸ (shelf-settings-action-menu.*)
    static func customizeItem(_ s: Shelf, _ w: ShelfWindow) -> NSMenuItem {
        let item = NSMenuItem(title: L.customize, action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "slider.horizontal.2.square", accessibilityDescription: nil)
        let sub = NSMenu()
        sub.addItem(BlockItem(L.changeName, symbol: "pencil") {
            w.makeKey()
            s.showCustomize = true
            w.makeKey()
        })
        let colors = NSMenuItem(title: L.indicatorColorMenu, action: nil, keyEquivalent: "")
        colors.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)
        let cm = NSMenu()
        let none = BlockItem("None") { s.color = nil; ShelfManager.shared.assignColors() }
        none.state = s.color == nil ? .on : .off
        cm.addItem(none)
        cm.addItem(.separator())
        for c in ShelfColor.allCases {
            let mi = BlockItem(c.title) { s.color = c; ShelfManager.shared.assignColors() }
            mi.image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { r in
                c.color.setFill(); NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill(); return true
            }
            mi.state = s.color == c ? .on : .off
            cm.addItem(mi)
        }
        colors.submenu = cm
        sub.addItem(colors)
        let ind = BlockItem(L.alwaysShowIndicatorMenu, symbol: "smallcircle.filled.circle") { s.alwaysShowIndicator.toggle() }
        ind.state = s.alwaysShowIndicator ? .on : .off
        sub.addItem(ind)
        let space = BlockItem(L.keepInOwnSpaceMenu, symbol: "rectangle.3.group") { s.keepInSpace.toggle() }
        space.state = s.keepInSpace ? .on : .off
        sub.addItem(space)
        sub.addItem(.separator())
        sub.addItem(BlockItem(s.pinned ? L.unpinShelf : L.pinShelf, symbol: s.pinned ? "pin.slash" : "pin") { ShelfManager.shared.setPinned(!s.pinned, s) })
        item.submenu = sub
        return item
    }

    // MARK: Item context menu

    static func itemMenu(_ items: [ShelfItem], in w: ShelfWindow) -> NSMenu {
        let s = w.shelf
        let menu = NSMenu()
        let files = items.compactMap(\.url)
        menu.addItem(BlockItem(L.open, symbol: "arrow.up.forward.app") { open(items) })
        if !files.isEmpty, files.count == items.count {
            menu.addItem(openWithItem(files))
        }
        if !files.isEmpty {
            menu.addItem(BlockItem(L.quickLook, symbol: "eye") {
                s.selection = Set(items.map(\.id))
                w.toggleQuickLook()
            })
            menu.addItem(BlockItem(L.showInFinder, symbol: "folder") { reveal(items) }.withAppIcon("com.apple.finder"))
        }
        menu.addItem(.separator())
        let copyTitle = items.count == 1 ? L.copyItem("\u{201C}\(items[0].name)\u{201D}") : L.copyItem(L.count(items.count, "Item", "Items"))
        menu.addItem(BlockItem(copyTitle, symbol: "doc.on.doc") { PasteboardReader.write(items, to: .general) })
        if items.count == 1, items[0].kind == .file, let op = FileOp.find("file_op_singleRename") {
            menu.addItem(BlockItem(L.renameFile, symbol: "pencil") { invoke(op, items: items, in: w) })
        }
        menu.addItem(.separator())
        addActions(to: menu, items: items, window: w)
        menu.addItem(.separator())
        menu.addItem(BlockItem(L.showInNewShelf, symbol: "plus.rectangle.on.rectangle") { ShelfManager.shared.newShelf(items: items.map(copyItem)) })
        menu.addItem(BlockItem(L.moveToNewShelf, symbol: "arrow.up.right.square") {
            s.remove(items)
            ShelfManager.shared.newShelf(items: items)
            if s.items.isEmpty && !s.pinned { ShelfManager.shared.close(w) }
        })
        menu.addItem(BlockItem(L.removeFromShelf, symbol: "xmark.rectangle") { s.remove(items) })
        return showingImages(menu)
    }

    /// A fresh item with the same content (so two shelves don't share one object).
    static func copyItem(_ i: ShelfItem) -> ShelfItem {
        switch i.kind {
        case .file: return ShelfItem(file: i.url!, temporary: i.isTemporary)
        case .text: return ShelfItem(text: i.text ?? "", rtf: i.rtf)
        case .link: return ShelfItem(link: i.link!)
        }
    }
}
