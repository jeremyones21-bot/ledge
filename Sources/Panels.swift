import SwiftUI
import AppKit

struct PanelView: View {
    @ObservedObject var shelf: Shelf
    let panel: ActionPanel
    let window: ShelfWindow

    var body: some View {
        switch panel.kind {
        case .customize: EmptyView()
        case .share(let svc): ShareSheetView(shelf: shelf, service: svc, items: panel.items)
        case .commandBar: CommandBar(shelf: shelf, panel: panel, window: window)
        case .configure(let id):
            if let op = FileOp.find(id) { ConfigView(shelf: shelf, op: op, items: panel.items) }
        }
    }
}

var panelWidthFor: (ActionPanel?) -> CGFloat = { p in
    switch p?.kind {
    case .configure, .share: return ConfigView.panelWidth
    default: break
    }
    return 300
}

struct PanelCard<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 12)
            .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Label on the left, control on the right.
struct PanelRow<Control: View>: View {
    let label: String
    @ViewBuilder var control: Control
    init(_ label: String, @ViewBuilder control: () -> Control) { self.label = label; self.control = control() }
    var body: some View {
        HStack {
            Text(label).lineLimit(1)
            Spacer(minLength: 8)
            control
        }
        .frame(minHeight: 34)
    }
}

struct PanelChrome<Content: View>: View {
    let title: String
    var description: String? = nil
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if let description {
                Text(description).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
    }
}

// MARK: - Customize (shelf-settings.*)

struct CustomizePopover: View {
    @ObservedObject var shelf: Shelf
    @State private var name = ""
    @FocusState private var nameFocused: Bool

    var body: some View {
        Form {
            Section {
                TextField(L.shelfName, text: $name, prompt: Text(Shelf.describe(shelf.items)))
                    .focused($nameFocused)
                    .onSubmit(commit)
                    .onChange(of: name) { _, _ in commit() }
            }
            Section {
                Toggle(L.alwaysShowIndicator, isOn: $shelf.alwaysShowIndicator)
                LabeledContent(L.indicatorColor) {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(24), spacing: 8), count: 5), spacing: 8) {
                        swatch(nil)
                        ForEach(ShelfColor.allCases) { swatch($0) }
                    }
                    .fixedSize()
                }
            }
            Section {
                Toggle(L.pinShelf, isOn: Binding(get: { shelf.pinned }, set: { ShelfManager.shared.setPinned($0, shelf) }))
                Toggle(L.keepInOwnSpace, isOn: $shelf.keepInSpace)
            } footer: {
                Text(L.shelfSettingsFooter).font(.system(size: 11)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .formStyle(.grouped)
        .toggleStyle(.switch)
        .frame(width: 330)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            name = shelf.customName ?? Shelf.describe(shelf.items)
            nameFocused = true  // the name is selected when it opens
        }
    }

    private func commit() {
        let t = name.trimmingCharacters(in: .whitespaces)
        shelf.customName = t.isEmpty || t == Shelf.describe(shelf.items) ? nil : t
        ShelfManager.shared.assignColors()
    }

    private func swatch(_ c: ShelfColor?) -> some View {
        let selected = shelf.color == c
        return Button {
            shelf.color = c
            ShelfManager.shared.assignColors()
        } label: {
            Circle()
                .fill(Color(nsColor: c?.color ?? ShelfColor.defaultColor))
                .frame(width: 20, height: 20)
                .padding(2)
                .overlay(Circle().strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .help(c?.title ?? "Gray")
    }
}

// MARK: - Command bar (⌘K)

struct CommandBar: View {
    @ObservedObject var shelf: Shelf
    let panel: ActionPanel
    let window: ShelfWindow
    @State private var query = ""
    @FocusState private var focused: Bool

    struct Entry: Identifiable {
        let id: String
        let title: String
        let symbol: String
        let keywords: [String]
        let run: () -> Void
    }

    private var entries: [Entry] {
        let items = panel.items
        var e = FileOp.available(for: items).map { op in
            Entry(id: op.id, title: Menus.title(op, items), symbol: op.symbol, keywords: op.keywords) {
                shelf.panel = nil
                DispatchQueue.main.async { Menus.invoke(op, items: items, in: window) }
            }
        }
        for ca in CustomActions.all where ca.applies(items) {
            e.append(Entry(id: ca.instantID, title: ca.name, symbol: ca.template.op.symbol, keywords: [ca.template.name.lowercased()]) {
                shelf.panel = nil
                ca.run(items, shelf: shelf)
            })
        }
        if !items.isEmpty {
            e.append(Entry(id: "quick_look", title: L.quickLook, symbol: "eye", keywords: ["preview"]) { shelf.panel = nil; window.toggleQuickLook() })
            e.append(Entry(id: "copy_items", title: L.copyItem(Shelf.describe(items)), symbol: "doc.on.clipboard", keywords: ["copy", "clipboard", "pasteboard"]) {
                shelf.panel = nil; PasteboardReader.write(items, to: .general); shelf.flash(L.copiedItems(items.count))
            })
            e.append(Entry(id: "clear_shelf", title: L.clearShelf, symbol: "xmark.bin", keywords: ["remove", "delete"]) { shelf.panel = nil; shelf.remove(shelf.items) })
        }
        e.append(Entry(id: "add_clipboard", title: L.addFromClipboard, symbol: "doc.on.clipboard", keywords: ["paste", "clipboard", "pasteboard"]) { shelf.panel = nil; window.pasteFromClipboard() })
        e.append(Entry(id: "dock", title: L.dockToEdge, symbol: "sidebar.squares.left", keywords: ["hide"]) { shelf.panel = nil; window.dock(nil) })
        e.append(Entry(id: "customize", title: L.customize, symbol: "slider.horizontal.3", keywords: ["name", "color"]) { shelf.panel = nil; shelf.showCustomize = true })
        return e
    }

    private var results: [(String?, [Entry])] {
        let all = entries
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty {
            let recentIDs = Prefs.recentActions
            let recent = recentIDs.compactMap { id in all.first { $0.id == id } }
            let rest = all.filter { e in !recent.contains { $0.id == e.id } }
            return recent.isEmpty ? [(L.suggested, rest)] : [(L.recentlyUsed, recent), (L.suggested, rest)]
        }
        return [(nil, all.filter { $0.title.lowercased().contains(q) || $0.keywords.contains { $0.hasPrefix(q) } })]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L.searchPlaceholder, text: $query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { results.first?.1.first?.run() }
            }
            .padding(10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(Array(results.enumerated()), id: \.offset) { _, section in
                        if let h = section.0 {
                            Text(h).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                                .padding(.horizontal, 10).padding(.top, 6)
                        }
                        ForEach(section.1) { e in
                            Button(action: e.run) {
                                HStack {
                                    Image(systemName: e.symbol).frame(width: 18)
                                    Text(e.title)
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                                .padding(.horizontal, 10).padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 260)
        }
        .font(.system(size: 12))
        .onAppear { focused = true }
    }
}

// MARK: - Action options

struct ConfigView: View {
    static let panelWidth: CGFloat = 380
    @ObservedObject var shelf: Shelf
    let op: FileOp
    let items: [ShelfItem]
    @State private var c = OpConfig()
    @State private var compressLevel = 0
    @State private var error: String?

    private var n: Int { items.count }
    private func files(_ one: String, _ many: String) -> String { n == 1 ? one : many }

    var title: String {
        switch op.id {
        case "file_op_copy": "Copy \(files("File", "Files")) to Destination"
        case "file_op_move": "Move \(files("File", "Files")) to Destination"
        case "zip": "Create ZIP Archive"
        case "img_resize": "Resize Images"
        case "img_convert": "Convert \(files("Image", "Images")) Format"
        case "img_compress": "Compress \(files("Image", "Images"))"
        case "img_to_pdf": "Create PDF from \(files("image", "images"))"
        case "img_ocr": "Extract Text from Image"
        case "img_stitch": "Stitch Images"
        case "pdf_password": "Protect PDF Using a Password"
        case "open_with_application": "Open with Application"
        case "file_op_singleRename": "Rename File"
        case "file_op_batchRename": "Rename \(files("File", "\(n) Files"))"
        default: op.title
        }
    }

    var description: String? {
        switch op.id {
        case "file_op_copy": "Copy files to the specified destination."
        case "file_op_move": "Move files to the specified destination."
        case "zip": "Create a ZIP archive in the specified destination folder."
        case "img_resize": "Modify the image's size by selecting a predefined option or specifying your own dimensions."
        case "img_convert": "Convert the format of an image to the specified format."
        case "img_compress": "Compress images and photos for displaying on web pages, sharing on social networks or sending by email."
        case "img_to_pdf": "Create a single PDF file from multiple images."
        case "img_ocr": "Analyzes the images and extracts the text onto your clipboard or creates new text files containing the extracted text."
        case "img_stitch": "Create a single image from multiple images."
        case "pdf_password": "Protect your PDF with a password to prevent unauthorized access to the file content, especially for file sharing or archiving."
        case "open_with_application": "Opens files with the specified application."
        case "file_op_batchRename": "Rename multiple files using find-and-replace matching or a custom naming format."
        default: nil
        }
    }

    private var producesFiles: Bool {
        ["zip", "img_resize", "img_convert", "img_compress", "img_to_pdf", "img_stitch", "pdf_password"].contains(op.id)
            || (op.id == "img_ocr" && !c.ocrToClipboard)
    }
    private var hasCreateCopy: Bool { ["img_resize", "img_compress", "pdf_password"].contains(op.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                GlassIconButton(symbol: "chevron.left", help: L.cancel, size: 30) { shelf.panel = nil }
                    .keyboardShortcut(.cancelAction)
                VStack(alignment: .leading, spacing: 1) {
                    Text(op.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(n == 1 ? (items[0].url?.lastPathComponent ?? items[0].name) : Shelf.describe(items))
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 6)
                Button(action: submit) {
                    Text(L.continue).font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .background(Color.accentColor, in: Capsule())
                .keyboardShortcut(.defaultAction)
            }
            form
            if producesFiles && (!hasCreateCopy || c.createCopy) {
                PanelCard {
                    PanelRow("Show output in") {
                        Picker("", selection: $c.reveal) { ForEach(RevealAction.allCases) { Text($0.title).tag($0) } }
                            .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                    }
                    Divider()
                    PanelRow("Save in") { folderMenu(defaultName: Operations.defaultOutput(op.id).lastPathComponent) }
                }
            }
            if let error {
                Text(error).font(.system(size: 11)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(width: Self.panelWidth, alignment: .leading)
        .font(.system(size: 13))
        .toggleStyle(.switch)
        .controlSize(.small)
        .onAppear(perform: setup)
    }

    @ViewBuilder private var form: some View {
        switch op.id {
        case "file_op_copy", "file_op_move":
            PanelCard { PanelRow("Destination") { folderMenu(defaultName: nil) } }
        case "zip":
            PanelCard {
                PanelRow("Filename") { TextField("Archive", text: $c.filename).textFieldStyle(.roundedBorder).frame(width: 150) }
                Divider()
                PanelRow("ZIP Password:") { SecureField("Optional Password", text: $c.password).textFieldStyle(.roundedBorder).frame(width: 150) }
            }
        case "img_resize":
            PanelCard {
                PanelRow("Dimension") {
                    Picker("", selection: $c.resizeByPercent) {
                        Text("Custom (percent)").tag(true)
                        Text("Custom (pixels)").tag(false)
                    }
                    .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                }
                Divider()
                if c.resizeByPercent {
                    PanelRow("Width (in %)") { number($c.percentW) }
                    Divider()
                    PanelRow("Height (in %)") { number($c.percentH) }
                } else {
                    PanelRow("Max. width (in px)") { number($c.maxW) }
                    Divider()
                    PanelRow("Max. height (in px)") { number($c.maxH) }
                }
                Divider()
                PanelRow("Create copy") { Toggle("", isOn: $c.createCopy).labelsHidden() }
            }
        case "img_convert":
            PanelCard {
                PanelRow("Target format") {
                    Picker("", selection: $c.format) { ForEach(ImageFormat.allCases) { Text($0.title).tag($0) } }
                        .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                }
                if c.format.lossy {
                    Divider()
                    HStack(spacing: 6) {
                        (Text("Image quality ") + Text("\(Int((c.quality * 100).rounded()))%").bold())
                            .lineLimit(1).fixedSize()
                        Spacer(minLength: 4)
                        Text("0%").font(.system(size: 11)).foregroundStyle(.secondary)
                        Slider(value: $c.quality, in: 0...1).frame(minWidth: 60)
                        Text("100%").font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                }
            }
            if c.format.lossy { footnote(qualityText) }
        case "img_compress":
            PanelCard {
                PanelRow("Image quality") {
                    Picker("", selection: $compressLevel) {
                        Text("High Quality").tag(0)
                        Text("Medium Quality").tag(1)
                        Text("Low Quality").tag(2)
                    }
                    .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                }
                Divider()
                PanelRow("Create copy") { Toggle("", isOn: $c.createCopy).labelsHidden() }
            }
            footnote("Compression might take a while")
        case "img_to_pdf", "img_stitch":
            PanelCard {
                PanelRow("Filename") {
                    TextField(op.id == "img_stitch" ? "Stitched Image" : "PDF from Images", text: $c.filename)
                        .textFieldStyle(.roundedBorder).frame(width: 150)
                }
            }
        case "img_ocr":
            PanelCard {
                PanelRow("Output") {
                    Picker("", selection: $c.ocrToClipboard) {
                        Text("Clipboard").tag(true)
                        Text("Text File").tag(false)
                    }
                    .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                }
            }
        case "pdf_password":
            PanelCard {
                PanelRow("Password") { SecureField("Enter a password", text: $c.password).textFieldStyle(.roundedBorder).frame(width: 150) }
                Divider()
                PanelRow("Create copy") { Toggle("", isOn: $c.createCopy).labelsHidden() }
            }
        case "open_with_application":
            PanelCard {
                PanelRow("Application") {
                    Button(action: pickApp) {
                        HStack(spacing: 4) {
                            if let app = c.app {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: app.path)).resizable().frame(width: 16, height: 16)
                                Text(FileManager.default.displayName(atPath: app.path)).lineLimit(1)
                            } else {
                                Text("Choose Application...")
                            }
                        }
                    }
                    .buttonStyle(.borderless)
                }
            }
        case "file_op_singleRename":
            PanelCard {
                PanelRow("Name:") { TextField("", text: $c.newName).textFieldStyle(.roundedBorder).frame(width: 170).onSubmit(submit) }
            }
        case "file_op_batchRename":
            PanelCard {
                PanelRow("Rename option") {
                    Picker("", selection: $c.renameReplace) {
                        Text("Replace Text").tag(true)
                        Text("Custom Format").tag(false)
                    }
                    .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                }
                Divider()
                if c.renameReplace {
                    PanelRow("Find") { TextField("", text: $c.find).textFieldStyle(.roundedBorder).frame(width: 150) }
                    Divider()
                    PanelRow("Replace with") { TextField("", text: $c.replace).textFieldStyle(.roundedBorder).frame(width: 150) }
                    Divider()
                    PanelRow("Case sensitive") { Toggle("", isOn: $c.caseSensitive).labelsHidden() }
                } else {
                    PanelRow("Format") { TextField("new_#counter", text: $c.template).textFieldStyle(.roundedBorder).frame(width: 150) }
                    Divider()
                    PanelRow("Counter start value") {
                        TextField("", value: $c.counterStart, format: .number).textFieldStyle(.roundedBorder).frame(width: 60)
                    }
                }
            }
            if !c.renameReplace { footnote("Available variables: #counter, #date & #original") }
            PanelCard {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Preview").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                    ForEach(Array(Operations.renamePlan(Array(items.prefix(5)), c).enumerated()), id: \.offset) { _, p in
                        HStack(spacing: 4) {
                            Text(p.0.url?.lastPathComponent ?? p.0.name).lineLimit(1).truncationMode(.middle)
                            Image(systemName: "arrow.right").font(.system(size: 9))
                            Text(p.1).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                        }
                        .font(.system(size: 11))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 8)
            }
        default:
            EmptyView()
        }
    }

    private var qualityText: String {
        switch c.quality {
        case 0.9...: "High quality, minimal compression. Compression will be fast."
        case 0.75..<0.9: "Good quality, moderate compression. Compression will be quick."
        case 0.6..<0.75: "Moderate quality, noticeable compression. Compression time may increase."
        case 0.45..<0.6: "Lower quality, higher compression. Compression may take a bit longer."
        case 0.25..<0.45: "Significant quality loss, heavy compression. Compression might take a long time."
        default: "Very low quality, maximum compression. Compression will take a long time."
        }
    }

    private func footnote(_ t: String) -> some View {
        Text(t).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 4)
    }

    private func number(_ value: Binding<Double>) -> some View {
        TextField("", value: value, format: .number).textFieldStyle(.roundedBorder).frame(width: 70)
    }

    /// "Save in ▾ 📁 Downloads": the default folder, the usual places, and Choose Folder...
    private func folderMenu(defaultName: String?) -> some View {
        let fm = FileManager.default
        let places = [fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0],
                      fm.urls(for: .desktopDirectory, in: .userDomainMask)[0],
                      fm.urls(for: .documentDirectory, in: .userDomainMask)[0]]
        let current = c.destination.map { fm.displayName(atPath: $0.path) } ?? defaultName ?? L.selectFolder
        return Menu {
            if let defaultName { Button(defaultName) { c.destination = nil } }
            ForEach(places, id: \.self) { u in Button(fm.displayName(atPath: u.path)) { c.destination = u } }
            Divider()
            Button(L.chooseFolder, action: pickFolder)
        } label: {
            Label(current, systemImage: "folder.fill")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    // MARK: Actions

    private func setup() {
        if let p = UserDefaults.standard.string(forKey: PK.lastDestination + "." + op.id) {
            c.destination = URL(fileURLWithPath: p)
        }
        if let p = UserDefaults.standard.string(forKey: PK.lastOpenWithApp) { c.app = URL(fileURLWithPath: p) }
        if op.id == "file_op_singleRename" { c.newName = items.first?.url?.lastPathComponent ?? "" }
        if op.id == "zip" { c.filename = n == 1 ? (items[0].url?.deletingPathExtension().lastPathComponent ?? "") : "Archive" }
        if op.id == "img_compress" { c.quality = 0.8 }
        if producesFiles {
            c.reveal = .finder
            if c.destination == nil { c.destination = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] }
        }
        if op.id == "img_convert" { c.quality = 1.0 }
    }

    private func pickFolder() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        p.prompt = L.selectFolder
        switch op.id {
        case "file_op_copy": p.message = "Select the folder where the files should be copied to"
        case "file_op_move": p.message = "Select the folder where the files should be moved to"
        default: break
        }
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url { c.destination = u }
    }

    private func pickApp() {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        p.canChooseFiles = true
        NSApp.activate(ignoringOtherApps: true)
        if p.runModal() == .OK, let u = p.url { c.app = u }
    }

    private func submit() {
        error = nil
        switch op.id {
        case "file_op_copy", "file_op_move":
            guard c.destination != nil else { error = "No destination selected. Please select a destination and try again."; return }
        case "zip":
            if c.filename.trimmingCharacters(in: .whitespaces).count < 3 { error = "The filename must have 3 or more characters."; return }
            if !c.password.isEmpty && c.password.count < 3 { error = "Password must at least have 3 characters."; return }
        case "pdf_password":
            if c.password.count < 3 { error = "Password must at least have 3 characters."; return }
        case "img_resize":
            let vals = c.resizeByPercent ? [c.percentW, c.percentH] : [c.maxW, c.maxH]
            if vals.contains(where: { $0 <= 0 || $0 > 100_000 }) {
                error = "The provided width and/or height are invalid. Please try again with different values."; return
            }
        case "open_with_application":
            guard c.app != nil else { error = "No application has been specified. Update the configuration and try again."; return }
        case "file_op_singleRename":
            if let e = Operations.validateFilename(c.newName) { error = e; return }
        case "file_op_batchRename":
            if c.renameReplace && c.find.isEmpty { error = "Field cannot be empty"; return }
            if !c.renameReplace {
                if c.template.isEmpty { error = "Field cannot be empty"; return }
                if let bad = c.template.first(where: { $0 == "/" || $0 == ":" }) {
                    error = "The following character is not allowed in the custom format: \"\(bad)\""; return
                }
            }
        case "img_compress":
            c.quality = [0.8, 0.6, 0.4][compressLevel]
        default: break
        }
        if let d = c.destination { UserDefaults.standard.set(d.path, forKey: PK.lastDestination + "." + op.id) }
        if let a = c.app { UserDefaults.standard.set(a.path, forKey: PK.lastOpenWithApp) }
        let instant = shelf.panel?.instant ?? false
        shelf.panel = nil
        let s = shelf
        Operations.run(op, items: items, config: c, shelf: shelf) { ok in
            // After an Instant Action, close the shelf on success unless set to keep it open.
            guard instant, ok, InstantActions.closeShelfAfterSuccess, s.items.isEmpty, !s.pinned,
                  let w = ShelfManager.shared.windows.first(where: { $0.shelf === s }) else { return }
            ShelfManager.shared.close(w)
        }
    }
}
