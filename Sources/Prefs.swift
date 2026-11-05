import AppKit

/// UserDefaults keys. Names follow the original's defaults domain where one exists.
enum PK {
    static let shakeEnabled = "ShakeGestureEnabled"
    static let shakeSensitivity = "ShakeGestureSensitivity"
    static let modifierEnabled = "ShelfTriggerModifierKeyEnabled"
    static let modifierKey = "ShelfTriggerModifierKey"
    static let notchEnabled = "NotchDragEnabled"
    static let notchHighlight = "NotchDragHighlightBehavior"
    static let shelfLocation = "DefaultShelfLocation"
    static let inbound = "InboundItemsBehavior"
    static let doubleClick = "DoubleClickAction"
    static let doubleClickEdge = "DoubleClickEdgeAction"
    static let outboundDrag = "ShelfOutboundDragBehavior"
    static let alwaysCopy = "AlwaysCopyDraggedContent"
    static let plainText = "DraggableTextForcesPlainText"
    static let retract = "ShelfRetractionEnabled"
    static let snap = "SnapWindowsEnabled"
    static let colorLabels = "ColorLabelsEnabled"
    static let autoCloseDetail = "AutoCloseDetailView"
    static let takesFocus = "ShelfTakesFocus"
    static let restrictSpace = "KeepInSpace"
    static let showMenuBar = "ShowMenuBarIcon"
    static let menuBarIcon = "PreferredMenuBarIconIdentifier"
    static let showInDock = "PrefersShowInDock"
    static let ignoredApps = "IgnoredApplications"
    static let favoriteActions = "FileOperationMainMenuIdentifiers"
    static let recentActions = "RecentActions"
    static let displayMode = "LastOutlineDisplayMode"
    static let sawLoginPrompt = "HasSeenLaunchAtLoginDialog"
    static let lastDestination = "LastActionDestination"
    static let lastOpenWithApp = "LastOpenWithApplication"
    static let instantEnabled = "InstantActionsEnabled"
    static let intelligentNames = "IntelligentShelfNameEnabled"
    static let instantClose = "InstantActionsClosesShelf"
    static let instantActions = "InstantActions"
}

enum ShakeSensitivity: Int, CaseIterable, Identifiable {
    case normal, high, highest
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .normal: "Default Sensitivity"
        case .high: "High Sensitivity"
        case .highest: "Highest Sensitivity"
        }
    }
    /// Minimum horizontal travel between direction changes, direction changes needed, time window.
    var params: (distance: CGFloat, reversals: Int, window: TimeInterval) {
        switch self {
        case .normal: (42, 3, 0.75)
        case .high: (28, 3, 0.85)
        case .highest: (16, 2, 0.9)
        }
    }
}

enum TriggerModifier: String, CaseIterable, Identifiable {
    case command, control, shift
    var id: String { rawValue }
    var title: String {
        switch self {
        case .command: "Using ⌘ Command key"
        case .control: "Using ⌃ Control key"
        case .shift: "Using ⇧ Shift key"
        }
    }
    var flag: NSEvent.ModifierFlags {
        switch self {
        case .command: .command
        case .control: .control
        case .shift: .shift
        }
    }
}

enum NotchHighlight: Int, CaseIterable, Identifiable {
    case always, hover, never
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .always: "Always Highlight While Dragging"
        case .hover: "Highlight When Hovering Over Notch"
        case .never: "No Highlighting"
        }
    }
}

enum ShelfLocation: String, CaseIterable, Identifiable {
    case cursor, center, topLeft = "top-left", topRight = "top-right", bottomLeft = "bottom-left", bottomRight = "bottom-right"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cursor: "Near Cursor"
        case .center: "Center"
        case .topLeft: "Top Left Corner"
        case .topRight: "Top Right Corner"
        case .bottomLeft: "Bottom Left Corner"
        case .bottomRight: "Bottom Right Corner"
        }
    }
}

enum InboundBehavior: String, CaseIterable, Identifiable {
    case newShelf = "new", visible, lastActive = "last-active"
    var id: String { rawValue }
    var title: String {
        switch self {
        case .newShelf: "Show in New Shelf"
        case .visible: "Add to Visible Shelf"
        case .lastActive: "Add to Last Active Shelf"
        }
    }
}

enum DoubleClickAction: Int, CaseIterable, Identifiable {
    case open, quickLook, reveal, nothing
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .open: "Open Files"
        case .quickLook: "Quick Look"
        case .reveal: "Reveal in Finder"
        case .nothing: "No Action"
        }
    }
}

enum EdgeDoubleClick: Int, CaseIterable, Identifiable {
    case dock, retract, none
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .dock: "Dock Shelf"
        case .retract: "Retract Shelf"
        case .none: "No Action"
        }
    }
}

enum OutboundDrag: String, CaseIterable, Identifiable {
    case automatic, close, open
    var id: String { rawValue }
    var title: String {
        switch self {
        case .automatic: "Only when items are moved"
        case .close: "Always"
        case .open: "Never (when possible)"
        }
    }
}

enum MenuBarIcon: String, CaseIterable, Identifiable {
    case traditional, traditionalFilled = "traditional-filled", document, documentTilted = "document-tilted", minimal
    var id: String { rawValue }
    var title: String {
        switch self {
        case .traditional: "Traditional"
        case .traditionalFilled: "Traditional (Fill)"
        case .document: "Document"
        case .documentTilted: "Document 2"
        case .minimal: "Minimalistic"
        }
    }
    var image: NSImage {
        let name: String
        var rotate: CGFloat = 0
        switch self {
        case .traditional: name = "tray"
        case .traditionalFilled: name = "tray.fill"
        case .document: name = "doc"
        case .documentTilted: name = "doc"; rotate = -14
        case .minimal: name = "square.dashed"
        }
        let base = NSImage(systemSymbolName: name, accessibilityDescription: L.app)!
            .withSymbolConfiguration(.init(pointSize: 14, weight: .regular))!
        guard rotate != 0 else { base.isTemplate = true; return base }
        let s = NSSize(width: 18, height: 18)
        let img = NSImage(size: s, flipped: false) { r in
            let t = NSAffineTransform()
            t.translateX(by: r.midX, yBy: r.midY)
            t.rotate(byDegrees: rotate)
            t.concat()
            base.draw(in: NSRect(x: -base.size.width / 2, y: -base.size.height / 2,
                                 width: base.size.width, height: base.size.height))
            return true
        }
        img.isTemplate = true
        return img
    }
}

enum Prefs {
    static let d = UserDefaults.standard

    static func registerDefaults() {
        d.register(defaults: [
            PK.shakeEnabled: true,
            PK.shakeSensitivity: ShakeSensitivity.normal.rawValue,
            PK.modifierEnabled: false,
            PK.modifierKey: TriggerModifier.shift.rawValue,
            PK.notchEnabled: true,
            PK.notchHighlight: NotchHighlight.always.rawValue,
            PK.shelfLocation: ShelfLocation.cursor.rawValue,
            PK.inbound: InboundBehavior.newShelf.rawValue,
            PK.doubleClick: DoubleClickAction.open.rawValue,
            PK.doubleClickEdge: EdgeDoubleClick.dock.rawValue,
            PK.outboundDrag: OutboundDrag.automatic.rawValue,
            PK.alwaysCopy: false,
            PK.plainText: false,
            PK.retract: true,
            PK.snap: true,
            PK.colorLabels: false,
            PK.autoCloseDetail: false,
            PK.takesFocus: false,
            PK.restrictSpace: false,
            PK.showMenuBar: true,
            PK.menuBarIcon: MenuBarIcon.traditional.rawValue,
            PK.showInDock: false,
            PK.ignoredApps: [String](),
            PK.favoriteActions: ["file_op_copy", "file_op_move"],
            PK.recentActions: [String](),
            PK.displayMode: 0,
        ])
    }

    static var shakeEnabled: Bool { d.bool(forKey: PK.shakeEnabled) }
    static var shakeSensitivity: ShakeSensitivity { ShakeSensitivity(rawValue: d.integer(forKey: PK.shakeSensitivity)) ?? .normal }
    static var modifierEnabled: Bool { d.bool(forKey: PK.modifierEnabled) }
    static var modifierKey: TriggerModifier { TriggerModifier(rawValue: d.string(forKey: PK.modifierKey) ?? "") ?? .shift }
    static var notchEnabled: Bool { d.bool(forKey: PK.notchEnabled) }
    static var notchHighlight: NotchHighlight { NotchHighlight(rawValue: d.integer(forKey: PK.notchHighlight)) ?? .always }
    static var shelfLocation: ShelfLocation { ShelfLocation(rawValue: d.string(forKey: PK.shelfLocation) ?? "") ?? .cursor }
    static var inbound: InboundBehavior { InboundBehavior(rawValue: d.string(forKey: PK.inbound) ?? "") ?? .newShelf }
    static var doubleClick: DoubleClickAction { DoubleClickAction(rawValue: d.integer(forKey: PK.doubleClick)) ?? .open }
    static var doubleClickEdge: EdgeDoubleClick { EdgeDoubleClick(rawValue: d.integer(forKey: PK.doubleClickEdge)) ?? .dock }
    static var outboundDrag: OutboundDrag { OutboundDrag(rawValue: d.string(forKey: PK.outboundDrag) ?? "") ?? .automatic }
    static var alwaysCopy: Bool { d.bool(forKey: PK.alwaysCopy) }
    static var plainText: Bool { d.bool(forKey: PK.plainText) }
    static var retract: Bool { d.bool(forKey: PK.retract) }
    static var snap: Bool { d.bool(forKey: PK.snap) }
    static var colorLabels: Bool { d.bool(forKey: PK.colorLabels) }
    static var autoCloseDetail: Bool { d.bool(forKey: PK.autoCloseDetail) }
    static var takesFocus: Bool { d.bool(forKey: PK.takesFocus) }
    static var restrictSpace: Bool { d.bool(forKey: PK.restrictSpace) }
    static var ignoredApps: [String] { d.stringArray(forKey: PK.ignoredApps) ?? [] }
    static var favoriteActions: [String] { d.stringArray(forKey: PK.favoriteActions) ?? [] }

    static var recentActions: [String] {
        get { d.stringArray(forKey: PK.recentActions) ?? [] }
        set { d.set(Array(newValue.prefix(5)), forKey: PK.recentActions) }
    }
    static func noteRecentAction(_ id: String) {
        var r = recentActions.filter { $0 != id }
        r.insert(id, at: 0)
        recentActions = r
    }
}

/// Where Ledge keeps the files it creates.
enum Dirs {
    static var support: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(L.app, isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    /// Raw data dropped without a file (text clippings, images from browsers, promises).
    static var temporary: URL { make(support.appendingPathComponent("Temporary", isDirectory: true)) }
    /// "Action Generated Files" (output-root-directory.name).
    static var output: URL { make(support.appendingPathComponent("Action Generated Files", isDirectory: true)) }
    static func temp(_ sub: String) -> URL { make(temporary.appendingPathComponent(sub, isDirectory: true)) }
    static func output(_ sub: String) -> URL { make(output.appendingPathComponent(sub, isDirectory: true)) }
    static var shelvesFile: URL { support.appendingPathComponent("shelves.json") }

    private static func make(_ u: URL) -> URL {
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// A path in `dir` named `name` that doesn't exist yet ("Name 2.ext", "Name 3.ext", …).
    static func unique(_ name: String, in dir: URL) -> URL {
        let fm = FileManager.default
        var u = dir.appendingPathComponent(name)
        guard fm.fileExists(atPath: u.path) else { return u }
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var n = 2
        repeat {
            let candidate = ext.isEmpty ? "\(stem) \(n)" : "\(stem) \(n).\(ext)"
            u = dir.appendingPathComponent(candidate)
            n += 1
        } while fm.fileExists(atPath: u.path)
        return u
    }
}
