import SwiftUI
import AppKit

/// Custom Actions: "Create actions with predefined parameters for frequent tasks. Custom actions
/// work alongside built-in ones." (user-operations.*, user-operation.template.*).
struct CustomAction: Codable, Identifiable, Equatable {
    enum Template: String, Codable, CaseIterable, Identifiable {
        case zip, move, copy, imageResize, imageCompress, imageConvert, imageToPDF, imageOCR, imageStitch, openWith, rename
        var id: String { rawValue }
        /// The built-in action it presets.
        var opID: String {
            switch self {
            case .zip: "zip"
            case .move: "file_op_move"
            case .copy: "file_op_copy"
            case .imageResize: "img_resize"
            case .imageCompress: "img_compress"
            case .imageConvert: "img_convert"
            case .imageToPDF: "img_to_pdf"
            case .imageOCR: "img_ocr"
            case .imageStitch: "img_stitch"
            case .openWith: "open_with_application"
            case .rename: "file_op_batchRename"
            }
        }
        var op: FileOp { FileOp.find(opID)! }
        /// user-operation.template.*.name
        var name: String {
            switch self {
            case .zip: "Create ZIP Archive"
            case .move: "Move Files to Folder"
            case .copy: "Copy Files to Folder"
            case .imageResize: "Resize Images"
            case .imageCompress: "Compress Images"
            case .imageConvert: "Convert Images"
            case .imageToPDF: "Convert Images to PDF"
            case .imageOCR: "Extract Text from Image"
            case .imageStitch: "Stitch Images"
            case .openWith: "Open with Application"
            case .rename: "Rename Files"
            }
        }
        /// user-operation.template.*.subtitle
        var subtitle: String {
            switch self {
            case .zip: "Parameters: Destination folder"
            case .move, .copy: "Parameter: Destination folder"
            case .imageResize: "Parameters: Dimension, output & destination"
            case .imageCompress: "Parameters: Quality, output & destination"
            case .imageConvert: "Parameters: Format, quality, output & destination"
            case .imageToPDF: "Parameters: Output & destination"
            case .imageOCR: "Parameters: Text destination"
            case .imageStitch: "Parameters: Destination"
            case .openWith: "Parameters: Application"
            case .rename: "Parameters: Format"
            }
        }
    }

    var id = UUID()
    var name: String
    var template: Template
    var config: OpConfig
    /// general.show-directly-in-shelf-menu
    var showInMenu = false

    var instantID: String { "custom:\(id.uuidString)" }

    /// operation.displayable-properties.*: one line saying what it does.
    var summary: String {
        let c = config
        let folder = c.destination.map { FileManager.default.displayName(atPath: $0.path) }
        var parts: [String] = []
        switch template {
        case .zip: parts.append(c.filename.isEmpty ? "Create ZIP archive" : "Create ZIP archive named '\(c.filename)'")
        case .move: parts.append("Move to '\(folder ?? "—")'")
        case .copy: parts.append("Copy to '\(folder ?? "—")'")
        case .imageResize:
            parts.append(c.resizeByPercent ? "Resize images to \(Int(c.percentW))% width, \(Int(c.percentH))% height"
                                           : "Resize images to max. \(Int(c.maxW))px width, \(Int(c.maxH))px height")
        case .imageCompress: parts.append("Compress images at \(Self.qualityName(c.quality)) quality level")
        case .imageConvert: parts.append("Convert images to \(c.format.title) at \(Int(c.quality * 100))% quality level")
        case .imageToPDF: parts.append("Convert images to PDF")
        case .imageOCR: parts.append(c.ocrToClipboard ? "Extract text from image to clipboard" : "Extract text from image to text file")
        case .imageStitch: parts.append("Stitch images")
        case .openWith: parts.append("Open with '\(c.app.map { FileManager.default.displayName(atPath: $0.path) } ?? "—")'")
        case .rename: parts.append(c.renameReplace ? "Rename files by replacing \(c.find) with \(c.replace)" : "Rename files with custom format \(c.template)")
        }
        if [.zip, .imageResize, .imageCompress, .imageConvert, .imageToPDF, .imageStitch].contains(template), let folder {
            parts.append("Save to '\(folder)'")
        }
        return parts.joined(separator: " · ")
    }

    static func qualityName(_ q: Double) -> String { q >= 0.75 ? "high" : q >= 0.5 ? "medium" : "low" }

    func applies(_ items: [ShelfItem]) -> Bool { template.op.applies(items) || (template == .rename && FileOp.files(items)) }

    func run(_ items: [ShelfItem], shelf: Shelf?, completion: ((Bool) -> Void)? = nil) {
        Prefs.noteRecentAction(instantID)
        var op = template.op
        if template == .rename && items.count == 1 { op = FileOp.find("file_op_batchRename")! }
        Operations.run(op, items: items, config: config, shelf: shelf, completion: completion)
    }
}

enum CustomActions {
    private static let key = "CustomActions"
    static var all: [CustomAction] {
        get {
            guard let d = UserDefaults.standard.data(forKey: key),
                  let a = try? JSONDecoder().decode([CustomAction].self, from: d) else { return [] }
            return a
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: key) }
    }
    static func find(_ id: String) -> CustomAction? {
        let raw = id.hasPrefix("custom:") ? String(id.dropFirst(7)) : id
        return all.first { $0.id.uuidString == raw }
    }
    static func save(_ a: CustomAction) {
        var list = all
        if let i = list.firstIndex(where: { $0.id == a.id }) { list[i] = a } else { list.append(a) }
        all = list
    }
    static func delete(_ a: CustomAction) {
        all = all.filter { $0.id != a.id }
        InstantActions.ids = InstantActions.ids.filter { $0 != a.instantID }
    }
    static func defaults(for t: CustomAction.Template) -> OpConfig {
        var c = OpConfig()
        c.reveal = .finder
        if t == .imageCompress { c.quality = 0.6 }
        if t == .imageConvert { c.quality = 1 }
        return c
    }
}

// MARK: - Settings pane

struct CustomActionsPane: View {
    @State private var actions = CustomActions.all
    @State private var editing: CustomAction?

    var body: some View {
        PaneHeader(title: "Custom Actions", subtitle: "Create actions with predefined parameters for frequent tasks. Custom actions work alongside built-in ones.")
        Card {
            if actions.isEmpty {
                Text("No Custom Actions").font(.system(size: 13)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
            }
            ForEach(Array(actions.enumerated()), id: \.element.id) { i, a in
                if i > 0 { Hairline() }
                Button { editing = a } label: {
                    HStack(spacing: 12) {
                        Image(nsImage: InstantActions.tile(a.template.op.symbol)).resizable().frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.name)
                            Text(a.summary).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .contextMenu {
                    Button("Rename") { editing = a }
                    Button(L.delete, role: .destructive) { CustomActions.delete(a); actions = CustomActions.all }
                }
            }
        }
        HStack {
            Spacer()
            // The "+ ⌄" button: + adds from the first template, ⌄ lists them all.
            Menu {
                Section("Create Custom Action") {
                    ForEach(CustomAction.Template.allCases) { t in
                        Button { create(t) } label: { Text(t.name) + Text("  \(t.subtitle)").foregroundColor(.secondary) }
                    }
                }
            } label: { Image(systemName: "plus") } primaryAction: { create(.zip) }
            .menuStyle(.borderedButton)
            .fixedSize()
        }
        .sheet(item: $editing, onDismiss: { actions = CustomActions.all }) { CustomActionEditor(action: $0) }
    }

    private func create(_ t: CustomAction.Template) {
        editing = CustomAction(name: t.name, template: t, config: CustomActions.defaults(for: t))
    }
}

struct CustomActionEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var action: CustomAction
    @State private var error: String?

    private var c: Binding<OpConfig> { $action.config }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(action.template.name).font(.title2.bold())
            Form {
                Section {
                    TextField("Display name", text: $action.name, prompt: Text("Untitled Action"))
                    Toggle("Show directly in shelf action menu", isOn: $action.showInMenu)
                }
                Section("Parameters") { parameters }
                Section { Text(action.summary).font(.caption).foregroundStyle(.secondary) }
            }
            .formStyle(.grouped)
            .frame(height: 380)
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                if CustomActions.find(action.id.uuidString) != nil {
                    Button(L.delete, role: .destructive) { CustomActions.delete(action); dismiss() }
                }
                Spacer()
                Button(L.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L.save, action: save).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    @ViewBuilder private var parameters: some View {
        switch action.template {
        case .zip:
            TextField("Filename", text: c.filename, prompt: Text("Archive"))
            folderRow("Save in", required: false)
            revealPicker
        case .move, .copy:
            folderRow("Destination", required: true)
        case .imageResize:
            Picker("Dimension", selection: c.resizeByPercent) {
                Text("Custom (percent)").tag(true)
                Text("Custom (pixels)").tag(false)
            }
            if action.config.resizeByPercent {
                TextField("Width (in %)", value: c.percentW, format: .number)
                TextField("Height (in %)", value: c.percentH, format: .number)
            } else {
                TextField("Max. width (in px)", value: c.maxW, format: .number)
                TextField("Max. height (in px)", value: c.maxH, format: .number)
            }
            Toggle("Create copy", isOn: c.createCopy)
            folderRow("Save in", required: false)
            revealPicker
        case .imageCompress:
            Picker("Image quality", selection: c.quality) {
                Text("High Quality").tag(0.8)
                Text("Medium Quality").tag(0.6)
                Text("Low Quality").tag(0.4)
            }
            Toggle("Create copy", isOn: c.createCopy)
            folderRow("Save in", required: false)
            revealPicker
        case .imageConvert:
            Picker("Target format", selection: c.format) { ForEach(ImageFormat.allCases) { Text($0.title).tag($0) } }
            Slider(value: c.quality, in: 0...1) { Text("Image quality \(Int(action.config.quality * 100))%") }
            folderRow("Save in", required: false)
            revealPicker
        case .imageToPDF, .imageStitch:
            folderRow("Save in", required: false)
            revealPicker
        case .imageOCR:
            Picker("Output", selection: c.ocrToClipboard) {
                Text("Clipboard").tag(true)
                Text("Text File").tag(false)
            }
            if !action.config.ocrToClipboard { folderRow("Save in", required: false) }
        case .openWith:
            LabeledContent("Application") {
                Button(action.config.app.map { FileManager.default.displayName(atPath: $0.path) } ?? "Choose Application...") {
                    let p = NSOpenPanel()
                    p.directoryURL = URL(fileURLWithPath: "/Applications")
                    p.allowedContentTypes = [.application]
                    if p.runModal() == .OK { action.config.app = p.url }
                }
            }
        case .rename:
            Picker("Rename option", selection: c.renameReplace) {
                Text("Replace Text").tag(true)
                Text("Custom Format").tag(false)
            }
            if action.config.renameReplace {
                TextField("Find", text: c.find)
                TextField("Replace with", text: c.replace)
                Toggle("Case sensitive", isOn: c.caseSensitive)
            } else {
                TextField("Format", text: c.template, prompt: Text("new_#counter"))
                TextField("Counter start value", value: c.counterStart, format: .number)
                Text("Available variables: #counter, #date & #original").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var revealPicker: some View {
        Picker("Show output in", selection: c.reveal) { ForEach(RevealAction.allCases) { Text($0.title).tag($0) } }
    }

    private func folderRow(_ label: String, required: Bool) -> some View {
        LabeledContent(label) {
            Button(action.config.destination.map { FileManager.default.displayName(atPath: $0.path) }
                   ?? (required ? L.selectFolder : Operations.defaultOutput(action.template.opID).lastPathComponent)) {
                let p = NSOpenPanel()
                p.canChooseDirectories = true
                p.canChooseFiles = false
                p.canCreateDirectories = true
                p.prompt = L.selectFolder
                if p.runModal() == .OK { action.config.destination = p.url }
            }
        }
    }

    private func save() {
        if action.name.trimmingCharacters(in: .whitespaces).isEmpty { action.name = "Untitled Action" }
        switch action.template {
        case .move, .copy where action.config.destination == nil:
            error = "No destination selected. Please select a destination and try again."
            return
        case .openWith where action.config.app == nil:
            error = "No application has been specified. Update the configuration and try again."
            return
        case .rename:
            if action.config.renameReplace ? action.config.find.isEmpty : action.config.template.isEmpty {
                error = "Field cannot be empty"
                return
            }
        default: break
        }
        CustomActions.save(action)
        dismiss()
    }
}
