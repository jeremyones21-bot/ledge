import AppKit
import SwiftUI
import ServiceManagement

@main
enum Main {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        AppDelegate.shared = delegate
        app.delegate = delegate
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppDelegate!

    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var lastApplied: [String: AnyHashable] = [:]

    func applicationDidFinishLaunching(_ note: Notification) {
        Prefs.registerDefaults()
        NSApp.mainMenu = mainMenu()
        applyPrefs(force: true)
        Keys.shared.perform = { ShelfManager.shared.perform($0) }
        Keys.shared.reload()
        DragMonitor.shared.start()
        Debug.start()
        ShelfManager.shared.load()
        InstantActions.adoptConfiguredServices()
        FolderMonitor.shared.load()
        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.applyPrefs(force: false)
        }
        if UserDefaults.standard.bool(forKey: PK.sawLoginPrompt) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Onboarding.showOnLaunchIfNeeded() }
        }
        if !UserDefaults.standard.bool(forKey: PK.sawLoginPrompt) {
            UserDefaults.standard.set(true, forKey: PK.sawLoginPrompt)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.askLaunchAtLogin(); Onboarding.showOnLaunchIfNeeded() }
        }
    }

    func applicationWillTerminate(_ note: Notification) { ShelfManager.shared.save() }

    /// Opening the app again (Finder, Spotlight) with nothing visible shows Settings, so it can
    /// always be reached even with the menu bar icon hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !Prefs.d.bool(forKey: PK.showMenuBar) || !flag { openSettings() }
        return true
    }

    /// Files opened with the app (`open -b … file`, the Alfred workflow, drops on the Dock icon).
    func application(_ application: NSApplication, open urls: [URL]) {
        for u in urls where u.scheme == "ledge" { URLCommands.handle(u) }
        ShelfManager.shared.deliverInbound(urls.filter(\.isFileURL).map { ShelfItem(file: $0) })
    }

    /// Services ▸ Add to Ledge.
    @objc func addToLedgeService(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let items = PasteboardReader.read(pboard) { ShelfManager.shared.deliverInbound($0) }
        ShelfManager.shared.deliverInbound(items)
    }

    private func askLaunchAtLogin() {
        let a = NSAlert()
        a.messageText = L.loginPrompt
        a.informativeText = L.loginPromptInfo
        a.addButton(withTitle: L.loginPromptYes)
        a.addButton(withTitle: L.loginPromptNo)
        NSApp.activate(ignoringOtherApps: true)
        if a.runModal() == .alertFirstButtonReturn { try? SMAppService.mainApp.register() }
    }

    // MARK: Preferences that change the app itself

    private func applyPrefs(force: Bool) {
        let d = Prefs.d
        let now: [String: AnyHashable] = [
            PK.showMenuBar: d.bool(forKey: PK.showMenuBar),
            PK.menuBarIcon: d.string(forKey: PK.menuBarIcon) ?? "",
            PK.showInDock: d.bool(forKey: PK.showInDock),
            PK.colorLabels: d.bool(forKey: PK.colorLabels),
        ]
        guard force || now != lastApplied else { return }
        let old = lastApplied
        lastApplied = now
        if force || old[PK.showMenuBar] != now[PK.showMenuBar] || old[PK.menuBarIcon] != now[PK.menuBarIcon] { updateStatusItem() }
        if force || old[PK.showInDock] != now[PK.showInDock] {
            NSApp.setActivationPolicy(d.bool(forKey: PK.showInDock) ? .regular : .accessory)
        }
        if old[PK.colorLabels] != now[PK.colorLabels] { ShelfManager.shared.assignColors() }
    }

    private func updateStatusItem() {
        guard Prefs.d.bool(forKey: PK.showMenuBar) else {
            if let s = statusItem { NSStatusBar.system.removeStatusItem(s) }
            statusItem = nil
            return
        }
        if statusItem == nil {
            statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let menu = NSMenu()
            menu.delegate = self
            statusItem?.menu = menu
        }
        let icon = MenuBarIcon(rawValue: Prefs.d.string(forKey: PK.menuBarIcon) ?? "") ?? .traditional
        statusItem?.button?.image = icon.image
        statusItem?.button?.toolTip = L.app
    }

    // MARK: Menu bar menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let m = ShelfManager.shared
        add(menu, L.newShelf, .newShelf) { m.newShelf() }
        add(menu, L.newShelfFromClipboard, .newClipboardShelf) { m.newShelfFromClipboard() }
        let restore = add(menu, L.restorePreviousShelf, .openRecentShelf) { m.restorePrevious() }
        restore.isEnabled = !m.recent.isEmpty
        if m.recent.isEmpty { restore.action = nil }

        let pinnedOpen = m.windows.filter { $0.shelf.pinned }.map(\.shelf)
        if !pinnedOpen.isEmpty || !m.closedPinned.isEmpty {
            menu.addItem(.separator())
            menu.addItem(NSMenuItem.sectionHeader(title: L.pinnedShelves))
            for s in pinnedOpen {
                let w = m.windows.first { $0.shelf === s }
                let item = BlockItem(s.title) { w?.reveal(); w?.orderFrontRegardless(); w?.makeKey() }
                item.image = dot(s.indicator)
                item.state = .on
                menu.addItem(item)
            }
            for r in m.closedPinned {
                let item = BlockItem(r.title ?? L.emptyShelf) { m.reopen(r) }
                item.image = dot(r.color)
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let recentItem = NSMenuItem(title: L.recentShelves, action: nil, keyEquivalent: "")
        let sub = NSMenu()
        if m.recent.isEmpty {
            let none = NSMenuItem(title: L.noContent, action: nil, keyEquivalent: "")
            none.isEnabled = false
            sub.addItem(none)
        }
        let df = RelativeDateTimeFormatter()
        df.unitsStyle = .full
        for r in m.recent {
            let title = r.title ?? L.count(r.items.count, "Item", "Items")
            let open = BlockItem(title) { m.reopen(r) }
            open.image = dot(r.color)
            if let closed = r.closed { open.toolTip = df.localizedString(for: closed, relativeTo: Date()) }
            sub.addItem(open)
            // Holding ⌥ turns the row into "Remove From List".
            let rm = BlockItem("\(L.recentRemove): \(title)") { m.removeRecent(r) }
            rm.isAlternate = true
            rm.keyEquivalentModifierMask = [.option]
            sub.addItem(rm)
        }
        if !m.recent.isEmpty {
            sub.addItem(.separator())
            let tip = NSMenuItem(title: L.recentRemoveTip, action: nil, keyEquivalent: "")
            tip.isEnabled = false
            sub.addItem(tip)
            sub.addItem(BlockItem(L.clearRecentShelves) { m.clearRecent() })
        }
        recentItem.submenu = sub
        menu.addItem(recentItem)

        let uploads = UploadHistory.all
        if !uploads.isEmpty {
            let up = NSMenuItem(title: "Recent Uploads", action: nil, keyEquivalent: "")  // menu.item.share-history
            let upMenu = NSMenu()
            for r in uploads.prefix(10) {
                let it = NSMenuItem(title: r.title, action: nil, keyEquivalent: "")
                it.image = NSImage(systemSymbolName: r.service.symbol, accessibilityDescription: nil)
                let sub = NSMenu()
                sub.addItem(BlockItem("Copy Link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(r.url.absoluteString, forType: .string)
                })
                sub.addItem(BlockItem("Open in Browser") { NSWorkspace.shared.open(r.url) })
                sub.addItem(.separator())
                sub.addItem(BlockItem("Remove From List") { UploadHistory.remove(r) })
                sub.addItem(BlockItem("Delete & Revoke") {
                    Task {
                        do { try await UploadHistory.revoke(r) } catch {
                            await MainActor.run {
                                UploadHistory.remove(r)
                                let a = NSAlert()
                                a.messageText = L.errorTitle
                                a.informativeText = error.localizedDescription
                                NSApp.activate(ignoringOtherApps: true)
                                a.runModal()
                            }
                        }
                    }
                })
                it.submenu = sub
                upMenu.addItem(it)
            }
            up.submenu = upMenu
            menu.addItem(up)
        }

        let allItem = NSMenuItem(title: L.allShelves, action: nil, keyEquivalent: "")
        let allSub = NSMenu()
        for w in m.windows {
            let i = BlockItem(w.shelf.title) { w.reveal(); w.orderFrontRegardless(); w.makeKey() }
            i.image = dot(w.shelf.indicator)
            allSub.addItem(i)
        }
        allItem.submenu = allSub
        allItem.isEnabled = !m.windows.isEmpty
        menu.addItem(allItem)
        let closeAll = add(menu, L.closeAllShelves, .closeAllShelves) { m.closeAll() }
        if m.windows.allSatisfy(\.shelf.pinned) { closeAll.action = nil }

        menu.addItem(.separator())
        menu.addItem(BlockItem(L.settings, key: ",") { [weak self] in self?.openSettings() })
        menu.addItem(BlockItem("Quick Start Guide...") { Onboarding.showQuickStart() })  // menu.item.introduction
        menu.addItem(BlockItem("New in This Version...") { Onboarding.showWhatsNew() })  // menu.item.whatsnew
        menu.addItem(BlockItem(L.about) {
            NSApp.activate(ignoringOtherApps: true)
            NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: "A drag-and-drop shelf for your Mac.")])
        })
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let ver = NSMenuItem(title: L.version(v), action: nil, keyEquivalent: "")
        ver.isEnabled = false
        menu.addItem(ver)
        menu.addItem(.separator())
        menu.addItem(BlockItem(L.quit, key: "q") { NSApp.terminate(nil) })
        Menus.showingImages(menu)
    }

    @discardableResult
    private func add(_ menu: NSMenu, _ title: String, _ key: KeyAction, _ block: @escaping () -> Void) -> NSMenuItem {
        let item = BlockItem(title, block)
        if Keys.shared.enabled(key) {
            let c = Keys.shared.combo(key)
            if let k = c.menuKey {
                item.keyEquivalent = k
                item.keyEquivalentModifierMask = c.cocoaModifiers
            }
        }
        menu.addItem(item)
        return item
    }

    private func dot(_ c: ShelfColor?) -> NSImage? {
        guard let c else { return nil }
        return NSImage(size: NSSize(width: 10, height: 10), flipped: false) { r in
            c.color.setFill()
            NSBezierPath(ovalIn: r.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }

    // MARK: Settings

    func openSettings() {
        if settingsWindow == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = L.settingsTitle
            w.titleVisibility = .hidden
            w.titlebarAppearsTransparent = true
            w.isMovableByWindowBackground = true
            w.contentView = NSHostingView(rootView: SettingsView())
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func showSettingsAction(_ sender: Any?) { openSettings() }

    /// A minimal main menu so ⌘, ⌘Q and text editing shortcuts work while Ledge is active.
    private func mainMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: L.about, action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""))
        appMenu.addItem(.separator())
        let s = NSMenuItem(title: L.settings, action: #selector(showSettingsAction(_:)), keyEquivalent: ",")
        s.target = self
        appMenu.addItem(s)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit \(L.app)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        edit.addItem(NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"))
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        main.addItem(editItem)

        let winItem = NSMenuItem()
        let win = NSMenu(title: "Window")
        let nw = NSMenuItem(title: L.newShelf, action: #selector(newShelfAction(_:)), keyEquivalent: "n")
        nw.target = self
        win.addItem(nw)
        win.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.windowsMenu = win
        return main
    }

    @objc func newShelfAction(_ sender: Any?) { ShelfManager.shared.newShelf() }
}
