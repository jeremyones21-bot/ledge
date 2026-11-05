import AppKit
import CoreServices
import UniformTypeIdentifiers

/// Watches a folder with FSEvents and reports files that appear in it.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onFiles: ([URL]) -> Void
    let root: URL
    let recursive: Bool

    init(_ root: URL, recursive: Bool, onFiles: @escaping ([URL]) -> Void) {
        self.root = root.standardizedFileURL
        self.recursive = recursive
        self.onFiles = onFiles
    }

    func start() -> Bool {
        stop()
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, count, paths, flags, _ in
            guard let info else { return }
            let me = Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            var urls: [URL] = []
            for i in 0..<count {
                let f = flags[i]
                let isFile = f & UInt32(kFSEventStreamEventFlagItemIsFile) != 0
                let made = f & UInt32(kFSEventStreamEventFlagItemCreated | kFSEventStreamEventFlagItemRenamed) != 0
                guard isFile, made, i < list.count else { continue }
                let u = URL(fileURLWithPath: list[i])
                guard FileManager.default.fileExists(atPath: u.path) else { continue }  // renamed away
                if !me.recursive && u.deletingLastPathComponent().standardizedFileURL.path != me.root.path { continue }
                urls.append(u)
            }
            if !urls.isEmpty { DispatchQueue.main.async { me.onFiles(urls) } }
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        guard let s = FSEventStreamCreate(nil, cb, &ctx, [root.path] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.3, flags) else {
            return false
        }
        FSEventStreamSetDispatchQueue(s, .main)
        guard FSEventStreamStart(s) else { FSEventStreamRelease(s); return false }
        stream = s
        return true
    }

    func stop() {
        guard let s = stream else { return }
        FSEventStreamStop(s)
        FSEventStreamInvalidate(s)
        FSEventStreamRelease(s)
        stream = nil
    }

    deinit { stop() }

    /// Files still being written (browser downloads, hidden temp files) are skipped.
    static func isPartial(_ u: URL) -> Bool {
        let n = u.lastPathComponent
        return n.hasPrefix(".") || ["crdownload", "download", "part", "partial", "tmp"].contains(u.pathExtension.lowercased())
    }
}

// MARK: - Folder Monitoring model (directory-observation.*, watched-folders.*)

struct FolderRule: Codable, Identifiable, Equatable {
    enum Criterion: String, Codable, CaseIterable, Identifiable {
        case filename, fileextension, kind, filesize
        var id: String { rawValue }
        var title: String {
            switch self {
            case .filename: "File name"
            case .fileextension: "File extension"
            case .kind: "Kind"
            case .filesize: "File size"
            }
        }
        var operators: [Operator] {
            switch self {
            case .filename, .fileextension: [.contains, .doesnotcontain, .beginswith, .endswith, .equals, .doesnotequal]
            case .kind: [.equals, .doesnotequal]
            case .filesize: [.greaterthan, .lessthan]
            }
        }
    }
    enum Operator: String, Codable, CaseIterable, Identifiable {
        case contains, doesnotcontain, beginswith, endswith, equals, doesnotequal, greaterthan, lessthan
        var id: String { rawValue }
        var title: String {
            switch self {
            case .contains: "Contains"
            case .doesnotcontain: "Does not contain"
            case .beginswith: "Begins with"
            case .endswith: "Ends with"
            case .equals: "Is"
            case .doesnotequal: "Is not"
            case .greaterthan: "Greater than"
            case .lessthan: "Less than"
            }
        }
    }
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case application, archive, audio, document, folder, image, pdf, presentation, text, video
        var id: String { rawValue }
        var title: String { self == .pdf ? "PDF" : rawValue.capitalized }
        func matches(_ t: UTType?) -> Bool {
            guard let t else { return false }
            switch self {
            case .application: return t.conforms(to: .application)
            case .archive: return t.conforms(to: .archive)
            case .audio: return t.conforms(to: .audio)
            case .document: return t.conforms(to: .compositeContent) || t.conforms(to: .text) || t.conforms(to: .spreadsheet) || t.conforms(to: .presentation)
            case .folder: return t.conforms(to: .folder)
            case .image: return t.conforms(to: .image)
            case .pdf: return t.conforms(to: .pdf)
            case .presentation: return t.conforms(to: .presentation)
            case .text: return t.conforms(to: .text)
            case .video: return t.conforms(to: .movie) || t.conforms(to: .video)
            }
        }
    }

    var id = UUID()
    var criterion: Criterion = .filename
    var op: Operator = .contains
    var value = ""
    var kind: Kind = .image
    /// File size in MB.
    var size: Double = 1

    func matches(_ u: URL, caseSensitive: Bool) -> Bool {
        switch criterion {
        case .kind:
            let t = (try? u.resourceValues(forKeys: [.contentTypeKey]))?.contentType ?? UTType(filenameExtension: u.pathExtension)
            let m = kind.matches(t)
            return op == .doesnotequal ? !m : m
        case .filesize:
            let mb = Double(ShelfItem.diskSize(u)) / 1_000_000
            return op == .greaterthan ? mb > size : mb < size
        case .filename, .fileextension:
            var subject = criterion == .filename ? u.deletingPathExtension().lastPathComponent : u.pathExtension
            var v = value
            if !caseSensitive { subject = subject.lowercased(); v = v.lowercased() }
            switch op {
            case .contains: return subject.contains(v)
            case .doesnotcontain: return !subject.contains(v)
            case .beginswith: return subject.hasPrefix(v)
            case .endswith: return subject.hasSuffix(v)
            case .equals: return subject == v
            case .doesnotequal: return subject != v
            default: return true
            }
        }
    }
}

struct WatchedFolder: Codable, Identifiable, Equatable {
    var id = UUID()
    var path: String
    var bookmark: Data?
    var rules: [FolderRule] = []
    var matchAll = true          // watched-folders.operator: And / Or
    var caseSensitive = false
    var includeSubfolders = false
    var delay = false            // "Wait 3 seconds after the last detected file"
    var shelfPerFile = false
    var enabled = true

    var url: URL { URL(fileURLWithPath: path) }
    var name: String { FileManager.default.displayName(atPath: path) }

    func accepts(_ u: URL) -> Bool {
        guard !rules.isEmpty else { return true }
        return matchAll ? rules.allSatisfy { $0.matches(u, caseSensitive: caseSensitive) }
                        : rules.contains { $0.matches(u, caseSensitive: caseSensitive) }
    }
}

enum WatchStatus: Equatable {
    case active, stopped, missing, denied
    /// directory-observation.status-button.*
    var title: String {
        switch self {
        case .active: "Active"
        case .stopped: "Stopped"
        case .missing, .denied: "1 issue"
        }
    }
}

/// Runs every monitored folder and the Screenshot Shelf.
final class FolderMonitor: ObservableObject {
    static let shared = FolderMonitor()
    @Published var folders: [WatchedFolder] = []
    @Published private(set) var status: [UUID: WatchStatus] = [:]
    private var watchers: [UUID: FolderWatcher] = [:]
    private var pending: [UUID: [URL]] = [:]
    private var timers: [UUID: Timer] = [:]
    /// The shelf each folder last filled (new files join it unless "one shelf per file").
    private var shelves: [UUID: Shelf] = [:]

    private let key = "WatchedFolders"

    func load() {
        if let d = UserDefaults.standard.data(forKey: key), let f = try? JSONDecoder().decode([WatchedFolder].self, from: d) {
            folders = f
        }
        restart()
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(folders), forKey: key)
        restart()
    }

    func restart() {
        watchers.values.forEach { $0.stop() }
        watchers.removeAll()
        var st: [UUID: WatchStatus] = [:]
        for f in folders {
            guard f.enabled else { st[f.id] = .stopped; continue }
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: f.path, isDirectory: &isDir), isDir.boolValue else { st[f.id] = .missing; continue }
            guard FileManager.default.isReadableFile(atPath: f.path) else { st[f.id] = .denied; continue }
            let folder = f
            let w = FolderWatcher(f.url, recursive: f.includeSubfolders) { [weak self] urls in self?.found(urls, in: folder) }
            st[f.id] = w.start() ? .active : .denied
            watchers[f.id] = w
        }
        status = st
        ScreenshotShelf.shared.restart()
    }

    /// directory-observation.list.picker.*
    func addFolder() -> String? {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = "Select Folder"
        p.message = "Pick a folder for which new files should be automatically shown in a shelf"
        NSApp.activate(ignoringOtherApps: true)
        guard p.runModal() == .OK, let u = p.url else { return nil }
        if folders.contains(where: { $0.url.standardizedFileURL == u.standardizedFileURL }) {
            return "This folder has already been added."
        }
        if ScreenshotShelf.shared.enabled, ScreenshotShelf.shared.folder.standardizedFileURL == u.standardizedFileURL {
            return "This folder is currently in use by the Screenshot shelf feature and cannot be monitored. To enable Folder Monitoring for this folder, please disable the Screenshot Shelf feature."
        }
        folders.append(WatchedFolder(path: u.path, bookmark: try? u.bookmarkData()))
        save()
        return nil
    }

    private func found(_ urls: [URL], in folder: WatchedFolder) {
        let fresh = urls.filter { !FolderWatcher.isPartial($0) && folder.accepts($0) }
        guard !fresh.isEmpty else { return }
        pending[folder.id, default: []].append(contentsOf: fresh)
        timers[folder.id]?.invalidate()
        // A short settle so files finish writing; "Delay processing" waits 3 seconds after the last one.
        timers[folder.id] = Timer.scheduledTimer(withTimeInterval: folder.delay ? 3 : 0.6, repeats: false) { [weak self] _ in
            self?.deliver(folder)
        }
    }

    private func deliver(_ folder: WatchedFolder) {
        let urls = Array(Set(pending[folder.id] ?? [])).filter { FileManager.default.fileExists(atPath: $0.path) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        pending[folder.id] = nil
        guard !urls.isEmpty else { return }
        let items = urls.map { ShelfItem(file: $0) }
        // directory-observation.window-message: "New %1$@ in %2$@"
        let message = "New \(Shelf.describe(items).replacingOccurrences(of: "^1 ", with: "", options: .regularExpression)) in \(folder.name)"
        if folder.shelfPerFile {
            for i in items {
                let w = ShelfManager.shared.newShelf(items: [i])
                w.shelf.flash(message)
            }
            return
        }
        if let s = shelves[folder.id], let w = ShelfManager.shared.windows.first(where: { $0.shelf === s }) {
            _ = s.add(items)
            w.reveal()
            w.orderFrontRegardless()
            s.flash(message)
        } else {
            let w = ShelfManager.shared.newShelf(items: items)
            shelves[folder.id] = w.shelf
            w.shelf.flash(message)
        }
    }
}
