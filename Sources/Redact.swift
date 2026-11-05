import SwiftUI
import AppKit
import Vision
import UniformTypeIdentifiers

/// Redact Text (operation.redact.*): Smart Redact finds text with Vision and lets you pick which
/// lines to cover; Manual lets you draw boxes. Saves a copy (Redacted Images) or replaces the file.
final class RedactModel: ObservableObject {
    struct Box: Identifiable, Equatable {
        let id = UUID()
        var rect: CGRect      // normalized, origin bottom-left (Vision's space)
        var selected: Bool
        var manual: Bool
    }
    enum Mode: String, CaseIterable { case smart, manual }
    enum SaveOption: String, CaseIterable { case copy, replace }
    enum AfterSave: String, CaseIterable { case reveal, shelf }

    let url: URL
    let image: NSImage
    @Published var boxes: [Box] = []
    @Published var mode: Mode = .smart
    @Published var color: Color = .black
    @Published var save: SaveOption = .copy
    @Published var after: AfterSave = .shelf
    @Published var textFound = true
    @Published var focused: UUID?
    weak var shelf: Shelf?

    init?(url: URL, shelf: Shelf?) {
        guard let img = NSImage(contentsOf: url) else { return nil }
        self.url = url
        image = img
        self.shelf = shelf
        detect()
    }

    private func detect() {
        let u = url
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let cg = try? Operations.load(u) else { return }
            let req = VNRecognizeTextRequest()
            req.recognitionLevel = .accurate
            do { try VNImageRequestHandler(cgImage: cg).perform([req]) } catch { NSLog("Redact: text detection failed: %@", error.localizedDescription) }
            let obs = req.results ?? []
            DispatchQueue.main.async {
                guard let self else { return }
                self.boxes = obs.map { Box(rect: $0.boundingBox, selected: true, manual: false) }
                self.textFound = !obs.isEmpty
                if obs.isEmpty { self.mode = .manual }
            }
        }
    }

    /// Draws the covered image and writes it.
    func write() throws -> URL {
        let cg = try Operations.load(url)
        let w = cg.width, h = cg.height
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { throw OpError.message(L.genericFailure) }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(NSColor(color).cgColor)
        for b in boxes where b.selected {
            let r = CGRect(x: b.rect.minX * CGFloat(w), y: b.rect.minY * CGFloat(h), width: b.rect.width * CGFloat(w), height: b.rect.height * CGFloat(h))
            ctx.fill(r.insetBy(dx: -2, dy: -2))
        }
        guard let out = ctx.makeImage() else { throw OpError.message(L.genericFailure) }
        let type = UTType(filenameExtension: url.pathExtension) ?? .png
        let target = save == .replace ? url : Dirs.unique(url.lastPathComponent, in: Dirs.output("Redacted Images"))
        try Operations.encode(out, to: target, type: type, quality: 0.95, properties: nil)
        return target
    }
}

enum RedactEditor {
    private static var window: NSWindow?

    static func open(_ item: ShelfItem, shelf: Shelf?) {
        guard let u = item.url, let m = RedactModel(url: u, shelf: shelf) else { return }
        let size = m.image.size
        let scale = min(1, 900 / max(size.width, 1), 640 / max(size.height, 1))
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: max(520, size.width * scale), height: size.height * scale + 70),
                         styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        w.title = "Redact Text · \(u.lastPathComponent)"
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: RedactView(m: m) { w.close() })
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }
}

struct RedactView: View {
    @ObservedObject var m: RedactModel
    let close: () -> Void
    @State private var dragStart: CGPoint?
    @State private var dragRect: CGRect?
    @State private var showOptions = false
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("", selection: $m.mode) {
                    Text("Smart Redact").tag(RedactModel.Mode.smart)
                    Text("Manual").tag(RedactModel.Mode.manual)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                .disabled(!m.textFound)
                if !m.textFound {
                    Text("Smart Redact is disabled as there was no text detected in the image.").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Options") { showOptions.toggle() }
                    .popover(isPresented: $showOptions) { options }
                Button(L.cancel) { close() }
                Button(L.save, action: save).keyboardShortcut(.defaultAction)
            }
            .padding(10)
            GeometryReader { geo in
                let size = fitted(m.image.size, in: geo.size)
                let origin = CGPoint(x: (geo.size.width - size.width) / 2, y: (geo.size.height - size.height) / 2)
                ZStack(alignment: .topLeading) {
                    Image(nsImage: m.image).resizable().frame(width: size.width, height: size.height).offset(x: origin.x, y: origin.y)
                    ForEach(m.boxes) { b in
                        let r = viewRect(b.rect, size, origin)
                        Rectangle()
                            .fill(b.selected ? m.color : Color.clear)
                            .overlay(Rectangle().strokeBorder(b.selected ? Color.clear : Color.accentColor, style: StrokeStyle(lineWidth: 1.5, dash: [4])))
                            .frame(width: r.width, height: r.height)
                            .offset(x: r.minX, y: r.minY)
                            .onTapGesture { toggle(b) }
                            .contextMenu {
                                Button(b.selected ? "Deselect" : "Select") { toggle(b) }
                                if b.manual { Button(L.delete) { m.boxes.removeAll { $0.id == b.id } } }
                            }
                    }
                    if let d = dragRect {
                        Rectangle().fill(m.color.opacity(0.6)).frame(width: d.width, height: d.height).offset(x: d.minX, y: d.minY)
                    }
                }
                .contentShape(Rectangle())
                .gesture(m.mode == .manual ? DragGesture(minimumDistance: 4).onChanged { v in
                    dragRect = CGRect(x: min(v.startLocation.x, v.location.x), y: min(v.startLocation.y, v.location.y),
                                      width: abs(v.location.x - v.startLocation.x), height: abs(v.location.y - v.startLocation.y))
                }.onEnded { _ in
                    if let d = dragRect { m.boxes.append(.init(rect: normalized(d, size, origin), selected: true, manual: true)) }
                    dragRect = nil
                } : nil)
            }
            .background(Color.black.opacity(0.05))
            if let error { Text(error).foregroundStyle(.red).font(.caption).padding(6) }
        }
    }

    private var options: some View {
        Form {
            Picker("Color", selection: $m.color) {
                Text("Black").tag(Color.black)
                Text("White").tag(Color.white)
                Text("Gray").tag(Color.gray)
            }
            Picker("Save Options:", selection: $m.save) {
                Text("Create Copy").tag(RedactModel.SaveOption.copy)
                Text("Replace Original File").tag(RedactModel.SaveOption.replace)
            }
            Picker("When Done:", selection: $m.after) {
                Text("Reveal in Finder").tag(RedactModel.AfterSave.reveal)
                Text("Show in shelf").tag(RedactModel.AfterSave.shelf)
            }
        }
        .padding()
        .frame(width: 300)
    }

    private func toggle(_ b: RedactModel.Box) {
        if let i = m.boxes.firstIndex(of: b) { m.boxes[i].selected.toggle() }
    }

    private func fitted(_ img: CGSize, in box: CGSize) -> CGSize {
        let s = min(box.width / max(img.width, 1), box.height / max(img.height, 1))
        return CGSize(width: img.width * s, height: img.height * s)
    }
    /// Vision's normalized bottom-left rect → view coordinates (top-left).
    private func viewRect(_ r: CGRect, _ size: CGSize, _ o: CGPoint) -> CGRect {
        CGRect(x: o.x + r.minX * size.width, y: o.y + (1 - r.maxY) * size.height, width: r.width * size.width, height: r.height * size.height)
    }
    private func normalized(_ r: CGRect, _ size: CGSize, _ o: CGPoint) -> CGRect {
        CGRect(x: (r.minX - o.x) / size.width, y: 1 - (r.maxY - o.y) / size.height, width: r.width / size.width, height: r.height / size.height)
    }

    private func save() {
        do {
            let out = try m.write()
            Log.write("Redacted \(m.url.lastPathComponent)")
            switch m.after {
            case .reveal: NSWorkspace.shared.activateFileViewerSelecting([out])
            case .shelf:
                if m.save == .copy {
                    if let s = m.shelf { _ = s.add([ShelfItem(file: out)]) } else { ShelfManager.shared.newShelf(items: [ShelfItem(file: out)]) }
                }
            }
            close()
        } catch { self.error = error.localizedDescription }
    }
}
