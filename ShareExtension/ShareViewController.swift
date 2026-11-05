import AppKit
import UniformTypeIdentifiers

/// Share ▸ Ledge: hands the shared files, links or text to Ledge (through ledge://add) and closes.
/// The extension is sandboxed; text and data are written to its own temporary folder, which
/// Ledge can read.
final class ShareViewController: NSViewController {
    override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 1, height: 1)) }

    override func viewDidLoad() {
        super.viewDidLoad()
        Task { await collect() }
    }

    private func collect() async {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        var paths: [String] = []
        for item in items {
            for p in item.attachments ?? [] {
                if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
                   let url = await loadURL(p, UTType.fileURL) {
                    paths.append(url.path)
                } else if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
                          let url = await loadURL(p, UTType.url) {
                    paths.append(write(url.absoluteString, ext: "webloc-text"))
                } else if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
                          let text = try? await p.loadItem(forTypeIdentifier: UTType.plainText.identifier) as? String {
                    paths.append(write(text, ext: "txt"))
                } else if p.hasItemConformingToTypeIdentifier(UTType.image.identifier),
                          let data = try? await p.loadItem(forTypeIdentifier: UTType.image.identifier) as? Data {
                    let u = FileManager.default.temporaryDirectory.appendingPathComponent("Shared Image \(UUID().uuidString.prefix(6)).png")
                    if (try? data.write(to: u)) != nil { paths.append(u.path) }
                }
            }
        }
        var comps = URLComponents()
        comps.scheme = "ledge"
        comps.host = "add"
        comps.queryItems = paths.map { URLQueryItem(name: "path", value: $0) }
        if let u = comps.url, !paths.isEmpty { NSWorkspace.shared.open(u) }
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// Providers hand URLs back either as URL or as their data representation.
    private func loadURL(_ p: NSItemProvider, _ t: UTType) async -> URL? {
        guard let v = try? await p.loadItem(forTypeIdentifier: t.identifier) else { return nil }
        if let u = v as? URL { return u }
        if let d = v as? Data { return URL(dataRepresentation: d, relativeTo: nil) }
        if let s = v as? String { return URL(string: s) }
        return nil
    }

    private func write(_ s: String, ext: String) -> String {
        let name = ext == "webloc-text" ? "Link \(UUID().uuidString.prefix(6)).txt" : "Text \(UUID().uuidString.prefix(6)).txt"
        let u = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? s.write(to: u, atomically: true, encoding: .utf8)
        return u.path
    }
}
