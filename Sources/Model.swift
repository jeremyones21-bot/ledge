import AppKit
import LinkPresentation
import ImageIO
import CoreServices
import UniformTypeIdentifiers
import QuickLookThumbnailing

enum ItemCategory { case image, video, pdf, folder, document, other }

/// One thing on a shelf: a file reference, a piece of text, or a web link.
final class ShelfItem: Identifiable, Hashable, ObservableObject {
    enum Kind: String, Codable { case file, text, link }

    let id: UUID
    let kind: Kind
    @Published var url: URL?          // file
    let text: String?                 // text
    let rtf: Data?                    // formatted text, if it came with any
    let link: URL?                    // link
    /// Created by Ledge in the temporary folder (raw data that had no file).
    let isTemporary: Bool
    @Published var thumbnail: NSImage?
    /// Second line in list rows: pixel size for images, page count for PDFs, duration for media.
    @Published var detail: String?
    private var detailLoaded = false

    init(id: UUID = UUID(), file: URL, temporary: Bool = false) {
        self.id = id; kind = .file; url = file.standardizedFileURL; text = nil; rtf = nil; link = nil; isTemporary = temporary
    }
    init(id: UUID = UUID(), text: String, rtf: Data? = nil) {
        self.id = id; kind = .text; url = nil; self.text = text; self.rtf = rtf; link = nil; isTemporary = false
    }
    init(id: UUID = UUID(), link: URL) {
        self.id = id; kind = .link; url = nil; text = nil; rtf = nil; self.link = link; isTemporary = false
    }

    static func == (a: ShelfItem, b: ShelfItem) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }

    var name: String {
        switch kind {
        case .file: return url.map { FileManager.default.displayName(atPath: $0.path) } ?? ""
        case .text:
            let t = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: " ")
            return t.count > 60 ? String(t.prefix(60)) + "…" : t
        case .link: return linkTitle ?? link?.host ?? link?.absoluteString ?? ""
        }
    }

    /// Page title for a dropped link, fetched with LinkPresentation.
    @Published var linkTitle: String?
    private var linkLoaded = false

    /// Title and site icon for a link item (the icon becomes its thumbnail).
    func loadLinkMetadata() {
        guard kind == .link, !linkLoaded, let link, link.scheme?.hasPrefix("http") == true else { return }
        linkLoaded = true
        let provider = LPMetadataProvider()
        provider.timeout = 10
        provider.startFetchingMetadata(for: link) { meta, _ in
            guard let meta else { return }
            let title = meta.title
            let iconProvider = meta.iconProvider ?? meta.imageProvider
            DispatchQueue.main.async { self.linkTitle = title }
            iconProvider?.loadObject(ofClass: NSImage.self) { obj, _ in
                if let img = obj as? NSImage { DispatchQueue.main.async { self.thumbnail = img } }
            }
        }
    }

    var exists: Bool {
        guard kind == .file, let url else { return true }
        return FileManager.default.fileExists(atPath: url.path)
    }

    var type: UTType? {
        guard kind == .file, let url else { return nil }
        if let t = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType { return t }
        return UTType(filenameExtension: url.pathExtension)
    }

    var category: ItemCategory {
        guard kind == .file else { return .document }
        guard let t = type else { return .other }
        if t.conforms(to: .folder) || t.conforms(to: .directory) && !t.conforms(to: .package) { return .folder }
        if t.conforms(to: .pdf) { return .pdf }
        if t.conforms(to: .image) { return .image }
        if t.conforms(to: .movie) || t.conforms(to: .video) { return .video }
        if t.conforms(to: .text) || t.conforms(to: .compositeContent) || t.conforms(to: .presentation)
            || t.conforms(to: .spreadsheet) { return .document }
        return .other
    }

    var isImage: Bool { category == .image }
    /// Shown as a portrait page (documents, web pages, PDFs), not in a square.
    var isPage: Bool { kind == .file && ![.image, .video, .folder].contains(category) }
    var isPDF: Bool { category == .pdf }
    var isTextFile: Bool { kind == .file && (type?.conforms(to: .text) ?? false) }

    var icon: NSImage {
        switch kind {
        case .file: return url.map { NSWorkspace.shared.icon(forFile: $0.path) } ?? NSImage()
        case .text: return NSWorkspace.shared.icon(for: .plainText)
        case .link: return NSWorkspace.shared.icon(for: .internetLocation)
        }
    }

    var size: Int64 {
        guard kind == .file, let url else { return Int64((text ?? "").utf8.count) }
        return Self.diskSize(url)
    }

    static func diskSize(_ url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileSizeKey, .isDirectoryKey]
        guard let v = try? url.resourceValues(forKeys: keys) else { return 0 }
        if v.isDirectory == true {
            var total: Int64 = 0
            let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
            while let f = e?.nextObject() as? URL {
                total += Int64((try? f.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
            return total
        }
        return Int64(v.fileSize ?? 0)
    }

    /// Loads a Quick Look thumbnail once; the icon is shown until it arrives.
    func loadThumbnail(size: CGFloat = 128) {
        if kind == .link { loadLinkMetadata(); return }
        guard thumbnail == nil, kind == .file, let url else { return }
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let box = isPage ? CGSize(width: size * 0.7, height: size) : CGSize(width: size, height: size)
        let req = QLThumbnailGenerator.Request(fileAt: url, size: box,
                                               scale: scale, representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: req) { rep, _ in
            guard let rep else { return }
            DispatchQueue.main.async { self.thumbnail = rep.nsImage }
        }
    }

    func loadDetail() {
        guard !detailLoaded, kind == .file, let url else { return }
        detailLoaded = true
        let cat = category
        DispatchQueue.global(qos: .utility).async {
            var d: String?
            switch cat {
            case .image:
                if let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                   let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
                   let w = p[kCGImagePropertyPixelWidth] as? Int, let h = p[kCGImagePropertyPixelHeight] as? Int {
                    d = "\(w)x\(h)"
                }
            case .pdf:
                if let doc = CGPDFDocument(url as CFURL) {
                    d = doc.numberOfPages == 1 ? "1 page" : "\(doc.numberOfPages) pages"  // file-metadata.pdf.pages
                }
            case .video:
                if let md = MDItemCreateWithURL(nil, url as CFURL),
                   let secs = MDItemCopyAttribute(md, kMDItemDurationSeconds) as? Double {
                    let s = Int(secs.rounded())
                    d = s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
                }
            default: break
            }
            DispatchQueue.main.async { self.detail = d }
        }
    }

    // MARK: Pasteboard

    /// What is put on a pasteboard when this item is dragged out or copied.
    var pasteboardWriter: NSPasteboardWriting {
        switch kind {
        case .file: return (url ?? URL(fileURLWithPath: "/")) as NSURL
        case .link: return (link ?? URL(string: "about:blank")!) as NSURL
        case .text:
            let p = NSPasteboardItem()
            p.setString(text ?? "", forType: .string)
            if let rtf, !Prefs.plainText { p.setData(rtf, forType: .rtf) }
            return p
        }
    }

    // MARK: Persistence

    struct Record: Codable {
        var id: UUID
        var kind: Kind
        var bookmark: Data?
        var path: String?
        var text: String?
        var rtf: Data?
        var link: URL?
        var temporary: Bool?
    }

    var record: Record {
        Record(id: id, kind: kind,
               bookmark: try? url?.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil),
               path: url?.path, text: text, rtf: rtf, link: link, temporary: isTemporary)
    }

    static func from(_ r: Record) -> ShelfItem? {
        switch r.kind {
        case .text: return r.text.map { ShelfItem(id: r.id, text: $0, rtf: r.rtf) }
        case .link: return r.link.map { ShelfItem(id: r.id, link: $0) }
        case .file:
            var stale = false
            var u: URL?
            if let b = r.bookmark { u = try? URL(resolvingBookmarkData: b, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) }
            if u == nil, let p = r.path { u = URL(fileURLWithPath: p) }
            guard let u, FileManager.default.fileExists(atPath: u.path) else { return nil }
            return ShelfItem(id: r.id, file: u, temporary: r.temporary ?? false)
        }
    }
}

enum ShelfColor: String, CaseIterable, Identifiable, Codable {
    case orange, yellow, green, teal, blue, purple, salmon, paleYellow, darkGreen
    var id: String { rawValue }
    var title: String {
        switch self {
        case .paleYellow: "Pale Yellow"
        case .darkGreen: "Dark Green"
        default: rawValue.capitalized
        }
    }
    var hex: UInt32 {
        switch self {
        case .orange: 0xD25E2B
        case .yellow: 0xE0AC08
        case .green: 0x5CBF1A
        case .teal: 0x1E9E86
        case .blue: 0x2F6FE4
        case .purple: 0x6E3FF0
        case .salmon: 0xF06B6B
        case .paleYellow: 0xE8DE70
        case .darkGreen: 0x4E8041
        }
    }
    var color: NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
    static let defaultColor = NSColor(srgbRed: 0x6E / 255.0, green: 0x6E / 255.0, blue: 0x73 / 255.0, alpha: 1)

    /// Colors saved by earlier builds that no longer exist come back as no color.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ShelfColor(rawValue: raw) ?? .blue
    }
}

enum DockEdge: String, Codable { case left, right }

/// A floating shelf's state. The window is `ShelfWindow`; this is what it shows.
final class Shelf: ObservableObject, Identifiable {
    enum Mode: Equatable { case stack, detail }

    let id: UUID
    let created: Date
    @Published var items: [ShelfItem] = [] { didSet { itemsChanged() } }
    @Published var customName: String?
    @Published var color: ShelfColor?
    /// Color handed out by "Use color to distinguish shelves"; never saved.
    @Published var autoColor: ShelfColor?
    @Published var alwaysShowIndicator = false
    @Published var keepInSpace = false
    @Published var pinned = false
    @Published var mode: Mode = .stack
    @Published var listMode = UserDefaults.standard.integer(forKey: PK.displayMode) == 1 {
        didSet { UserDefaults.standard.set(listMode ? 1 : 0, forKey: PK.displayMode) }
    }
    @Published var selection: Set<UUID> = []
    @Published var panel: ActionPanel?
    @Published var message: String?
    @Published var busy: String?
    @Published var isDropTarget = false
    /// The Customize popover (anchored to the shelf's customize or menu button).
    @Published var showCustomize = false
    /// The shelf window is key (selected); the grabber pulses meanwhile.
    @Published var isKey = false
    /// Cloud upload in progress or just finished (content.share-progress.*).
    @Published var share: ShareState?
    /// Set when an upload came from an Instant Action: close once it's done.
    var closeAfterShare = false
    /// ⌥ held on the active shelf: the Recent Actions overlay (action-suggestion.recent-actions-header).
    @Published var showRecentActions = false
    /// Name suggested by Intelligent Shelf Names; cleared when the files change.
    @Published var suggestedName: String?
    /// While dragging items out: the pointer came back over the shelf, so it stays open ("Keep open").
    @Published var keepOpenHint = false
    /// Name of the Instant Action under a drag, shown in place of "Drop files here".
    @Published var instantHoverTitle: String?
    @Published var docked: DockEdge?
    @Published var totalSize: Int64?
    /// Number of drops so far; "Retract after first drop" acts on the first.
    var drops = 0
    var createdByGesture = false
    /// Frame to restore when a recent or pinned shelf is reopened.
    var savedFrame: NSRect?

    init(id: UUID = UUID(), created: Date = Date()) {
        self.id = id
        self.created = created
    }

    var title: String {
        if let n = customName, !n.isEmpty { return n }
        if let n = suggestedName { return n }
        return Shelf.describe(items)
    }

    var indicator: ShelfColor? { color ?? autoColor }

    /// "4 Images", "2 Folders", "3 Items" (files-description.*).
    static func describe(_ items: [ShelfItem]) -> String {
        guard !items.isEmpty else { return L.emptyShelf }
        let n = items.count
        let cats = Set(items.map { $0.kind == .file ? $0.category : .document })
        if items.allSatisfy({ $0.kind == .text }) { return n == 1 ? "Text" : L.count(n, "Item", "Items") }
        if items.allSatisfy({ $0.kind == .link }) { return n == 1 ? "Link" : L.count(n, "Item", "Items") }
        if cats.count == 1, let c = cats.first, items.allSatisfy({ $0.kind == .file }) {
            switch c {
            case .image: return L.count(n, "Image", "Images")
            case .video: return L.count(n, "Video", "Videos")
            case .folder: return L.count(n, "Folder", "Folders")
            case .document, .pdf: return L.count(n, "Document", "Documents")
            case .other: return L.count(n, "File", "Files")
            }
        }
        if items.allSatisfy({ $0.kind == .file }) { return L.count(n, "File", "Files") }
        return L.count(n, "Item", "Items")
    }

    var selectedItems: [ShelfItem] {
        let s = items.filter { selection.contains($0.id) }
        return s
    }

    /// Selection if there is one in the detail view, otherwise everything.
    var targetItems: [ShelfItem] {
        mode == .detail && !selection.isEmpty ? selectedItems : items
    }

    var fileURLs: [URL] { items.compactMap(\.url) }

    func add(_ new: [ShelfItem]) -> Int {
        var added = 0
        var all = items
        for item in new {
            if item.kind == .file, let u = item.url, all.contains(where: { $0.url == u }) { continue }
            if item.kind == .link, all.contains(where: { $0.link == item.link }) { continue }
            all.append(item)
            added += 1
        }
        if added > 0 { items = all }
        return added
    }

    func remove(_ gone: [ShelfItem]) {
        let ids = Set(gone.map(\.id))
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
    }

    func flash(_ text: String) {
        message = text
        let current = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { [weak self] in
            if self?.message == current { self?.message = nil }
        }
    }

    private var sizeGeneration = 0
    private var nameGeneration = 0
    private func itemsChanged() {
        suggestedName = nil
        nameGeneration += 1
        let nameGen = nameGeneration
        // Ask once the files have settled (several drops in a row become one request).
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.nameGeneration == nameGen else { return }
            ShelfNames.suggest(for: self.items, into: self)
        }
        sizeGeneration += 1
        let gen = sizeGeneration
        totalSize = nil
        let snapshot = items
        DispatchQueue.global(qos: .utility).async {
            let total = snapshot.reduce(Int64(0)) { $0 + $1.size }
            DispatchQueue.main.async { [weak self] in
                if self?.sizeGeneration == gen { self?.totalSize = total }
            }
        }
        if items.isEmpty, mode == .detail { mode = .stack }
    }

    // MARK: Persistence

    struct Record: Codable {
        var id: UUID
        var created: Date
        var closed: Date?
        var items: [ShelfItem.Record]
        var customName: String?
        var color: ShelfColor?
        var alwaysShowIndicator: Bool?
        var keepInSpace: Bool?
        var pinned: Bool
        var frame: [Double]?
        var title: String?
    }

    func record(frame: NSRect?, closed: Date? = nil) -> Record {
        Record(id: id, created: created, closed: closed, items: items.map(\.record), customName: customName,
               color: color, alwaysShowIndicator: alwaysShowIndicator, keepInSpace: keepInSpace, pinned: pinned,
               frame: frame.map { [$0.minX, $0.minY, $0.width, $0.height] }, title: title)
    }

    static func from(_ r: Record) -> Shelf {
        let s = Shelf(id: r.id, created: r.created)
        s.items = r.items.compactMap(ShelfItem.from)
        s.customName = r.customName
        s.color = r.color
        s.alwaysShowIndicator = r.alwaysShowIndicator ?? false
        s.keepInSpace = r.keepInSpace ?? false
        s.pinned = r.pinned
        if let f = r.frame, f.count == 4 { s.savedFrame = NSRect(x: f[0], y: f[1], width: f[2], height: f[3]) }
        return s
    }
}

/// Turns whatever is on a pasteboard (a drop, the clipboard, a Services request) into items.
enum PasteboardReader {
    static var readableTypes: [NSPasteboard.PasteboardType] {
        [.fileURL, .URL, .string, .rtf, .rtfd, .tiff, .png, .html]
            + NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    }

    /// Items available right away. File promises are fulfilled asynchronously through `promised`.
    static func read(_ pb: NSPasteboard, promised: (([ShelfItem]) -> Void)? = nil) -> [ShelfItem] {
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            return urls.map { ShelfItem(file: $0) }
        }
        if let promised, let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self]) as? [NSFilePromiseReceiver],
           !receivers.isEmpty {
            let dest = Dirs.temp(UUID().uuidString)
            let group = DispatchGroup()
            var received: [URL] = []
            let lock = NSLock()
            for r in receivers {
                group.enter()
                r.receivePromisedFiles(atDestination: dest, options: [:], operationQueue: .init()) { url, error in
                    if error == nil { lock.lock(); received.append(url); lock.unlock() }
                    group.leave()
                }
            }
            group.notify(queue: .main) {
                promised(received.sorted { $0.lastPathComponent < $1.lastPathComponent }.map { ShelfItem(file: $0, temporary: true) })
            }
            return []
        }
        // Image data with no file behind it (a browser image, a screenshot to clipboard).
        if let type = pb.availableType(from: [.png, .tiff]), pb.availableType(from: [.string]) == nil || type == .png,
           let data = pb.data(forType: type) {
            let rep = NSBitmapImageRep(data: data)
            if let png = rep?.representation(using: .png, properties: [:]) {
                let dir = Dirs.temp("Images from Clipboard")
                let f = Dirs.unique("Image \(stamp()).png", in: dir)
                if (try? png.write(to: f)) != nil { return [ShelfItem(file: f, temporary: true)] }
            }
        }
        if let urls = pb.readObjects(forClasses: [NSURL.self]) as? [URL], !urls.isEmpty,
           urls.allSatisfy({ $0.scheme == "http" || $0.scheme == "https" || $0.scheme == "mailto" || $0.scheme == "ftp" }) {
            return urls.map { ShelfItem(link: $0) }
        }
        // Raw data with no file behind it (an app that only offers a PDF or movie as bytes):
        // written to the temporary folder as a real file.
        if pb.availableType(from: [.string, .rtf]) == nil {
            for item in pb.pasteboardItems ?? [] {
                for t in item.types {
                    guard let ut = UTType(t.rawValue), ut.conforms(to: .data), !ut.conforms(to: .text),
                          let ext = ut.preferredFilenameExtension, let data = item.data(forType: t) else { continue }
                    let f = Dirs.unique("\(ut.localizedDescription ?? "Item") \(stamp()).\(ext)", in: Dirs.temp(UUID().uuidString))
                    if (try? data.write(to: f)) != nil { return [ShelfItem(file: f, temporary: true)] }
                }
            }
        }
        if let s = pb.string(forType: .string), !s.isEmpty {
            if let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), let sc = u.scheme,
               ["http", "https"].contains(sc), !s.contains(" ") {
                return [ShelfItem(link: u)]
            }
            let rtf = Prefs.plainText ? nil : pb.data(forType: .rtf)
            return [ShelfItem(text: s, rtf: rtf)]
        }
        if let rtf = pb.data(forType: .rtf), let a = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            return [ShelfItem(text: a.string, rtf: Prefs.plainText ? nil : rtf)]
        }
        return []
    }

    static func stamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return f.string(from: Date())
    }

    static func write(_ items: [ShelfItem], to pb: NSPasteboard) {
        pb.clearContents()
        pb.writeObjects(items.map(\.pasteboardWriter))
    }
}

let byteFormatter: ByteCountFormatter = {
    let f = ByteCountFormatter()
    f.countStyle = .file
    return f
}()
