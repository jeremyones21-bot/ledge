import SwiftUI
import AppKit

let shelfRadius: CGFloat = 26

extension View {
    /// Liquid Glass on macOS 26+, ultra-thin material before that.
    func glass<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        modifier(GlassModifier(shape: shape, interactive: interactive))
    }
}

struct GlassModifier<S: Shape>: ViewModifier {
    let shape: S
    let interactive: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            // Dark mode uses Apple's plain Liquid Glass: an earlier near-black fill and tint made
            // the shelf a flat slab that hid what's behind it.
            let g = scheme == .dark ? Glass.regular : Glass.regular.tint(Color.white.opacity(0.18))
            content.glassEffect(interactive ? g.interactive() : g, in: shape)
        } else {
            content.background(scheme == .dark ? Material.ultraThinMaterial : Material.thinMaterial, in: shape)
        }
    }
}

struct ShelfRootView: View {
    @ObservedObject var shelf: Shelf
    let window: ShelfWindow
    @ObservedObject var manager = ShelfManager.shared

    var body: some View { card }

    private var card: some View {
        ZStack {
            Color.clear
                .glass(RoundedRectangle(cornerRadius: shelfRadius, style: .continuous))
            Group {
                if let panel = shelf.panel {
                    PanelView(shelf: shelf, panel: panel, window: window)
                        .frame(width: panelWidthFor(panel))
                        .fixedSize(horizontal: false, vertical: true)
                } else if shelf.mode == .detail {
                    VStack(spacing: 0) {
                        DetailHeader(shelf: shelf, window: window)
                        DetailView(shelf: shelf, window: window)
                    }
                } else {
                    StackView(shelf: shelf, window: window)
                }
            }
            if let busy = shelf.busy {
                ZStack {
                    Color.black.opacity(0.2)
                    VStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(busy).font(.system(size: 11, weight: .medium))
                    }
                    .padding(12)
                    .glass(RoundedRectangle(cornerRadius: 14))
                }
            }
            if shelf.showRecentActions {
                RecentActionsOverlay(shelf: shelf)
            }
            if shelf.keepOpenHint {
                VStack {
                    Spacer()
                    Label("Keep open", systemImage: "pin.fill")  // shelf.outbound-drag.keep-open-title
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .glass(Capsule())
                        .padding(.bottom, 12)
                }
                .allowsHitTesting(false)
                .transition(.opacity)
            }
            if let m = shelf.message {
                VStack {
                    Spacer()
                    Text(m)
                        .font(.system(size: 11, weight: .medium))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .glass(Capsule())
                        .padding(10)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
            if let edge = shelf.docked {
                HStack {
                    if edge == .right { indicatorStrip; Spacer() } else { Spacer(); indicatorStrip }
                }
                .allowsHitTesting(false)
            }
        }
        .animation((shelf.mode == .detail ? Motion.push : Motion.pop).swiftUI, value: shelf.mode)
        .animation((shelf.panel != nil ? Motion.push : Motion.pop).swiftUI, value: shelf.panel)
        .clipShape(RoundedRectangle(cornerRadius: shelfRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: shelfRadius, style: .continuous)
                .strokeBorder(shelf.isDropTarget ? Color.accentColor : Color.white.opacity(0.16),
                              lineWidth: shelf.isDropTarget ? 3 : 1)
        )
        .animation(.easeOut(duration: 0.15), value: shelf.message)
    }

    private var indicatorStrip: some View {
        Capsule()
            .fill(Color(nsColor: shelf.indicator?.color ?? .secondaryLabelColor))
            .frame(width: 4, height: 44)
            .padding(.horizontal, 6)
    }
}

struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        if #available(macOS 26.0, *) {
            let g = NSGlassEffectView()
            g.cornerRadius = shelfRadius
            return g
        }
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

// MARK: - Controls

/// A round glass button with a white symbol (the shelf's close button).
struct GlassCircleButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.primary)
                .frame(width: 30, height: 30)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle(), interactive: true)
        .help(help)
    }
}

/// The chevron in a glass circle: opens the shelf menu.
struct GlassMenuButton: View {
    let window: ShelfWindow
    var body: some View {
        MenuButton(window: window, symbol: "chevron.down", help: L.overflowTip, pointSize: 12, tint: .labelColor)
            .frame(width: 30, height: 30)
            .glass(Circle(), interactive: true)
    }
}

struct HeaderButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle(), interactive: true)
        .help(help)
    }
}

struct DetailHeader: View {
    @ObservedObject var shelf: Shelf
    let window: ShelfWindow

    /// "1 File" / "Selected: 2 Images", with the size underneath.
    private var subject: [ShelfItem] { shelf.selection.isEmpty ? shelf.items : shelf.selectedItems }

    var body: some View {
        HStack(spacing: 10) {
            GlassIconButton(symbol: "chevron.left", help: L.backTip, size: 30) { shelf.mode = .stack }
            ZStack(alignment: .leading) {
                WindowDragHandle(window: window)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        if let c = shelf.indicator {
                            Circle().fill(Color(nsColor: c.color)).frame(width: 7, height: 7)
                        }
                        Text(shelf.selection.isEmpty ? shelf.title : "\(L.selected) \(Shelf.describe(subject))")
                            .font(.system(size: 15, weight: .semibold)).lineLimit(1)
                    }
                    Text(shelf.selection.isEmpty
                         ? (shelf.totalSize.map { byteFormatter.string(fromByteCount: $0) } ?? L.calculatingSize)
                         : byteFormatter.string(fromByteCount: subject.reduce(0) { $0 + $1.size }))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
                .allowsHitTesting(false)
            }
            GlassIconButton(symbol: "slider.horizontal.2.square", help: L.shelfSettingsTip, size: 30) {
                shelf.showCustomize = true
            }
            .popover(isPresented: $shelf.showCustomize, arrowEdge: .bottom) { CustomizePopover(shelf: shelf) }
            // Grid / list toggle in one glass capsule.
            HStack(spacing: 0) {
                modeButton(list: false, symbol: "square.grid.2x2", help: L.gridTip)
                modeButton(list: true, symbol: "list.bullet", help: L.listTip)
            }
            .padding(2)
            .glass(Capsule())
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .frame(height: 50)
    }

    private func modeButton(list: Bool, symbol: String, help: String) -> some View {
        Button { shelf.listMode = list } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .frame(width: 27, height: 27)
                .background(shelf.listMode == list ? Color.black.opacity(0.35) : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

struct GlassIconButton: View {
    let symbol: String
    let help: String
    var size: CGFloat = 30
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle(), interactive: true)
        .help(help)
    }
}

/// Moves the window; a double-click acts on the shelf edge (Dock / Retract).
struct WindowDragHandle: NSViewRepresentable {
    let window: ShelfWindow
    func makeNSView(context: Context) -> HandleView { let v = HandleView(); v.shelfWindow = window; return v }
    func updateNSView(_ v: HandleView, context: Context) {}

    final class HandleView: NSView {
        weak var shelfWindow: ShelfWindow?
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { shelfWindow?.edgeDoubleClicked(); return }
            shelfWindow?.dragWindow(with: event)
        }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }
}

/// A borderless button that pops up the shelf menu below itself.
struct MenuButton: NSViewRepresentable {
    let window: ShelfWindow
    let symbol: String
    let help: String
    var pointSize: CGFloat = 12
    var tint: NSColor = .secondaryLabelColor

    func makeNSView(context: Context) -> NSView {
        // A plain container, so SwiftUI sizes this from its frame rather than the button's fitting size.
        let box = NSView()
        let b = MenuNSButton()
        b.frame = box.bounds
        b.autoresizingMask = [.width, .height]
        box.addSubview(b)
        b.shelfWindow = window
        b.image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .bold))
        b.isBordered = false
        b.imagePosition = .imageOnly
        b.contentTintColor = tint
        b.toolTip = help
        b.target = b
        b.action = #selector(MenuNSButton.show)
        return box
    }
    func updateNSView(_ v: NSView, context: Context) {}

    final class MenuNSButton: NSButton {
        weak var shelfWindow: ShelfWindow?
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        /// Sized by SwiftUI's frame, not the symbol (a large symbol would push the layout out of the window).
        override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
        override func layout() {
            super.layout()
            if let w = shelfWindow, let cv = w.contentView, toolTip == L.overflowTip, image?.accessibilityDescription != nil {
                w.actionMenuAnchor = convert(NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), to: cv)
            }
        }
        @objc func show() {
            guard let w = shelfWindow else { return }
            let menu = Menus.shelfMenu(for: w)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), in: self)
        }
    }
}

// MARK: - Stack (the compact shelf)

struct StackView: View {
    @ObservedObject var shelf: Shelf
    let window: ShelfWindow
    @ObservedObject var manager = ShelfManager.shared
    @State private var hovering = false

    var body: some View {
        ZStack(alignment: .top) {
            if shelf.items.isEmpty {
                // Empty: only the hint, and the whole card moves the shelf.
                WindowDragHandle(window: window)
                if let st = shelf.share {
                    VStack(spacing: 10) {
                        Image(nsImage: st.service.logo).resizable().frame(width: 34, height: 34)
                        ShareStatus(shelf: shelf, state: st)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 10)
                }
                Text(shelf.share == nil ? (shelf.instantHoverTitle ?? L.dropFilesHere) : "")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                if hovering && !manager.recent.isEmpty {
                    VStack {
                        Spacer()
                        Button { manager.restore(into: shelf) } label: {
                            Label(L.restoreHover, systemImage: "arrow.uturn.backward")
                                .font(.system(size: 11, weight: .medium))
                                .padding(.horizontal, 12).padding(.vertical, 7)
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .glass(Capsule(), interactive: true)
                        .help(L.restoreTip)
                        .padding(.bottom, 12)
                    }
                }
            } else {
                VStack(spacing: 0) {
                    Color.clear.frame(height: 44)
                    ZStack {
                        Preview(items: shelf.items)
                        ItemInteraction(window: window, items: { shelf.items }, onClick: {
                            shelf.selection = []
                            shelf.mode = .detail
                        }, onDoubleClick: nil)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    Group {
                        if let st = shelf.share { ShareStatus(shelf: shelf, state: st) }
                        else { NamePill(shelf: shelf, first: shelf.items[0]) }
                    }
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                        .padding(.bottom, 12)
                }
            }
            if !shelf.items.isEmpty || hovering {
                topBar
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }

    private var topBar: some View {
        ZStack(alignment: .top) {
            // Grabber: the pill at the top moves the shelf.
            ZStack {
                WindowDragHandle(window: window)
                Grabber(active: shelf.isKey).allowsHitTesting(false)
            }
            .frame(width: 70, height: 18)
            HStack(alignment: .top) {
                GlassCircleButton(symbol: "xmark", help: L.closeTip) {
                    if NSEvent.modifierFlags.contains(.option) {
                        shelf.remove(shelf.items)
                    } else {
                        ShelfManager.shared.close(window)
                    }
                }
                Spacer()
                if shelf.pinned {
                    Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.secondary).padding(.top, 20)
                }
                if let c = shelf.indicator, shelf.alwaysShowIndicator || Prefs.colorLabels || shelf.color != nil {
                    Circle().fill(Color(nsColor: c.color)).frame(width: 7, height: 7).padding(.top, 21)
                }
                Spacer()
                GlassMenuButton(window: window)
                    .popover(isPresented: $shelf.showCustomize, arrowEdge: .bottom) { CustomizePopover(shelf: shelf) }
            }
            .padding(.horizontal, 10)
            .padding(.top, 10)
        }
    }
}

/// One file: its large thumbnail. Several: a fanned stack.
struct Preview: View {
    let items: [ShelfItem]
    var body: some View {
        content
            .transition(.scale(scale: 0.6).combined(with: .opacity))
            .id(items.map(\.id))
            .animation(Motion.addToShelf, value: items.map(\.id))
    }

    @ViewBuilder private var content: some View {
        if items.count == 1 {
            Thumb(item: items[0], size: 84)
                .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
        } else {
            Fan(items: Array(items.prefix(3)))
        }
    }
}

/// The glass capsule at the bottom: file name (or "4 Images") and a chevron; opens the detail view.
struct NamePill: View {
    @ObservedObject var shelf: Shelf
    /// Observed so a link's page title shows up when it arrives.
    @ObservedObject var first: ShelfItem
    var body: some View {
        let one = shelf.items.count == 1 ? shelf.items[0] : nil
        let text = shelf.customName.flatMap { $0.isEmpty ? nil : $0 }
            ?? one.map { $0.url?.lastPathComponent ?? $0.name } ?? shelf.title
        Button {
            shelf.selection = []
            shelf.mode = .detail
        } label: {
            HStack(spacing: 6) {
                Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glass(Capsule(), interactive: true)
        .help(shelf.totalSize.map { byteFormatter.string(fromByteCount: $0) } ?? L.calculatingSize)
    }
}

/// Up to three items fanned out like a stack of cards.
struct Fan: View {
    let items: [ShelfItem]
    var body: some View {
        ZStack {
            ForEach(Array(items.enumerated().reversed()), id: \.element.id) { i, item in
                Thumb(item: item, size: 84)
                    .rotationEffect(.degrees(items.count == 1 ? 0 : Double(i) * (i % 2 == 0 ? -7 : 7)))
                    .offset(x: CGFloat(i) * (i % 2 == 0 ? -8 : 8), y: CGFloat(i) * -3)
                    .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
            }
        }
    }
}

struct Thumb: View {
    @ObservedObject var item: ShelfItem
    let size: CGFloat
    /// List rows: the thumbnail at its own aspect, no page treatment.
    var flat = false
    var body: some View {
        Group {
            if flat, let t = item.thumbnail {
                Image(nsImage: t).resizable().aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            } else if item.kind == .text {
                Text(item.text ?? "")
                    .font(.system(size: max(6, size / 12)))
                    .foregroundStyle(.black.opacity(0.8))
                    .frame(width: size * 0.78, height: size * 0.9, alignment: .topLeading)
                    .padding(4)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 4))
                    .clipped()
            } else if let t = item.thumbnail, item.isPage {
                // A page: portrait (0.7 : 1), top-aligned, small rounded corners.
                Image(nsImage: t).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: size * 0.7, height: size, alignment: .top)
                    .clipShape(RoundedRectangle(cornerRadius: max(3, size * 0.07), style: .continuous))
            } else if let t = item.thumbnail {
                Image(nsImage: t).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(nsImage: item.icon).resizable().aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: size, height: size)
        .onAppear { item.loadThumbnail(size: size * 1.5) }
    }
}

// MARK: - Detail

struct DetailView: View {
    @ObservedObject var shelf: Shelf
    let window: ShelfWindow

    var body: some View {
        ScrollView {
            if shelf.listMode {
                LazyVStack(spacing: 0) {
                    ForEach(shelf.items) { item in Row(shelf: shelf, item: item, window: window) }
                }
                .padding(.horizontal, 12).padding(.top, 14).padding(.bottom, 6)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], spacing: 10) {
                    ForEach(shelf.items) { item in Cell(shelf: shelf, item: item, window: window) }
                    if shelf.items.contains(where: { $0.kind == .file }) {
                        RevealTile { Menus.reveal(shelf.targetItems.filter { $0.kind == .file }) }
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .background(ClickCatcher { shelf.selection = [] })
    }
}

/// The grid's "Reveal in Finder" tile (shelf-grid.item.reveal-in-finder).
struct RevealTile: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: "arrowshape.turn.up.right.circle")
                    .font(.system(size: 50, weight: .light))
                    .foregroundStyle(.secondary)
                    .frame(height: 70)
                Text("Reveal in Finder").font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 118)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ClickCatcher: NSViewRepresentable {
    let action: () -> Void
    func makeNSView(context: Context) -> V { let v = V(); v.action = action; return v }
    func updateNSView(_ v: V, context: Context) { v.action = action }
    final class V: NSView {
        var action: (() -> Void)?
        override func mouseDown(with event: NSEvent) { action?() }
    }
}

private func select(_ item: ShelfItem, in shelf: Shelf) {
    let f = NSEvent.modifierFlags
    if f.contains(.command) {
        if shelf.selection.contains(item.id) { shelf.selection.remove(item.id) } else { shelf.selection.insert(item.id) }
    } else if f.contains(.shift), let anchor = shelf.items.firstIndex(where: { shelf.selection.contains($0.id) }),
              let i = shelf.items.firstIndex(of: item) {
        let r = min(anchor, i)...max(anchor, i)
        shelf.selection = Set(shelf.items[r].map(\.id))
    } else {
        shelf.selection = [item.id]
    }
}

private func dragSet(_ item: ShelfItem, in shelf: Shelf) -> [ShelfItem] {
    shelf.selection.contains(item.id) ? shelf.selectedItems : [item]
}

struct Cell: View {
    @ObservedObject var shelf: Shelf
    @ObservedObject var item: ShelfItem
    let window: ShelfWindow
    var body: some View {
        let selected = shelf.selection.contains(item.id)
        ZStack {
            VStack(spacing: 3) {
                Thumb(item: item, size: 70)
                    .shadow(color: .black.opacity(0.25), radius: 4, y: 2)
                    .padding(.bottom, 4)
                Text(item.url?.lastPathComponent ?? item.name)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(selected ? Color.accentColor : .clear, in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(selected ? Color.white : Color.primary)
                if item.kind == .file {
                    Text(byteFormatter.string(fromByteCount: item.size))
                        .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity)
            .background(selected ? Color.primary.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 10))
            ItemInteraction(window: window, items: { dragSet(item, in: shelf) },
                            onClick: { select(item, in: shelf) },
                            onDoubleClick: { Menus.doubleClick(dragSet(item, in: shelf), in: window) },
                            onRightClick: { if !shelf.selection.contains(item.id) { shelf.selection = [item.id] } })
        }
        .frame(height: 118)
    }
}

struct Row: View {
    @ObservedObject var shelf: Shelf
    @ObservedObject var item: ShelfItem
    let window: ShelfWindow
    var body: some View {
        let selected = shelf.selection.contains(item.id)
        ZStack {
            HStack(spacing: 10) {
                Thumb(item: item, size: 24, flat: true)
                Text(item.url?.lastPathComponent ?? item.name).font(.system(size: 13)).lineLimit(1).truncationMode(.middle)
                Spacer()
                if item.kind == .file {
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(byteFormatter.string(fromByteCount: item.size)).font(.system(size: 11)).foregroundStyle(.secondary)
                        if let d = item.detail {
                            Text(d).font(.system(size: 10)).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .onAppear { item.loadDetail() }
            .background(selected ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
            ItemInteraction(window: window, items: { dragSet(item, in: shelf) },
                            onClick: { select(item, in: shelf) },
                            onDoubleClick: { Menus.doubleClick(dragSet(item, in: shelf), in: window) },
                            onRightClick: { if !shelf.selection.contains(item.id) { shelf.selection = [item.id] } })
        }
    }
}

/// Click, double-click, right-click and drag-out for an item (or the whole stack).
struct ItemInteraction: NSViewRepresentable {
    let window: ShelfWindow
    let items: () -> [ShelfItem]
    var onClick: (() -> Void)?
    var onDoubleClick: (() -> Void)?
    var onRightClick: (() -> Void)?

    func makeNSView(context: Context) -> V { let v = V(); update(v); return v }
    func updateNSView(_ v: V, context: Context) { update(v) }
    private func update(_ v: V) {
        v.shelfWindow = window
        v.items = items
        v.onClick = onClick
        v.onDoubleClick = onDoubleClick
        v.onRightClick = onRightClick
    }

    final class V: NSView {
        weak var shelfWindow: ShelfWindow?
        var items: (() -> [ShelfItem])?
        var onClick: (() -> Void)?
        var onDoubleClick: (() -> Void)?
        var onRightClick: (() -> Void)?
        private var down: NSEvent?
        private var dragged = false

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            down = event
            dragged = false
            if event.clickCount == 2 { onDoubleClick?(); down = nil }
            else if onDoubleClick != nil { onClick?() }
        }

        override func mouseDragged(with event: NSEvent) {
            guard let down, !dragged, let w = shelfWindow else { return }
            let a = down.locationInWindow, b = event.locationInWindow
            guard hypot(a.x - b.x, a.y - b.y) > 3 else { return }
            dragged = true
            w.beginDrag(items?() ?? [], event: down, from: self)
        }

        override func mouseUp(with event: NSEvent) {
            // Stack: a plain click opens the detail view; cells select on mouse-down instead.
            if down != nil, !dragged, onDoubleClick == nil { onClick?() }
            down = nil
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            guard let w = shelfWindow else { return nil }
            onRightClick?()
            let its = items?() ?? []
            return its.isEmpty ? nil : (onDoubleClick == nil ? Menus.shelfMenu(for: w) : Menus.itemMenu(its, in: w))
        }
    }
}

/// The pill at the top of the shelf. Pulses while the shelf is key (GrabberLayerPulseAnimation).
struct Grabber: View {
    let active: Bool
    @State private var lit = false
    private static let rest = 0.35
    var body: some View {
        Capsule().fill(Color.primary)
            .frame(width: 36, height: 5)
            .opacity(lit ? 1 : Self.rest)
            .onAppear { setLit(active) }
            .onChange(of: active) { _, on in setLit(on) }
    }
    private func setLit(_ on: Bool) {
        if on {
            withAnimation(Motion.grabberPulse) { lit = true }
        } else {
            withAnimation(.easeOut(duration: 0.2)) { lit = false }
        }
    }
}

struct ShareStatus: View {
    @ObservedObject var shelf: Shelf
    let state: ShareState
    @State private var showDetails = false

    var body: some View {
        HStack(spacing: 7) {
            switch state.phase {
            case .preparing, .creatingLink:
                ProgressView().controlSize(.mini)
                Text(state.phase == .preparing ? "Preparing..." : "Creating Link...").lineLimit(1)
            case .uploading(let p):
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.15), lineWidth: 2.2)
                    Circle().trim(from: 0, to: max(0.02, p)).stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 13, height: 13)
                .animation(.linear(duration: 0.15), value: p)
                Text("Uploading...").lineLimit(1)
                Text("\(Int(p * 100))%").foregroundStyle(.secondary).monospacedDigit()
            case .done(let url):
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text("Link copied to clipboard").lineLimit(1)
                Button("Open") { NSWorkspace.shared.open(url); shelf.share = nil }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor).fontWeight(.semibold)
            case .failed(let msg):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                Text("Failed uploading").lineLimit(1)
                Button("Show Details") { showDetails = true }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor).fontWeight(.semibold)
                    .popover(isPresented: $showDetails) {
                        Text(msg).font(.system(size: 12)).padding(12).frame(width: 260).fixedSize(horizontal: false, vertical: true)
                    }
            }
            if showsCancel {
                Button { CloudShare.cancel(shelf) } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Cancel")
            }
        }
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 12).padding(.vertical, 7)
        .glass(Capsule(), interactive: true)
        .transition(.opacity.combined(with: .scale(scale: 0.95)))
        .onChange(of: state.phase) { _, phase in dismissLater(phase) }
        .onAppear { dismissLater(state.phase) }
    }

    private var showsCancel: Bool {
        switch state.phase {
        case .preparing, .uploading: true
        case .failed: true  // dismisses the error
        default: false
        }
    }

    private func dismissLater(_ phase: ShareState.Phase) {
        guard case .done = phase else { return }
        let current = shelf.share
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
            if shelf.share == current { withAnimation { shelf.share = nil } }
        }
    }
}

struct RecentActionsOverlay: View {
    @ObservedObject var shelf: Shelf

    struct Entry: Identifiable {
        let id: String
        let title: String
        let image: NSImage
        let run: () -> Void
    }

    private var entries: [Entry] {
        let items = shelf.targetItems
        let w = ShelfManager.shared.windows.first { $0.shelf === shelf }
        return Prefs.recentActions.compactMap { id in
            if id.hasPrefix("cloud_"), let svc = CloudService(rawValue: String(id.dropFirst(6))), svc.isAvailable, svc.accepts(items) {
                let logo = svc.logo
                return Entry(id: id, title: svc.actionTitle, image: logo) { CloudShare.begin(svc, items: items, shelf: shelf, window: w) }
            }
            if id.hasPrefix("custom:"), let ca = CustomActions.find(id), ca.applies(items) {
                return Entry(id: id, title: ca.name, image: NSImage(systemSymbolName: ca.template.op.symbol, accessibilityDescription: nil) ?? NSImage()) {
                    ca.run(items, shelf: shelf)
                }
            }
            if let op = FileOp.find(id), op.applies(items) {
                return Entry(id: id, title: Menus.title(op, items), image: NSImage(systemSymbolName: op.symbol, accessibilityDescription: nil) ?? NSImage()) {
                    Menus.invoke(op, items: items, in: w)
                }
            }
            return nil
        }
    }

    var body: some View {
        let list = entries
        VStack(alignment: .leading, spacing: 2) {
            Text("Recent Actions").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.bottom, 2)
            if list.isEmpty {
                Text(L.noContent).font(.system(size: 12)).foregroundStyle(.secondary).padding(8)
            }
            ForEach(list) { e in
                Button {
                    shelf.showRecentActions = false
                    e.run()
                } label: {
                    HStack(spacing: 8) {
                        Image(nsImage: e.image).resizable().aspectRatio(contentMode: .fit).frame(width: 16, height: 16)
                        Text(e.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .frame(width: 180)
        .glass(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .transition(.opacity.combined(with: .scale(scale: 0.96)))
    }
}
