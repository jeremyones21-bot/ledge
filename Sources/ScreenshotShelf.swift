import AppKit
import SwiftUI

final class ScreenshotShelf: ObservableObject {
    static let shared = ScreenshotShelf()
    enum Distribution: String, CaseIterable, Identifiable {
        case newShelf = "new", existing = "append"
        var id: String { rawValue }
        var title: String { self == .newShelf ? "New shelf" : "Existing screenshot shelf" }
    }

    private let d = UserDefaults.standard
    @Published var enabled: Bool { didSet { d.set(enabled, forKey: "ScreenshotShelfEnabled"); restart() } }
    @Published var folderPath: String { didSet { d.set(folderPath, forKey: "ScreenshotShelfFolder"); restart() } }
    @Published var distribution: Distribution { didSet { d.set(distribution.rawValue, forKey: "ScreenshotShelfDistribution") } }
    @Published var copyToClipboard: Bool { didSet { d.set(copyToClipboard, forKey: "ScreenshotShelfClipboard") } }
    @Published var showMessage: Bool { didSet { d.set(showMessage, forKey: "UserScreenshotShowConfirmationMessage") } }
    var isSetUp: Bool { d.bool(forKey: "ScreenshotShelfSetUp") }

    private var watcher: FolderWatcher?
    private weak var lastShelf: Shelf?
    /// Set while the setup's test step waits for a screenshot.
    var onTestScreenshot: (() -> Void)?

    init() {
        enabled = d.bool(forKey: "ScreenshotShelfEnabled")
        folderPath = d.string(forKey: "ScreenshotShelfFolder") ?? ScreenshotShelf.systemFolder.path
        distribution = Distribution(rawValue: d.string(forKey: "ScreenshotShelfDistribution") ?? "") ?? .newShelf
        copyToClipboard = d.bool(forKey: "ScreenshotShelfClipboard")
        showMessage = d.object(forKey: "UserScreenshotShowConfirmationMessage") as? Bool ?? true
    }

    var folder: URL { URL(fileURLWithPath: folderPath) }

    /// Where macOS saves screenshots: com.apple.screencapture "location", else the Desktop.
    static var systemFolder: URL {
        if let p = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"), !p.isEmpty {
            return URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
    }

    func markSetUp() { d.set(true, forKey: "ScreenshotShelfSetUp") }

    func restart() {
        watcher?.stop()
        watcher = nil
        guard enabled || onTestScreenshot != nil else { return }
        let w = FolderWatcher(folder, recursive: false) { [weak self] urls in self?.found(urls) }
        if w.start() { watcher = w }
    }

    static func isScreenshot(_ u: URL) -> Bool {
        if let md = MDItemCreateWithURL(nil, u as CFURL),
           let v = MDItemCopyAttribute(md, "kMDItemIsScreenCapture" as CFString) as? Bool, v { return true }
        let n = u.lastPathComponent.lowercased()
        let image = ["png", "jpg", "jpeg", "heic", "tiff", "pdf", "gif"].contains(u.pathExtension.lowercased())
        return image && (n.hasPrefix("screenshot") || n.hasPrefix("screen shot") || n.hasPrefix("bildschirmfoto") || n.hasPrefix("capture"))
    }

    private func found(_ urls: [URL]) {
        // Spotlight tags the file a moment after it lands; check after a short wait.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            let shots = urls.filter { !FolderWatcher.isPartial($0) && FileManager.default.fileExists(atPath: $0.path) && Self.isScreenshot($0) }
            guard !shots.isEmpty else { return }
            if let test = self.onTestScreenshot { self.onTestScreenshot = nil; test(); self.restart(); return }
            guard self.enabled else { return }
            if self.copyToClipboard, let first = shots.first {
                NSPasteboard.general.clearContents()
                if let img = NSImage(contentsOf: first) { NSPasteboard.general.writeObjects([img]) }
            }
            let items = shots.map { ShelfItem(file: $0) }
            let message = "New screenshot in \(FileManager.default.displayName(atPath: self.folderPath))"  // shelf-message
            if self.distribution == .existing, let s = self.lastShelf,
               let w = ShelfManager.shared.windows.first(where: { $0.shelf === s }) {
                _ = s.add(items)
                w.reveal()
                w.orderFrontRegardless()
                if self.showMessage { s.flash(message) }
            } else {
                let w = ShelfManager.shared.newShelf(items: items)
                self.lastShelf = w.shelf
                if self.showMessage { w.shelf.flash(message) }
            }
        }
    }
}

// MARK: - Settings

struct ScreenshotSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var s = ScreenshotShelf.shared
    @State private var help: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Screenshot Shelf Settings").font(.title2.bold())
            Text("Automatically display new screenshots in a shelf.").foregroundStyle(.secondary)
            Form {
                Toggle("Enabled", isOn: $s.enabled)
                LabeledContent("Folder") {
                    HStack {
                        Text(FileManager.default.displayName(atPath: s.folderPath)).lineLimit(1)
                        Button("Pick Different Folder...") { pick() }
                    }
                }
                infoNote("The folder where your screenshots are stored. By default, this is the Desktop folder unless you've changed it in the Screenshot app.")
                Picker("Show screenshots in", selection: $s.distribution) {
                    ForEach(ScreenshotShelf.Distribution.allCases) { Text($0.title).tag($0) }
                }
                infoNote("By default, all screenshots will appear in a new shelf. Select \"Existing screenshot shelf\" if you prefer to add them to the shelf that's already open.")
                Toggle("Copy screenshot to clipboard", isOn: $s.copyToClipboard)
                infoNote("When enabled, screenshots will be automatically copied to your clipboard.")
                Toggle("Show confirmation message", isOn: $s.showMessage)
                infoNote("Enabled by default, this option shows a message below shelves triggered by screenshots, indicating they were opened because of a new screenshot.")
            }
            .formStyle(.grouped)
            .frame(height: 380)
            HStack {
                Button("Rerun Setup...") { ScreenshotSetup.present() }
                Spacer()
                Button(L.done) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private func infoNote(_ t: String) -> some View {
        Text(t).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }

    private func pick() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.directoryURL = s.folder
        p.prompt = "Choose Folder"
        p.message = "Choose the folder where your screenshots are saved."
        if p.runModal() == .OK, let u = p.url { s.folderPath = u.path }
    }
}

/// The setup flow (setup.*): intro, folder access, optional system thumbnail, test, done.
struct ScreenshotSetup: View {
    static func present() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Screenshot Shelf"  // window.header.title
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: ScreenshotSetup(close: { w.close() }))
        w.center()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        holder = w
    }
    private static var holder: NSWindow?

    let close: () -> Void
    @ObservedObject var s = ScreenshotShelf.shared
    @State private var step = 0
    @State private var waiting = false
    @State private var timedOut = false

    var body: some View {
        VStack(spacing: 16) {
            switch step {
            case 0:
                title("Automatically show new screenshots inside a \(L.app) shelf")
                body("To enjoy the enhanced screenshot experience, a quick setup is needed. Click the button below to get started.")
                Button("Start Setup") { step = 1 }.keyboardShortcut(.defaultAction)
            case 1:
                title("Grant Screenshot Folder Access")
                body("To enable \(L.app) to detect when a screenshot is captured, please grant access to the folder where your screenshots are saved.")
                HStack {
                    Text("Selected folder:").foregroundStyle(.secondary)
                    Text(FileManager.default.displayName(atPath: s.folderPath)).fontWeight(.semibold)
                }
                HStack {
                    Button("Select Different Folder...") { pick() }
                    Button(L.continue) {
                        if FileManager.default.isReadableFile(atPath: s.folderPath) { step = 2 }
                    }
                    .keyboardShortcut(.defaultAction)
                }
                if !FileManager.default.fileExists(atPath: s.folderPath) {
                    Text("The selected screenshots folder does not exist on disk.").foregroundStyle(.red).font(.caption)
                }
            case 2:
                title("Optional: Disable System Floating Thumbnail")
                body("Optionally disable the macOS screenshot thumbnail for a smoother operation. This allows \(L.app) to promptly import your screenshot. Press ⇧⌘5, open Options, and turn off Show Floating Thumbnail.")
                HStack {
                    Button("Skip this step") { step = 3 }
                    Button(L.continue) { step = 3 }.keyboardShortcut(.defaultAction)
                }
            case 3:
                title("Take a Screenshot")
                body("Time for a quick test! Capture a screenshot now, and once \(L.app) captures it, you'll see the confirmation screen.")
                if waiting && !timedOut {
                    ProgressView()
                    Text("Waiting for screenshot...").foregroundStyle(.secondary)
                }
                if timedOut {
                    Text("The test step has timed out. It took too long to capture the screenshot. You can retry or skip this step.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                HStack {
                    Button("Skip this step") { finish() }
                    if timedOut { Button("Retry") { startTest() } }
                }
            default:
                Image(systemName: "checkmark.circle.fill").font(.system(size: 44)).foregroundStyle(.green)
                title("Setup Completed")
                body("Setup complete! Your screenshots should now appear in \(L.app). You can adjust screenshot settings anytime in \(L.app)'s settings.")
                Button("Complete Setup") { s.markSetUp(); s.enabled = true; close() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(30)
        .frame(width: 520, height: 400)
        .onChange(of: step) { _, st in if st == 3 { startTest() } }
    }

    private func title(_ t: String) -> some View { Text(t).font(.title2.bold()).multilineTextAlignment(.center) }
    private func body(_ t: String) -> some View { Text(t).foregroundStyle(.secondary).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true) }

    private func pick() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.directoryURL = s.folder
        p.prompt = "Choose Folder"
        if p.runModal() == .OK, let u = p.url { s.folderPath = u.path }
    }

    private func startTest() {
        waiting = true
        timedOut = false
        s.onTestScreenshot = { waiting = false; step = 4 }
        s.restart()
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) {
            if step == 3 && waiting { timedOut = true; s.onTestScreenshot = nil; s.restart() }
        }
    }

    private func finish() {
        s.onTestScreenshot = nil
        step = 4
    }
}
