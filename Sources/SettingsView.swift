import SwiftUI
import AppKit
import ServiceManagement

struct IgnoredAppsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var apps: [String] = Prefs.ignoredApps
    @State private var selection: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.ignoredApplications).font(.headline)
            Text(L.ignoredApplicationsDescription).foregroundStyle(.secondary)
            List(selection: $selection) {
                ForEach(apps, id: \.self) { id in
                    HStack {
                        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: u.path)).resizable().frame(width: 18, height: 18)
                            Text(FileManager.default.displayName(atPath: u.path))
                        } else {
                            Text(id)
                        }
                    }
                    .tag(id)
                }
            }
            .frame(height: 200)
            HStack {
                Button { add() } label: { Image(systemName: "plus") }
                Button { if let s = selection { apps.removeAll { $0 == s }; save() } } label: { Image(systemName: "minus") }
                    .disabled(selection == nil)
                Spacer()
                Button(L.done) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
    }

    private func add() {
        let p = NSOpenPanel()
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.allowedContentTypes = [.application]
        p.allowsMultipleSelection = true
        if p.runModal() == .OK {
            for u in p.urls { if let id = Bundle(url: u)?.bundleIdentifier, !apps.contains(id) { apps.append(id) } }
            save()
        }
    }
    private func save() { UserDefaults.standard.set(apps, forKey: PK.ignoredApps) }
}

struct AppDataSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var sizes: [URL: Int64] = [:]

    private var folders: [(String, String, URL)] {
        [(L.tempFolderName, L.tempFolderDescription, Dirs.temporary),
         (L.outputFolderName, L.outputFolderDescription, Dirs.output)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L.applicationData).font(.headline)
            Text(L.applicationDataDescription).foregroundStyle(.secondary)
            ForEach(folders, id: \.2) { name, desc, url in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(name).fontWeight(.medium)
                        Spacer()
                        Text(sizes[url].map { byteFormatter.string(fromByteCount: $0) } ?? L.calculating).foregroundStyle(.secondary)
                        Button { NSWorkspace.shared.activateFileViewerSelecting([url]) } label: { Image(systemName: "magnifyingglass") }
                            .help(L.revealTip)
                        Button(L.clearFolder) { clear(url) }
                    }
                    Text(desc).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            HStack { Spacer(); Button(L.done) { dismiss() }.keyboardShortcut(.defaultAction) }
        }
        .padding(20)
        .frame(width: 460)
        .onAppear(perform: measure)
    }

    private func measure() {
        for (_, _, u) in folders {
            DispatchQueue.global().async {
                let s = ShelfItem.diskSize(u)
                DispatchQueue.main.async { sizes[u] = s }
            }
        }
    }

    private func clear(_ u: URL) {
        if u == Dirs.temporary {
            let tmp = Dirs.temporary.path
            let affected = ShelfManager.shared.recent.contains { $0.items.contains { $0.path?.hasPrefix(tmp) ?? false } }
            if affected {
                let a = NSAlert()
                a.messageText = L.purgeTitle
                a.informativeText = L.purgeBody
                a.addButton(withTitle: L.clearFolder)
                a.addButton(withTitle: L.cancel)
                guard a.runModal() == .alertFirstButtonReturn else { return }
                ShelfManager.shared.forgetTemporaryItems()
            }
        }
        for f in (try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? [] {
            try? FileManager.default.removeItem(at: f)
        }
        sizes[u] = nil
        measure()
    }
}

struct FavoritesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var picked: [String] = Prefs.favoriteActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L.favoriteActionsTitle).font(.headline)
            Text(L.favoriteActionsDescription).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            List {
                ForEach(OpCategory.allCases, id: \.self) { cat in
                    Section(cat.title) {
                        ForEach(FileOp.all.filter { $0.category == cat }) { op in
                            // menu-settings.element.*: each action sits in the main menu (up to 5) or the submenu.
                            HStack {
                                Label(op.title, systemImage: op.symbol)
                                Spacer()
                                Picker("", selection: Binding(get: { picked.contains(op.id) }, set: { main in
                                    if main { if picked.count < 5 && !picked.contains(op.id) { picked.append(op.id) } }
                                    else { picked.removeAll { $0 == op.id } }
                                })) {
                                    Text("Show in Main Menu").tag(true)
                                    Text("Show in Submenu").tag(false)
                                }
                                .labelsHidden().fixedSize()
                                .disabled(!picked.contains(op.id) && picked.count >= 5)
                            }
                        }
                    }
                }
            }
            .frame(height: 320)
            HStack {
                Button(L.restoreDefaults) { picked = ["file_op_copy", "file_op_move"] }
                Spacer()
                Button(L.cancel) { dismiss() }
                Button(L.save) {
                    UserDefaults.standard.set(picked, forKey: PK.favoriteActions)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

// MARK: - Keyboard shortcuts

struct ShortcutsPane: View {
    @ObservedObject private var keys = Keys.shared
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Text(L.shortcutsDescription).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.paneShortcuts)
                    Text(L.shortcutsSubtitle).font(.callout).foregroundStyle(.secondary).fontWeight(.regular)
                }
            }
            Section(L.globalShortcuts) {
                ForEach(KeyAction.allCases.filter(\.isGlobal)) { row($0) }
            }
            Section {
                ForEach(KeyAction.allCases.filter { !$0.isGlobal }) { row($0) }
            } header: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.shelfShortcuts)
                    Text(L.shelfShortcutsDescription).font(.callout).foregroundStyle(.secondary).fontWeight(.regular)
                }
            }
            HStack { Spacer(); Button(L.restoreDefaults) { keys.restoreDefaults() } }
        }
        .formStyle(.grouped)
        .frame(height: 620)
        .alert(L.cannotAssign, isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button(L.ok) { error = nil }
        } message: { Text(error ?? "") }
    }

    private func row(_ a: KeyAction) -> some View {
        HStack {
            Toggle(isOn: Binding(get: { keys.enabled(a) }, set: { on in
                if on, let other = keys.conflict(keys.combo(a), except: a) {
                    error = L.shortcutInUse(other.title)
                    return
                }
                keys.setEnabled(on, for: a)
            })) { Text(a.title) }
            .toggleStyle(.checkbox)
            Spacer()
            ShortcutRecorder(action: a).frame(width: 120, height: 22)
        }
    }
}
