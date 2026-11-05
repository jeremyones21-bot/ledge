import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A recorded key combination. Modifiers use the Carbon mask, the same encoding the original
/// stores in RegisteredKeyboardActionCombinations.
struct KeyCombo: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    var display: String {
        var s = ""
        if modifiers & UInt32(controlKey) != 0 { s += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { s += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { s += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { s += "⌘" }
        return s + KeyCombo.keyName(Int(keyCode))
    }

    static func carbon(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        var m: UInt32 = 0
        if flags.contains(.command) { m |= UInt32(cmdKey) }
        if flags.contains(.shift) { m |= UInt32(shiftKey) }
        if flags.contains(.option) { m |= UInt32(optionKey) }
        if flags.contains(.control) { m |= UInt32(controlKey) }
        return m
    }

    var cocoaModifiers: NSEvent.ModifierFlags {
        var f: NSEvent.ModifierFlags = []
        if modifiers & UInt32(cmdKey) != 0 { f.insert(.command) }
        if modifiers & UInt32(shiftKey) != 0 { f.insert(.shift) }
        if modifiers & UInt32(optionKey) != 0 { f.insert(.option) }
        if modifiers & UInt32(controlKey) != 0 { f.insert(.control) }
        return f
    }

    func matches(_ e: NSEvent) -> Bool {
        UInt32(e.keyCode) == keyCode && KeyCombo.carbon(e.modifierFlags) == modifiers
    }

    /// Key names from the current keyboard layout; positional key codes are translated so a
    /// combo recorded on one layout still reads right.
    static func keyName(_ code: Int) -> String {
        let named: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Escape: "⎋", kVK_Delete: "⌫",
            kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑",
            kVK_DownArrow: "↓", kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let n = named[code] { return n }
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return "?" }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0
        var chars = [UniChar](repeating: 0, count: 4)
        var len = 0
        let status = data.withUnsafeBytes { raw -> OSStatus in
            let layout = raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!
            return UCKeyTranslate(layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                  OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
        }
        guard status == noErr, len > 0 else { return "?" }
        return String(utf16CodeUnits: chars, count: len).uppercased()
    }

    /// For menu items: the key equivalent string, or nil if the key has none.
    var menuKey: String? {
        let map: [Int: String] = [kVK_Space: " ", kVK_Return: "\r", kVK_Tab: "\t", kVK_Delete: "\u{8}",
                                  kVK_LeftArrow: String(UnicodeScalar(NSLeftArrowFunctionKey)!),
                                  kVK_RightArrow: String(UnicodeScalar(NSRightArrowFunctionKey)!)]
        if let m = map[Int(keyCode)] { return m }
        let n = KeyCombo.keyName(Int(keyCode))
        return n.count == 1 ? n.lowercased() : nil
    }
}

/// Every keyboard action, with the original's identifiers and default combinations.
enum KeyAction: String, CaseIterable, Identifiable {
    // Global
    case newShelf, newClipboardShelf, selectShelf, openRecentShelf, toggleDockShelves, closeAllShelves
    // Shelf
    case close, quickLook, dock, dockLeft, dockRight, commandBar, clearContents, copyContents, pasteContents, actionMenu, openDetailView

    var id: String { rawValue }

    var isGlobal: Bool {
        switch self {
        case .newShelf, .newClipboardShelf, .selectShelf, .openRecentShelf, .toggleDockShelves, .closeAllShelves: true
        default: false
        }
    }

    var title: String {
        switch self {
        case .newShelf: "New Shelf"
        case .newClipboardShelf: "New Clipboard Shelf"
        case .selectShelf: "Select Shelf"
        case .openRecentShelf: "Reopen Last Closed Shelf"
        case .toggleDockShelves: "Toggle Docking for All Shelves"
        case .closeAllShelves: "Close All Shelves"
        case .close: "Close"
        case .quickLook: "Quick Look"
        case .dock: "Dock to Nearest Edge"
        case .dockLeft: "Dock to Left Edge"
        case .dockRight: "Dock to Right Edge"
        case .commandBar: "Open Command Bar"
        case .clearContents: "Clear Shelf Content"
        case .copyContents: "Copy Shelf Content"
        case .pasteContents: "Paste"
        case .actionMenu: "Open Action Menu"
        case .openDetailView: "Open Detail View"
        }
    }

    var defaultCombo: KeyCombo {
        let optShift = UInt32(optionKey | shiftKey)
        switch self {
        case .newShelf: return KeyCombo(keyCode: UInt32(kVK_Space), modifiers: optShift)
        case .newClipboardShelf: return KeyCombo(keyCode: UInt32(kVK_ANSI_A), modifiers: optShift)
        case .selectShelf: return KeyCombo(keyCode: UInt32(kVK_ANSI_S), modifiers: optShift)
        case .openRecentShelf: return KeyCombo(keyCode: UInt32(kVK_ANSI_R), modifiers: optShift)
        case .toggleDockShelves: return KeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: optShift)
        case .closeAllShelves: return KeyCombo(keyCode: UInt32(kVK_ANSI_W), modifiers: UInt32(controlKey | optionKey))
        case .close: return KeyCombo(keyCode: UInt32(kVK_ANSI_W), modifiers: UInt32(cmdKey))
        case .quickLook: return KeyCombo(keyCode: UInt32(kVK_Space), modifiers: 0)
        case .dock: return KeyCombo(keyCode: UInt32(kVK_ANSI_D), modifiers: UInt32(shiftKey))
        case .dockLeft: return KeyCombo(keyCode: UInt32(kVK_LeftArrow), modifiers: UInt32(shiftKey))
        case .dockRight: return KeyCombo(keyCode: UInt32(kVK_RightArrow), modifiers: UInt32(shiftKey))
        case .commandBar: return KeyCombo(keyCode: UInt32(kVK_ANSI_K), modifiers: UInt32(cmdKey))
        case .clearContents: return KeyCombo(keyCode: UInt32(kVK_Delete), modifiers: 0)
        case .copyContents: return KeyCombo(keyCode: UInt32(kVK_ANSI_C), modifiers: UInt32(cmdKey))
        case .pasteContents: return KeyCombo(keyCode: UInt32(kVK_ANSI_V), modifiers: UInt32(cmdKey))
        case .actionMenu: return KeyCombo(keyCode: UInt32(kVK_Return), modifiers: 0)
        case .openDetailView: return KeyCombo(keyCode: UInt32(kVK_Tab), modifiers: 0)
        }
    }

    /// Off by default in the original: they have combinations but aren't in RegisteredKeyboardActionIdentifiers.
    var enabledByDefault: Bool {
        switch self {
        case .openRecentShelf, .toggleDockShelves, .closeAllShelves, .openDetailView: false
        default: true
        }
    }
}

final class Keys: ObservableObject {
    static let shared = Keys()
    var perform: ((KeyAction) -> Void)?

    private var refs: [EventHotKeyRef] = []
    private var ids: [UInt32: KeyAction] = [:]
    private var installed = false

    func combo(_ a: KeyAction) -> KeyCombo {
        if let data = UserDefaults.standard.data(forKey: "key.\(a.rawValue)"),
           let c = try? JSONDecoder().decode(KeyCombo.self, from: data) { return c }
        return a.defaultCombo
    }

    func enabled(_ a: KeyAction) -> Bool {
        UserDefaults.standard.object(forKey: "key.\(a.rawValue).enabled") as? Bool ?? a.enabledByDefault
    }

    /// The enabled action that already uses `c`, other than `a`.
    func conflict(_ c: KeyCombo, except a: KeyAction) -> KeyAction? {
        KeyAction.allCases.first { $0 != a && enabled($0) && combo($0) == c && ($0.isGlobal || a.isGlobal || true) }
    }

    func set(_ c: KeyCombo, for a: KeyAction) {
        UserDefaults.standard.set(try? JSONEncoder().encode(c), forKey: "key.\(a.rawValue)")
        objectWillChange.send()
        reload()
    }

    func setEnabled(_ on: Bool, for a: KeyAction) {
        UserDefaults.standard.set(on, forKey: "key.\(a.rawValue).enabled")
        objectWillChange.send()
        reload()
    }

    func restoreDefaults() {
        for a in KeyAction.allCases {
            UserDefaults.standard.removeObject(forKey: "key.\(a.rawValue)")
            UserDefaults.standard.removeObject(forKey: "key.\(a.rawValue).enabled")
        }
        objectWillChange.send()
        reload()
    }

    /// Shelf shortcut for a key event, if any (handled by the key shelf window).
    func shelfAction(for e: NSEvent) -> KeyAction? {
        KeyAction.allCases.first { !$0.isGlobal && enabled($0) && combo($0).matches(e) }
    }

    /// Registers global shortcuts with Carbon, which needs no Accessibility permission.
    /// Returns the actions the system refused (combination taken).
    @discardableResult
    func reload() -> [KeyAction] {
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                let key = hk.id
                DispatchQueue.main.async {
                    if let a = Keys.shared.ids[key] { Keys.shared.perform?(a) }
                }
                return noErr
            }, 1, &spec, nil, nil)
        }
        for r in refs { UnregisterEventHotKey(r) }
        refs.removeAll()
        ids.removeAll()
        var failed: [KeyAction] = []
        for (i, a) in KeyAction.allCases.enumerated() where a.isGlobal && enabled(a) {
            let c = combo(a)
            var ref: EventHotKeyRef?
            let hid = EventHotKeyID(signature: OSType(0x4C444745), id: UInt32(i + 1)) // 'LDGE'
            if RegisterEventHotKey(c.keyCode, c.modifiers, hid, GetApplicationEventTarget(), 0, &ref) == noErr, let ref {
                refs.append(ref)
                ids[UInt32(i + 1)] = a
            } else {
                failed.append(a)
            }
        }
        return failed
    }

    /// Checks a combination before it is assigned (keyboard-action-validator.*).
    func validate(_ c: KeyCombo, for a: KeyAction) -> String? {
        if a.isGlobal {
            let strong = UInt32(cmdKey | controlKey | optionKey)
            if c.modifiers & strong == 0 { return L.invalidCombination }
        }
        if let other = conflict(c, except: a) { _ = other; return L.inUseByApp }
        if a.isGlobal {
            // Try registering it on its own to see whether the system holds it.
            var ref: EventHotKeyRef?
            let hid = EventHotKeyID(signature: OSType(0x4C445450), id: 999)
            let st = RegisterEventHotKey(c.keyCode, c.modifiers, hid, GetApplicationEventTarget(), 0, &ref)
            if let ref { UnregisterEventHotKey(ref) }
            if st != noErr && combo(a) != c { return L.inUseBySystem }
        }
        return nil
    }
}

// MARK: - Recorder

struct ShortcutRecorder: NSViewRepresentable {
    let action: KeyAction
    @ObservedObject var keys = Keys.shared

    func makeNSView(context: Context) -> RecorderView {
        let v = RecorderView()
        v.action = action
        return v
    }
    func updateNSView(_ v: RecorderView, context: Context) {
        v.combo = keys.combo(action)
        v.isEnabled = keys.enabled(action)
    }
}

final class RecorderView: NSView {
    var action: KeyAction = .newShelf
    var combo: KeyCombo? { didSet { needsDisplay = true } }
    var isEnabled = true { didSet { needsDisplay = true } }
    private var recording = false { didSet { needsDisplay = true } }
    private var monitor: Any?

    override var acceptsFirstResponder: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: 120, height: 22) }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 0.5, dy: 0.5)
        let p = NSBezierPath(roundedRect: r, xRadius: 5, yRadius: 5)
        (recording ? NSColor.controlAccentColor.withAlphaComponent(0.12) : NSColor.controlBackgroundColor).setFill()
        p.fill()
        (recording ? NSColor.controlAccentColor : NSColor.separatorColor).setStroke()
        p.lineWidth = recording ? 2 : 1
        p.stroke()
        let text = recording ? "Press keys…" : (combo?.display ?? "")
        let color: NSColor = recording ? .secondaryLabelColor : (isEnabled ? .labelColor : .tertiaryLabelColor)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: color]
        let s = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2), withAttributes: attrs)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        guard !recording else { return }
        recording = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] e in
            self?.capture(e)
            return nil
        }
    }

    override func resignFirstResponder() -> Bool { stop(); return true }

    private func stop() {
        recording = false
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private func capture(_ e: NSEvent) {
        if e.keyCode == UInt16(kVK_Escape) && KeyCombo.carbon(e.modifierFlags) == 0 { stop(); return }
        let c = KeyCombo(keyCode: UInt32(e.keyCode), modifiers: KeyCombo.carbon(e.modifierFlags))
        stop()
        if let err = Keys.shared.validate(c, for: action) {
            let a = NSAlert()
            a.messageText = L.cannotAssign
            a.informativeText = err
            a.runModal()
            return
        }
        Keys.shared.set(c, for: action)
    }
}
