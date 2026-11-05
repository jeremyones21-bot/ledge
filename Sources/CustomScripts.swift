import SwiftUI
import AppKit

struct CustomScript: Identifiable, Equatable {
    enum Output: String, Codable, CaseIterable { case clipboard, ignore }
    let url: URL
    var id: String { url.lastPathComponent }
    var instantID: String { "script:\(id)" }

    private var key: String { "Script.\(id)" }
    var name: String {
        get { UserDefaults.standard.string(forKey: key + ".name") ?? url.deletingPathExtension().lastPathComponent }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key + ".name") }
    }
    var output: Output {
        get { Output(rawValue: UserDefaults.standard.string(forKey: key + ".output") ?? "") ?? .ignore }
        nonmutating set { UserDefaults.standard.set(newValue.rawValue, forKey: key + ".output") }
    }
    /// application-script-edit.close-shelf-button (on by default).
    var closeShelf: Bool {
        get { UserDefaults.standard.object(forKey: key + ".close") as? Bool ?? true }
        nonmutating set { UserDefaults.standard.set(newValue, forKey: key + ".close") }
    }
    var isWorkflow: Bool { url.pathExtension == "workflow" }
    var isAccessible: Bool { FileManager.default.isReadableFile(atPath: url.path) }
    var logURL: URL { Dirs.ensure(Dirs.support.appendingPathComponent("Log Files", isDirectory: true)).appendingPathComponent("\(id).log") }

    /// Runs the script; returns (success, stdout).
    func run(_ files: [URL]) async -> (Bool, String) {
        guard isAccessible else { return (false, "Provided script was not accessible") }
        let p = Process()
        if isWorkflow {
            p.executableURL = URL(fileURLWithPath: "/usr/bin/automator")
            p.arguments = ["-i", files.map(\.path).joined(separator: "\n"), url.path]
        } else {
            // Make sure it can run (an imported script may have lost its executable bit).
            if !FileManager.default.isExecutableFile(atPath: url.path) {
                try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            }
            p.executableURL = url
            p.arguments = files.map(\.path)
        }
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { log("Failed to start: \(error.localizedDescription)"); return (false, error.localizedDescription) }
        let o = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let e = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        log("[\(Date())] \(files.count) file(s), exit \(p.terminationStatus)\n\(o)\(e.isEmpty ? "" : "stderr:\n\(e)")")
        return (p.terminationStatus == 0, o.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func log(_ s: String) {
        let line = Data((s + "\n").utf8)
        if let h = try? FileHandle(forWritingTo: logURL) { h.seekToEndOfFile(); h.write(line); try? h.close() }
        else { try? line.write(to: logURL) }
    }

    /// Runs from a shelf: output to the clipboard if set, close the shelf if set.
    func perform(_ items: [ShelfItem], shelf: Shelf?) {
        let files = items.compactMap(\.url)
        Prefs.noteRecentAction(instantID)
        shelf?.busy = "\(name)..."
        Task {
            let (ok, output) = await run(files)
            await MainActor.run {
                shelf?.busy = nil
                guard ok else {
                    shelf?.flash("Failed to execute script")
                    return
                }
                if self.output == .clipboard, !output.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(output, forType: .string)
                    shelf?.flash("Content has been copied to your clipboard")
                }
                if closeShelf, let shelf, let w = ShelfManager.shared.windows.first(where: { $0.shelf === shelf }), !shelf.pinned {
                    ShelfManager.shared.close(w)
                }
            }
        }
    }
}

enum CustomScripts {
    static var folder: URL {
        let u = FileManager.default.urls(for: .applicationScriptsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Scripts/com.jeremyjones.ledge")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    static var all: [CustomScript] {
        ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map(CustomScript.init)
    }
    static func find(_ id: String) -> CustomScript? {
        let raw = id.hasPrefix("script:") ? String(id.dropFirst(7)) : id
        return all.first { $0.id == raw }
    }
    /// application-script-introduction.import-button
    static func importScript() -> String? {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = false
        p.canChooseFiles = true
        p.treatsFilePackagesAsDirectories = false
        guard p.runModal() == .OK, let u = p.url else { return nil }
        let dest = Dirs.unique(u.lastPathComponent, in: folder)
        do { try FileManager.default.copyItem(at: u, to: dest) } catch {
            return "The selected file could not be loaded. Make sure the file is a script and that it's accessible."
        }
        return nil
    }
}

extension Dirs {
    @discardableResult static func ensure(_ u: URL) -> URL {
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
}

// MARK: - Settings

/// settings-item.custom-actions: "Manage UNIX or Automator scripts to perform actions on the files in the shelf."
struct CustomScriptsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var scripts = CustomScripts.all
    @State private var editing: CustomScript?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Custom Scripts").font(.title2.bold())
            Text("Add your own UNIX or Automator scripts to perform actions on the files in the shelf.\n\nThese actions will appear alongside other file actions.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("How does it work? Each script gets the shelf's file paths as arguments (Automator workflows receive them as input). With \"Copy to Clipboard\", whatever the script prints is copied.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List {
                if scripts.isEmpty { Text("No scripts yet").foregroundStyle(.secondary) }
                ForEach(scripts) { s in
                    HStack {
                        Image(systemName: s.isWorkflow ? "gearshape.2" : "terminal")
                        VStack(alignment: .leading) {
                            Text(s.name)
                            if !s.isAccessible {
                                Text("\(L.app) cannot load the file. It may have been deleted or renamed.").font(.caption).foregroundStyle(.red)
                            } else {
                                Text(s.id).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Edit") { editing = s }
                    }
                }
            }
            .frame(height: 200)
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                Button("Import Script") { error = CustomScripts.importScript(); scripts = CustomScripts.all }
                Button("Reveal Scripts Directory") { NSWorkspace.shared.activateFileViewerSelecting([CustomScripts.folder]) }
                Spacer()
                Button(L.done) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in scripts = CustomScripts.all }
        .sheet(item: $editing, onDismiss: { scripts = CustomScripts.all }) { ScriptEditor(script: $0) }
    }
}

struct ScriptEditor: View {
    @Environment(\.dismiss) private var dismiss
    let script: CustomScript
    @State private var name = ""
    @State private var output: CustomScript.Output = .ignore
    @State private var close = true
    @State private var testState: String?
    @State private var lastInput: [URL] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(script.id).font(.headline)
            Form {
                TextField("Name", text: $name)
                Picker("Script output", selection: $output) {
                    Text("Copy to Clipboard").tag(CustomScript.Output.clipboard)
                    Text("Ignore").tag(CustomScript.Output.ignore)
                }
                Toggle("Close Shelf", isOn: $close)
                Text("Uncheck if you prefer to leave the shelf open when the script has been executed.").font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .frame(height: 200)
            if let testState { Text(testState).font(.caption).foregroundStyle(.secondary) }
            HStack {
                Menu("Run Test...") {
                    Button("Select input files...") { pickAndTest() }
                    Button("Use previous input files") { test(lastInput) }.disabled(lastInput.isEmpty)
                }
                .fixedSize()
                Button("Reveal Logs") { NSWorkspace.shared.activateFileViewerSelecting([script.logURL]) }
                Spacer()
                Button(L.done) {
                    script.name = name
                    script.output = output
                    script.closeShelf = close
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear { name = script.name; output = script.output; close = script.closeShelf }
    }

    private func pickAndTest() {
        let p = NSOpenPanel()
        p.allowsMultipleSelection = true
        p.canChooseDirectories = true
        p.message = "Select the files you want to use as input for the script"
        if p.runModal() == .OK { lastInput = p.urls; test(p.urls) }
    }

    private func test(_ files: [URL]) {
        testState = "Executing script..."
        Task {
            let (ok, out) = await script.run(files)
            await MainActor.run {
                testState = ok ? "Successfully executed script" + (out.isEmpty ? "" : ": \(out.prefix(200))") : "Failed to execute script"
            }
        }
    }
}
