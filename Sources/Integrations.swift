import AppKit

enum URLCommands {
    static func handle(_ url: URL) {
        let m = ShelfManager.shared
        let host = url.host ?? url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        Log.write("URL command \(url.absoluteString)")
        switch host {
        case "new-shelf", "new": m.newShelf()
        case "clipboard": m.newShelfFromClipboard()
        case "reopen": m.restorePrevious()
        case "settings": AppDelegate.shared.openSettings()
        case "add":
            let paths = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.filter { $0.name == "path" }.compactMap(\.value) ?? []
            m.deliverInbound(paths.map { ShelfItem(file: URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath)) })
        default: break
        }
    }
}

/// preferences.install-alfred-workflow: writes Ledge's "Add to Ledge" workflow and opens it in Alfred.
enum AlfredWorkflow {
    static func install() {
        let bundleID = Bundle.main.bundleIdentifier ?? "com.jeremyjones.ledge"
        let trigger = UUID().uuidString, script = UUID().uuidString
        let plist: [String: Any] = [
            "bundleid": "\(bundleID).alfred",
            "name": "Add to \(L.app)",
            "description": "Adds the selected files to a new \(L.app) shelf",
            "readme": "Shows the selected files in a new \(L.app) shelf",
            "createdby": L.app,
            "version": "1.0",
            "disabled": false,
            "connections": [trigger: [["destinationuid": script, "modifiers": 0, "modifiersubtext": "", "vitoclose": false]], script: []],
            "objects": [
                ["type": "alfred.workflow.trigger.action", "uid": trigger, "version": 1,
                 "config": ["acceptsmulti": 1, "filetypes": [], "name": "Add to \(L.app)"]],
                ["type": "alfred.workflow.action.script", "uid": script, "version": 2,
                 "config": ["concurrently": false, "escaping": 102, "scriptargtype": 1, "scriptfile": "", "type": 11,
                            "script": "[[ $# -eq 0 ]] && exit 0\nopen -b \(bundleID) -- \"$@\""]],
            ],
            "uidata": [trigger: ["xpos": 205, "ypos": 235], script: ["xpos": 400, "ypos": 235]],
        ]
        let fm = FileManager.default
        let dir = Dirs.temp("Alfred").appendingPathComponent(UUID().uuidString)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let out = Dirs.temp("Alfred").appendingPathComponent("Add to \(L.app).alfredworkflow")
        try? fm.removeItem(at: out)
        do {
            let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try data.write(to: dir.appendingPathComponent("info.plist"))
            if let icon = NSApp.applicationIconImage.tiffRepresentation.flatMap(NSBitmapImageRep.init)?.representation(using: .png, properties: [:]) {
                try icon.write(to: dir.appendingPathComponent("icon.png"))
            }
            let zip = Process()
            zip.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            zip.currentDirectoryURL = dir
            zip.arguments = ["-q", "-r", out.path, "."]
            try zip.run()
            zip.waitUntilExit()
        } catch { fail(); return }
        let alfred = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.runningwithcrayons.Alfred")
        guard let alfred else { fail(); return }
        NSWorkspace.shared.open([out], withApplicationAt: alfred, configuration: NSWorkspace.OpenConfiguration())
    }

    private static func fail() {
        let a = NSAlert()
        a.messageText = "Could not open Alfred"
        a.informativeText = "Failed to open Alfred. Make sure you have Alfred installed and try again."
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }
}

/// about.logging-button "File Logging": when on, Ledge writes what it does to
/// ~/Library/Application Support/Ledge/Log Files/Ledge.log.
enum Log {
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "FileLoggingEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "FileLoggingEnabled"); if newValue { write("File logging turned on") } }
    }
    static var file: URL { Dirs.ensure(Dirs.support.appendingPathComponent("Log Files", isDirectory: true)).appendingPathComponent("\(L.app).log") }
    private static let queue = DispatchQueue(label: "ledge.log")

    static func write(_ s: String) {
        guard enabled else { return }
        let line = Data("\(ISO8601DateFormatter().string(from: Date())) \(s)\n".utf8)
        queue.async {
            if let h = try? FileHandle(forWritingTo: file) { h.seekToEndOfFile(); h.write(line); try? h.close() }
            else { try? line.write(to: file) }
        }
    }
}
