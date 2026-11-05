import SwiftUI
import AppKit

enum Onboarding {
    private static var window: NSWindow?

    static func showQuickStart() {
        present(title: "\(L.app) Quick Start Guide", size: NSSize(width: 560, height: 470)) { QuickStartView(close: close) }
    }
    static func showWhatsNew() {
        present(title: "What's New in \(L.app)", size: NSSize(width: 460, height: 470)) { WhatsNewView(close: close) }
    }
    static func close() { window?.close(); window = nil }

    private static func present<V: View>(title: String, size: NSSize, @ViewBuilder _ view: () -> V) {
        window?.close()
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = title
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: view())
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    /// First launch shows the guide once; a new version shows What's New once.
    static func showOnLaunchIfNeeded() {
        let d = UserDefaults.standard
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        if !d.bool(forKey: "HasSeenQuickStart") {
            d.set(true, forKey: "HasSeenQuickStart")
            d.set(version, forKey: "LastSeenWhatsNewVersion")
            showQuickStart()
        } else if d.string(forKey: "LastSeenWhatsNewVersion") != version {
            d.set(version, forKey: "LastSeenWhatsNewVersion")
            showWhatsNew()
        }
    }
}

struct QuickStartView: View {
    let close: () -> Void
    @State private var page = 0
    private let pages: [(String, String, String)] = [
        ("Drag and drop. Without the friction.",
         "\(L.app) is a drag and drop utility that lets you collect, organize, process, and share files in floating shelves.", "hand.draw"),
        ("Meet Your Shelf",
         "\(L.app) uses small floating windows called shelves. Drag files, images, or text onto a shelf and drop them wherever you need them later.", "tray.and.arrow.down"),
        ("Powerful Shelf",
         "The shelf organizes your files, handles tasks like resizing or zipping, and lets you share them quickly.", "wand.and.stars"),
        ("Ready When You Need It",
         "\(L.app) stays out of your way, but it's always ready in the menu bar whenever you need a shelf.", "menubar.rectangle"),
    ]

    var body: some View {
        VStack(spacing: 18) {
            Spacer(minLength: 10)
            if page < pages.count {
                Image(systemName: pages[page].2).font(.system(size: 64, weight: .light)).foregroundStyle(Color.accentColor)
                    .frame(height: 110)
                Text(pages[page].0).font(.title.bold()).multilineTextAlignment(.center)
                Text(pages[page].1).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420)
            } else {
                TryItOut()
            }
            Spacer(minLength: 10)
            HStack {
                if page == 0 {
                    Button("Skip") { close() }
                } else {
                    Button("Back") { page -= 1 }
                }
                Spacer()
                HStack(spacing: 6) {
                    ForEach(0...pages.count, id: \.self) { i in
                        Circle().fill(i == page ? Color.accentColor : Color.secondary.opacity(0.3)).frame(width: 7, height: 7)
                    }
                }
                Spacer()
                if page == pages.count {
                    Button("Done") { close() }.keyboardShortcut(.defaultAction)
                } else {
                    Button(page == 0 ? "Get Started" : "Next") { page += 1 }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(28)
        .frame(width: 560, height: 470)
    }
}

/// The interactive step: drag the Example file, shake to get a shelf, drop it on the shelf.
struct TryItOut: View {
    enum Step { case start, shake, drop, finished }
    @State private var step: Step = .start
    @ObservedObject private var manager = ShelfManager.shared
    @State private var example: URL = {
        let u = Dirs.temp("Example").appendingPathComponent("Example.txt")
        if !FileManager.default.fileExists(atPath: u.path) {
            try? "This is an example file from the \(L.app) Quick Start Guide.".write(to: u, atomically: true, encoding: .utf8)
        }
        return u
    }()
    @State private var shelvesAtStart = 0

    private var text: (String, String) {
        switch step {
        case .start: ("Try It Out", "Click and hold the file above to start. You'll see how the shelf appears when you shake your cursor.")
        case .shake: ("Give It a Shake", "While dragging the file, shake your mouse in any direction to create a shelf.")
        case .drop: ("Drop It Onto the Shelf", "Drag the file onto the shelf and release it.")
        case .finished: ("That's it!", "That's the whole idea. You can close the shelf anytime using the close button.")
        }
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                FileDragSource(url: example) { step = .shake }
                    .frame(width: 64, height: 64)
                Text("Example").font(.system(size: 12))
            }
            .opacity(step == .finished ? 0.4 : 1)
            if step == .finished {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 34)).foregroundStyle(.green)
            }
            Text(text.0).font(.title.bold())
            Text(text.1).font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 420)
        }
        .onAppear { shelvesAtStart = manager.windows.count }
        .onReceive(manager.$windows) { ws in
            if step == .shake || step == .start, ws.count > shelvesAtStart, ws.last?.shelf.createdByGesture == true { step = .drop }
        }
        .onReceive(Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()) { _ in
            if step != .finished, manager.windows.contains(where: { $0.shelf.items.contains { $0.url == example.standardizedFileURL } }) {
                step = .finished
            }
        }
    }
}

/// A file icon you can drag (the "Example" file in the guide).
struct FileDragSource: NSViewRepresentable {
    let url: URL
    let began: () -> Void
    func makeNSView(context: Context) -> V { let v = V(); v.url = url; v.began = began; return v }
    func updateNSView(_ v: V, context: Context) {}

    final class V: NSView, NSDraggingSource {
        var url: URL!
        var began: (() -> Void)?
        override func draw(_ r: NSRect) { NSWorkspace.shared.icon(forFile: url.path).draw(in: bounds) }
        override func mouseDragged(with e: NSEvent) {
            let item = NSDraggingItem(pasteboardWriter: url as NSURL)
            item.setDraggingFrame(bounds, contents: NSWorkspace.shared.icon(forFile: url.path))
            beginDraggingSession(with: [item], event: e, source: self)
            began?()
        }
        func draggingSession(_ s: NSDraggingSession, sourceOperationMaskFor c: NSDraggingContext) -> NSDragOperation { .copy }
    }
}

struct WhatsNewView: View {
    let close: () -> Void
    private let items: [(String, String, String)] = [
        ("Designed for macOS Golden Gate", "A refined appearance for shelves and controls.", "sparkles"),
        ("Improved Actions and Sharing", "Actions and shares now expand directly in the shelf, letting you enter details and adjust options without interrupting your workflow.", "rectangle.expand.vertical"),
        ("Recent Actions", "Press and hold the Option key while a shelf is active to quickly repeat recently used actions.", "option"),
        ("More", "Intelligent shelf names on supported Macs, menu bar access to pinned and recent shelves, Mail message dragging, improved folder monitoring, and more.", "ellipsis.circle"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("What's New in \(L.app)").font(.title.bold()).frame(maxWidth: .infinity)
            ForEach(items, id: \.0) { t, b, sym in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: sym).font(.system(size: 22)).foregroundStyle(Color.accentColor).frame(width: 30)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t).font(.headline)
                        Text(b).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer()
            Button("Continue") { close() }.keyboardShortcut(.defaultAction).frame(maxWidth: .infinity)
        }
        .padding(28)
        .frame(width: 460, height: 470)
    }
}
