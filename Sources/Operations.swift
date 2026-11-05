import AppKit
import PDFKit
import Vision
import UniformTypeIdentifiers
import ImageIO

/// operations.category.*
enum OpCategory: String, CaseIterable {
    case general, image, pdf, text
    var title: String {
        switch self {
        case .general: "General Actions"
        case .image: "Image Actions"
        case .pdf: "PDF Actions"
        case .text: "Text Actions"
        }
    }
}

/// A file action. Identifiers follow the original's (file_op_copy, img_convert, …).
struct FileOp: Identifiable {
    let id: String
    let title: String
    let category: OpCategory
    let symbol: String
    let keywords: [String]
    /// Shows a configuration panel in the shelf before running.
    let configurable: Bool
    let applies: ([ShelfItem]) -> Bool

    static func files(_ i: [ShelfItem]) -> Bool { !i.isEmpty && i.allSatisfy { $0.kind == .file } }
    static func images(_ i: [ShelfItem]) -> Bool { !i.isEmpty && i.allSatisfy(\.isImage) }
    static func pdfs(_ i: [ShelfItem]) -> Bool { !i.isEmpty && i.allSatisfy(\.isPDF) }

    static let all: [FileOp] = [
        FileOp(id: "file_op_copy", title: "Copy to", category: .general, symbol: "doc.on.doc", keywords: ["copy", "destination", "location"], configurable: true, applies: files),
        FileOp(id: "file_op_move", title: "Move to", category: .general, symbol: "folder", keywords: ["move", "destination", "location"], configurable: true, applies: files),
        FileOp(id: "zip", title: "Create ZIP Archive", category: .general, symbol: "doc.zipper", keywords: ["compress", "archive", "file"], configurable: true, applies: files),
        FileOp(id: "copy_path", title: "Copy Path", category: .general, symbol: "link", keywords: ["copy", "clipboard", "pasteboard", "location"], configurable: false, applies: files),
        FileOp(id: "file_op_singleRename", title: "Rename", category: .general, symbol: "pencil", keywords: ["filename", "change"], configurable: true, applies: { $0.count == 1 && files($0) }),
        FileOp(id: "file_op_batchRename", title: "Batch Rename", category: .general, symbol: "pencil.line", keywords: ["filename", "change"], configurable: true, applies: { $0.count > 1 && files($0) }),
        FileOp(id: "open_with_application", title: "Open with Application", category: .general, symbol: "macwindow", keywords: ["open"], configurable: true, applies: files),
        FileOp(id: "reveal_finder", title: "Reveal in Finder", category: .general, symbol: "magnifyingglass", keywords: ["location", "file"], configurable: false, applies: files),
        FileOp(id: "get_info", title: "Get Info", category: .general, symbol: "info.circle", keywords: ["file"], configurable: false, applies: files),
        FileOp(id: "recycle", title: "Move to Trash", category: .general, symbol: "trash", keywords: ["delete", "trash", "remove"], configurable: false, applies: files),
        FileOp(id: "img_resize", title: "Resize", category: .image, symbol: "arrow.up.left.and.down.right.and.arrow.up.right.and.down.left", keywords: ["image", "change"], configurable: true, applies: images),
        FileOp(id: "img_convert", title: "Convert Format", category: .image, symbol: "arrow.triangle.2.circlepath", keywords: ["image", "format", "change"], configurable: true, applies: images),
        FileOp(id: "img_compress", title: "Compress", category: .image, symbol: "arrow.down.right.and.arrow.up.left", keywords: ["image", "quality", "compress"], configurable: true, applies: images),
        FileOp(id: "img_to_pdf", title: "Create PDF", category: .image, symbol: "doc.richtext", keywords: ["image", "merge", "format"], configurable: true, applies: images),
        FileOp(id: "img_ocr", title: "Extract Text", category: .image, symbol: "text.viewfinder", keywords: ["image", "clipboard", "copy"], configurable: true, applies: images),
        FileOp(id: "img_stitch", title: "Stitch", category: .image, symbol: "square.stack", keywords: ["image", "merge"], configurable: true, applies: { $0.count > 1 && images($0) }),
        FileOp(id: "img_redact", title: "Redact Text", category: .image, symbol: "rectangle.and.text.magnifyingglass", keywords: ["image", "hide", "remove"], configurable: true, applies: { $0.count == 1 && images($0) }),
        FileOp(id: "img_remove_metadata", title: "Remove Metadata", category: .image, symbol: "eye.slash", keywords: ["image", "remove", "hide"], configurable: false, applies: images),
        FileOp(id: "set_desktop_picture", title: "Set Desktop Picture", category: .image, symbol: "photo.on.rectangle", keywords: ["image", "change"], configurable: false, applies: { $0.count == 1 && images($0) }),
        FileOp(id: "pdf_stitch", title: "Stitch PDF's", category: .pdf, symbol: "doc.on.doc.fill", keywords: ["merge", "file"], configurable: false, applies: { $0.count > 1 && pdfs($0) }),
        FileOp(id: "pdf_password", title: "Protect Using Password", category: .pdf, symbol: "lock.doc", keywords: ["public", "file"], configurable: true, applies: pdfs),
        FileOp(id: "text_copy_content", title: "Copy Text Content", category: .text, symbol: "doc.plaintext", keywords: ["copy", "clipboard", "pasteboard"], configurable: false, applies: { !$0.isEmpty && $0.allSatisfy(\.isTextFile) }),
    ]

    static func find(_ id: String) -> FileOp? { all.first { $0.id == id } }
    static func available(for items: [ShelfItem]) -> [FileOp] { all.filter { $0.applies(items) } }
}

/// operation.reveal-action.*: what to do with files an action creates.
enum RevealAction: String, CaseIterable, Identifiable, Codable {
    case finder, newShelf = "new", current
    var id: String { rawValue }
    var title: String {
        switch self {
        case .finder: "Finder"
        case .newShelf: "New Shelf"
        case .current: "Current Shelf"
        }
    }
}

/// Image formats offered by Convert Format.
enum ImageFormat: String, CaseIterable, Identifiable, Codable {
    case jpeg, png, heic, tiff, gif, bmp
    var id: String { rawValue }
    var title: String { rawValue == "jpeg" ? "JPG" : rawValue.uppercased() }
    var type: UTType {
        switch self {
        case .jpeg: .jpeg
        case .png: .png
        case .heic: .heic
        case .tiff: .tiff
        case .gif: .gif
        case .bmp: .bmp
        }
    }
    var ext: String { self == .jpeg ? "jpg" : rawValue }
    var lossy: Bool { self == .jpeg || self == .heic }
}

/// Parameters collected by the configuration panel.
struct OpConfig: Codable, Equatable {
    var destination: URL?
    var reveal: RevealAction = .current
    var createCopy = true
    var filename = ""
    var password = ""
    // Resize
    var resizeByPercent = true
    var percentW = 50.0
    var percentH = 50.0
    var maxW = 1920.0
    var maxH = 1920.0
    // Convert / compress
    var format: ImageFormat = .jpeg
    var quality = 0.8
    // OCR
    var ocrToClipboard = true
    // Open with
    var app: URL?
    // Rename
    var newName = ""
    var renameReplace = true
    var find = ""
    var replace = ""
    var caseSensitive = false
    var template = "new_#counter"
    var counterStart = 1
}

struct OpResult {
    var outputs: [URL] = []
    var message: String?
    /// Items whose files moved, and where to.
    var moved: [(ShelfItem, URL)] = []
    /// Items whose files are gone (trashed).
    var removed: [ShelfItem] = []
}

enum OpError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
}

/// Runs file actions off the main thread and reports back to the shelf.
enum Operations {
    static func defaultOutput(_ id: String) -> URL {
        switch id {
        case "zip": Dirs.output("ZIP Archives")
        case "img_resize": Dirs.output("Resized Images")
        case "img_convert": Dirs.output("Converted Images")
        case "img_compress": Dirs.output("Compressed Images")
        case "img_to_pdf": Dirs.output("PDF from Images")
        case "img_ocr": Dirs.output("Extracted Text From Images")
        case "img_stitch": Dirs.output("Stitched Images")
        case "img_remove_metadata": Dirs.output("Removed Images Metadata")
        case "pdf_stitch": Dirs.output("Stitch PDFs")
        case "pdf_password": Dirs.output("Password Protected PDFs")
        default: Dirs.output
        }
    }

    static func loadingTitle(_ op: FileOp) -> String {
        op.id == "zip" || op.id == "img_compress" ? "Compressing..." : "\(op.title)..."
    }

    /// Runs `op` on `items` for `shelf`. `completion` gets whether it succeeded, on the main thread.
    static func run(_ op: FileOp, items: [ShelfItem], config: OpConfig, shelf: Shelf?,
                    completion: ((Bool) -> Void)? = nil) {
        Prefs.noteRecentAction(op.id)
        Log.write("Action \(op.id) on \(items.count) item(s)")
        var isAsync = false
        defer {
            // The synchronous actions below return early; they count as done.
            if !isAsync { completion?(true) }
        }
        // Actions that act on the UI or need no background work.
        switch op.id {
        case "copy_path":
            let s = items.compactMap { $0.url?.path }.joined(separator: "\n")
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(s, forType: .string)
            shelf?.flash("Copied path to clipboard")
            return
        case "reveal_finder":
            NSWorkspace.shared.activateFileViewerSelecting(items.compactMap(\.url))
            return
        case "get_info":
            getInfo(items.compactMap(\.url))
            return
        case "set_desktop_picture":
            if let u = items.first?.url {
                for s in NSScreen.screens { try? NSWorkspace.shared.setDesktopImageURL(u, for: s, options: [:]) }
            }
            return
        case "open_with_application":
            if let app = config.app {
                NSWorkspace.shared.open(items.compactMap(\.url), withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            }
            return
        case "recycle":
            isAsync = true
            NSWorkspace.shared.recycle(items.compactMap(\.url)) { _, error in
                DispatchQueue.main.async {
                    if let error { fail(error); completion?(false) } else { shelf?.remove(items); completion?(true) }
                }
            }
            return
        default: break
        }

        isAsync = true
        shelf?.busy = loadingTitle(op)
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<OpResult, Error>
            do { result = .success(try perform(op, items: items, config: config)) } catch { result = .failure(error) }
            DispatchQueue.main.async {
                shelf?.busy = nil
                switch result {
                case .failure(let e): fail(e); completion?(false)
                case .success(let r): deliver(r, op: op, items: items, config: config, shelf: shelf); completion?(true)
                }
            }
        }
    }

    private static func deliver(_ r: OpResult, op: FileOp, items: [ShelfItem], config: OpConfig, shelf: Shelf?) {
        for (item, url) in r.moved { item.url = url; item.thumbnail = nil }
        if !r.moved.isEmpty { shelf?.objectWillChange.send(); shelf.map { $0.items = $0.items } }
        if !r.removed.isEmpty { shelf?.remove(r.removed) }
        if let m = r.message { shelf?.flash(m) }
        guard !r.outputs.isEmpty else { return }
        // In-place edits (Create copy off) leave the shelf as it is.
        let inPlace = r.outputs.allSatisfy { u in items.contains { $0.url == u } }
        if inPlace {
            for i in items { i.thumbnail = nil }
            shelf?.objectWillChange.send()
            return
        }
        switch config.reveal {
        case .finder: NSWorkspace.shared.activateFileViewerSelecting(r.outputs)
        case .newShelf: ShelfManager.shared.newShelf(items: r.outputs.map { ShelfItem(file: $0) })
        case .current:
            if let shelf { _ = shelf.add(r.outputs.map { ShelfItem(file: $0) }) }
            else { ShelfManager.shared.newShelf(items: r.outputs.map { ShelfItem(file: $0) }) }
        }
    }

    static func fail(_ e: Error) {
        Log.write("Action failed: \(e.localizedDescription)")
        NSLog("Ledge action failed: %@", e.localizedDescription)
        if ProcessInfo.processInfo.environment["LEDGE_DEBUG"] == "1" { return }
        let a = NSAlert()
        a.messageText = L.operationErrorTitle
        a.informativeText = e.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        a.runModal()
    }

    // MARK: Work

    private static func perform(_ op: FileOp, items: [ShelfItem], config c: OpConfig) throws -> OpResult {
        let urls = items.compactMap(\.url)
        let out = c.destination ?? defaultOutput(op.id)
        let fm = FileManager.default
        switch op.id {
        case "file_op_copy", "file_op_move":
            guard let dest = c.destination else { throw OpError.message("Please select a destination and try again.") }
            var r = OpResult()
            var failed = 0
            for item in items {
                guard let u = item.url else { continue }
                let target = Dirs.unique(u.lastPathComponent, in: dest)
                do {
                    if op.id == "file_op_copy" {
                        try fm.copyItem(at: u, to: target)
                    } else {
                        try fm.moveItem(at: u, to: target)
                        r.moved.append((item, target))
                    }
                } catch { failed += 1 }
            }
            if failed > 0 { throw OpError.message(op.id == "file_op_move" ? "Some files could not be moved" : L.genericFailure) }
            return r

        case "zip":
            return OpResult(outputs: [try zip(urls, name: c.filename, password: c.password, in: out)])

        case "file_op_singleRename":
            guard let item = items.first, let u = item.url else { throw OpError.message(L.invalidInput) }
            let target = u.deletingLastPathComponent().appendingPathComponent(c.newName)
            if target.path != u.path {
                if fm.fileExists(atPath: target.path), target.path.lowercased() != u.path.lowercased() {
                    throw OpError.message(L.fileExistsBody)
                }
                try fm.moveItem(at: u, to: target)
            }
            return OpResult(moved: [(item, target)])

        case "file_op_batchRename":
            let plan = renamePlan(items, c)
            var r = OpResult()
            var failed = 0
            for (item, newName) in plan {
                guard let u = item.url, newName != u.lastPathComponent else { continue }
                let target = u.deletingLastPathComponent().appendingPathComponent(newName)
                if fm.fileExists(atPath: target.path) { failed += 1; continue }
                do { try fm.moveItem(at: u, to: target); r.moved.append((item, target)) } catch { failed += 1 }
            }
            if failed > 0 { r.message = "Some files could not be renamed." }
            return r

        case "img_resize":
            var outs: [URL] = []
            for u in urls { outs.append(try resize(u, c, out: out)) }
            return OpResult(outputs: outs)

        case "img_convert":
            var outs: [URL] = []
            for u in urls {
                let target = Dirs.unique(u.deletingPathExtension().lastPathComponent + "." + c.format.ext, in: out)
                try encode(load(u), to: target, type: c.format.type, quality: c.quality, properties: properties(u))
                outs.append(target)
            }
            return OpResult(outputs: outs)

        case "img_compress":
            var outs: [URL] = []
            for u in urls {
                let srcType = UTType(filenameExtension: u.pathExtension) ?? .jpeg
                let keep = srcType.conforms(to: .jpeg) || srcType.conforms(to: .heic)
                let type: UTType = keep ? srcType : .jpeg
                let name = keep ? u.lastPathComponent : u.deletingPathExtension().lastPathComponent + ".jpg"
                let target = c.createCopy ? Dirs.unique(name, in: out) : (keep ? u : u.deletingLastPathComponent().appendingPathComponent(name))
                try encode(load(u), to: target, type: type, quality: c.quality, properties: properties(u))
                if !c.createCopy && target != u { try? fm.trashItem(at: u, resultingItemURL: nil) }
                outs.append(target)
            }
            return OpResult(outputs: outs)

        case "img_to_pdf":
            let doc = PDFDocument()
            for u in urls {
                guard let img = NSImage(contentsOf: u), let page = PDFPage(image: img) else { continue }
                doc.insert(page, at: doc.pageCount)
            }
            guard doc.pageCount > 0 else { throw OpError.message(L.invalidInput) }
            let name = (c.filename.isEmpty ? (urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "PDF from Images") : c.filename) + ".pdf"
            let target = Dirs.unique(name, in: out)
            guard doc.write(to: target) else { throw OpError.message(L.genericFailure) }
            return OpResult(outputs: [target])

        case "img_ocr":
            var texts: [(String, String)] = []
            for u in urls { texts.append((u.lastPathComponent, try recognize(u))) }
            let found = texts.filter { !$0.1.isEmpty }
            if found.isEmpty {
                throw OpError.message(urls.count == 1 ? "Could not find text in the image" : "Could not find text in the images")
            }
            if c.ocrToClipboard {
                let joined = found.count == 1 ? found[0].1
                    : found.map { "Extracted text from \($0.0)\n\n\($0.1)" }.joined(separator: "\n\n")
                DispatchQueue.main.sync {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(joined, forType: .string)
                }
                return OpResult(message: "Extracted text has been copied to your clipboard")
            }
            var outs: [URL] = []
            for (name, text) in found {
                let target = Dirs.unique((name as NSString).deletingPathExtension + ".txt", in: out)
                try text.write(to: target, atomically: true, encoding: .utf8)
                outs.append(target)
            }
            return OpResult(outputs: outs)

        case "img_stitch":
            let images = urls.compactMap { try? load($0) }
            guard images.count > 1 else { throw OpError.message("Failed to stitch images. The source images may be moved or are incompatible to merge with other images.") }
            let w = images.map(\.width).max() ?? 0
            let h = images.reduce(0) { $0 + $1.height }
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw OpError.message(L.genericFailure) }
            var y = h
            for img in images {
                y -= img.height
                ctx.draw(img, in: CGRect(x: (w - img.width) / 2, y: y, width: img.width, height: img.height))
            }
            guard let result = ctx.makeImage() else { throw OpError.message(L.genericFailure) }
            let name = (c.filename.isEmpty ? "Stitched Image" : c.filename) + ".png"
            let target = Dirs.unique(name, in: out)
            try encode(result, to: target, type: .png, quality: 1, properties: nil)
            return OpResult(outputs: [target])

        case "img_remove_metadata":
            var outs: [URL] = []
            for u in urls {
                let type = UTType(filenameExtension: u.pathExtension) ?? .png
                let target = Dirs.unique(u.lastPathComponent, in: out)
                try encode(load(u), to: target, type: type, quality: 0.95, properties: nil)
                outs.append(target)
            }
            return OpResult(outputs: outs)

        case "pdf_stitch":
            let doc = PDFDocument()
            for u in urls {
                guard let d = PDFDocument(url: u) else { continue }
                for i in 0..<d.pageCount { if let p = d.page(at: i) { doc.insert(p, at: doc.pageCount) } }
            }
            let target = Dirs.unique((c.filename.isEmpty ? "Stitched PDF" : c.filename) + ".pdf", in: out)
            guard doc.pageCount > 0, doc.write(to: target) else { throw OpError.message(L.genericFailure) }
            return OpResult(outputs: [target])

        case "pdf_password":
            var outs: [URL] = []
            for u in urls {
                guard let d = PDFDocument(url: u) else { throw OpError.message(L.invalidInput) }
                if d.isEncrypted { throw OpError.message("The PDF is already protected with a password.") }
                let target = c.createCopy ? Dirs.unique(u.lastPathComponent, in: out) : u
                let opts: [PDFDocumentWriteOption: Any] = [.userPasswordOption: c.password, .ownerPasswordOption: c.password]
                guard d.write(to: target, withOptions: opts) else { throw OpError.message(L.genericFailure) }
                outs.append(target)
            }
            return OpResult(outputs: outs)

        case "text_copy_content":
            let s = urls.compactMap { try? String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n\n")
            DispatchQueue.main.sync {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(s, forType: .string)
            }
            return OpResult(message: "Content has been copied to your clipboard")

        default:
            throw OpError.message("This operation cannot be performed")
        }
    }

    // MARK: Helpers

    static func zip(_ urls: [URL], name: String, password: String, in dir: URL) throws -> URL {
        let fm = FileManager.default
        let base = name.isEmpty ? (urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "Archive") : name
        let target = Dirs.unique(base + ".zip", in: dir)
        // Stage clones side by side so files from different folders zip at the top level.
        let stage = Dirs.temp("Archives").appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        var names: [String] = []
        for u in urls {
            let dst = Dirs.unique(u.lastPathComponent, in: stage)
            try fm.copyItem(at: u, to: dst)
            names.append(dst.lastPathComponent)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        p.currentDirectoryURL = stage
        var args = ["-r", "-q", "-y"]
        if !password.isEmpty { args += ["-P", password] }
        args += [target.path] + names + ["-x", "*.DS_Store", "__MACOSX*"]
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw OpError.message("Failed to create ZIP archive") }
        return target
    }

    static func load(_ u: URL) throws -> CGImage {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldAllowFloat: true] as CFDictionary)
        else { throw OpError.message(L.invalidInput) }
        return img
    }

    static func properties(_ u: URL) -> CFDictionary? {
        guard let src = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCopyPropertiesAtIndex(src, 0, nil)
    }

    static func encode(_ img: CGImage, to u: URL, type: UTType, quality: Double, properties: CFDictionary?) throws {
        let tmp = u.deletingLastPathComponent().appendingPathComponent(".\(UUID().uuidString)")
        guard let dst = CGImageDestinationCreateWithURL(tmp as CFURL, type.identifier as CFString, 1, nil) else {
            throw OpError.message(L.invalidInput)
        }
        var props: [CFString: Any] = [:]
        if let properties = properties as? [CFString: Any] {
            // Keep orientation and color data, but nothing pixel-size related that would now be wrong.
            props = properties
            props.removeValue(forKey: kCGImagePropertyPixelWidth)
            props.removeValue(forKey: kCGImagePropertyPixelHeight)
        }
        props[kCGImageDestinationLossyCompressionQuality] = quality
        CGImageDestinationAddImage(dst, img, props as CFDictionary)
        guard CGImageDestinationFinalize(dst) else { try? FileManager.default.removeItem(at: tmp); throw OpError.message(L.genericFailure) }
        if FileManager.default.fileExists(atPath: u.path) {
            _ = try FileManager.default.replaceItemAt(u, withItemAt: tmp)
        } else {
            try FileManager.default.moveItem(at: tmp, to: u)
        }
    }

    static func resize(_ u: URL, _ c: OpConfig, out: URL) throws -> URL {
        let img = try load(u)
        let w = Double(img.width), h = Double(img.height)
        var nw: Double, nh: Double
        if c.resizeByPercent {
            nw = w * c.percentW / 100
            nh = h * c.percentH / 100
        } else {
            let s = min(1, min(c.maxW / w, c.maxH / h))
            nw = w * s
            nh = h * s
        }
        nw = max(1, nw.rounded()); nh = max(1, nh.rounded())
        guard let ctx = CGContext(data: nil, width: Int(nw), height: Int(nh), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw OpError.message(L.genericFailure) }
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: nw, height: nh))
        guard let result = ctx.makeImage() else { throw OpError.message(L.genericFailure) }
        let type = UTType(filenameExtension: u.pathExtension) ?? .png
        let target = c.createCopy ? Dirs.unique(u.lastPathComponent, in: out) : u
        try encode(result, to: target, type: type, quality: 0.9, properties: properties(u))
        return target
    }

    static func recognize(_ u: URL) throws -> String {
        let img = try load(u)
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: img).perform([req])
        return (req.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// New names for Batch Rename, in shelf order.
    static func renamePlan(_ items: [ShelfItem], _ c: OpConfig) -> [(ShelfItem, String)] {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let date = df.string(from: Date())
        return items.enumerated().compactMap { i, item in
            guard let u = item.url else { return nil }
            let ext = u.pathExtension
            let stem = u.deletingPathExtension().lastPathComponent
            var name: String
            if c.renameReplace {
                guard !c.find.isEmpty else { return (item, u.lastPathComponent) }
                name = stem.replacingOccurrences(of: c.find, with: c.replace,
                                                 options: c.caseSensitive ? [] : .caseInsensitive)
            } else {
                name = c.template
                    .replacingOccurrences(of: "#counter", with: String(c.counterStart + i))
                    .replacingOccurrences(of: "#date", with: date)
                    .replacingOccurrences(of: "#original", with: stem)
            }
            return (item, ext.isEmpty ? name : name + "." + ext)
        }
    }

    /// filename-validation.*
    static func validateFilename(_ s: String) -> String? {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.isEmpty || t == "." || t == ".." { return L.invalidName }
        if t.contains("/") || t.contains(":") { return L.forbiddenCharacter }
        if t.utf8.count > 255 { return L.nameTooLong }
        return nil
    }

    static func getInfo(_ urls: [URL]) {
        if urls.count > 5 {
            let a = NSAlert()
            a.messageText = "Get info will open \(urls.count) windows. Do you want to continue?"
            a.addButton(withTitle: L.continue)
            a.addButton(withTitle: L.cancel)
            NSApp.activate(ignoringOtherApps: true)
            guard a.runModal() == .alertFirstButtonReturn else { return }
        }
        let list = urls.map { "POSIX file \"\($0.path.replacingOccurrences(of: "\"", with: "\\\""))\"" }.joined(separator: ", ")
        let src = "tell application \"Finder\"\nactivate\nrepeat with f in {\(list)}\nopen information window of (f as alias)\nend repeat\nend tell"
        DispatchQueue.global().async {
            var err: NSDictionary?
            NSAppleScript(source: src)?.executeAndReturnError(&err)
        }
    }
}
