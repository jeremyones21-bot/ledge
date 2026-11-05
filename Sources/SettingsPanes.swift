import SwiftUI
import AppKit
import ServiceManagement

enum SettingsPane: String, CaseIterable, Identifiable {
    case activation, interaction, general, cloud, customActions, instantActions, folders, about
    var id: String { rawValue }

    var title: String {
        switch self {
        case .activation: "Shelf Activation"
        case .interaction: "Shelf Interaction"
        case .general: "General"
        case .cloud: "Cloud Sharing"
        case .customActions: "Custom Actions"
        case .instantActions: "Instant Actions"
        case .folders: "Folder Monitoring"
        case .about: "About \(L.app)"
        }
    }
    var symbol: String {
        switch self {
        case .activation: "cursorarrow.motionlines"
        case .interaction: "rectangle.split.2x1"
        case .general: "gearshape"
        case .cloud: "cloud.fill"
        case .customActions: "person.fill"
        case .instantActions: "bolt.fill"
        case .folders: "arrow.triangle.2.circlepath"
        case .about: "info"
        }
    }
    var tint: Color {
        switch self {
        case .activation: .green
        case .interaction: .purple
        case .general: .gray
        case .cloud: .blue
        case .customActions: .orange
        case .instantActions: .pink
        case .folders: .indigo
        case .about: .teal
        }
    }
    static let groups: [[SettingsPane]] = [[.activation, .interaction, .general],
                                           [.cloud, .customActions, .instantActions, .folders],
                                           [.about]]
}

struct SettingsView: View {
    @State private var pane: SettingsPane = .activation

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView {
                VStack(spacing: 18) {
                    switch pane {
                    case .activation: ActivationPane()
                    case .interaction: InteractionPane()
                    case .general: GeneralPane()
                    case .cloud: CloudPane()
                    case .customActions: CustomActionsPane()
                    case .instantActions: InstantActionsPane()
                    case .folders: FoldersPane()
                    case .about: AboutPane()
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 34)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity)
        }
        .frame(width: 720, height: 600)
        .onReceive(NotificationCenter.default.publisher(for: .init("LedgeSettingsPane"))) { n in
            if let raw = n.object as? String, let p = SettingsPane(rawValue: raw) { pane = p }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 44)
            ForEach(Array(SettingsPane.groups.enumerated()), id: \.offset) { gi, group in
                if gi > 0 { Color.clear.frame(height: 16) }
                ForEach(group) { p in
                    Button { pane = p } label: {
                        HStack(spacing: 10) {
                            Image(systemName: p.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .background(p.tint.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Text(p.title).font(.system(size: 14))
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 6)
                        .background(pane == p ? Color.primary.opacity(0.1) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            Spacer()
            VStack(spacing: 6) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 44, height: 44)
                HStack(spacing: 4) {
                    Text(L.app)
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "").foregroundStyle(.secondary)
                }
                .font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .padding(.bottom, 22)
        }
        .padding(.horizontal, 12)
        .frame(width: 210)
        .background(.regularMaterial)
    }
}

// MARK: - Building blocks

struct PaneHeader: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 24, weight: .bold))
            if let subtitle {
                Text(subtitle).font(.system(size: 13)).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 420)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.bottom, 6)
    }
}

/// A rounded card; its rows are separated by hairlines.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, 14)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct Hairline: View {
    var body: some View { Divider().padding(.leading, 30) }
}

/// Icon, title, optional subtitle, optional (i) help, control on the right.
struct SettingRow<Control: View>: View {
    var symbol: String? = nil
    let title: String
    var subtitle: String? = nil
    var help: String? = nil
    @ViewBuilder var control: Control
    @State private var showHelp = false

    var body: some View {
        HStack(alignment: subtitle == nil ? .center : .top, spacing: 10) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(.secondary)
                    .frame(width: 20).padding(.top, subtitle == nil ? 0 : 2)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13))
                if let subtitle {
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
            if let help {
                Button { showHelp.toggle() } label: { Image(systemName: "info.circle").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showHelp) {
                        Text(help).font(.system(size: 12)).padding(14).frame(width: 300).fixedSize(horizontal: false, vertical: true)
                    }
            }
        }
        .padding(.vertical, 11)
    }
}

/// A row holding only a right-aligned popup, under the switch it belongs to.
struct PopupRow<V: Hashable, Content: View>: View {
    @Binding var selection: V
    @ViewBuilder var options: Content
    var body: some View {
        HStack {
            Spacer()
            Picker("", selection: $selection) { options }.labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
        }
        .padding(.vertical, 9)
    }
}

struct SettingSwitch: View {
    @Binding var on: Bool
    var body: some View { Toggle("", isOn: $on).labelsHidden().toggleStyle(.switch) }
}

/// Shown in panes for features that arrive in a later version, in place of dead controls.
struct ComingLater: View {
    var body: some View {
        Text("Coming in a later version of \(L.app).").font(.system(size: 12)).foregroundStyle(.tertiary)
    }
}

private func menuPicker<V: Hashable, C: View>(_ sel: Binding<V>, @ViewBuilder _ c: () -> C) -> some View {
    Picker("", selection: sel) { c() }.labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
}

// MARK: - Shelf Activation

struct ActivationPane: View {
    @AppStorage(PK.shakeEnabled) private var shake = true
    @AppStorage(PK.shakeSensitivity) private var sensitivity = 0
    @AppStorage(PK.modifierEnabled) private var modifier = false
    @AppStorage(PK.modifierKey) private var modifierKey = TriggerModifier.shift.rawValue
    @AppStorage(PK.notchEnabled) private var notch = true
    @AppStorage(PK.notchHighlight) private var notchHighlight = 0
    @AppStorage(PK.shelfLocation) private var location = ShelfLocation.cursor.rawValue
    @AppStorage(PK.inbound) private var inbound = InboundBehavior.newShelf.rawValue
    @State private var showIgnored = false
    @State private var showShortcuts = false

    var body: some View {
        PaneHeader(title: L.activationTitle, subtitle: L.activationDescription)
        Card {
            SettingRow(symbol: "cursorarrow.motionlines", title: L.shakeTitle, subtitle: L.shakeSubtitle) { SettingSwitch(on: $shake) }
            Hairline()
            PopupRow(selection: $sensitivity) { ForEach(ShakeSensitivity.allCases) { Text($0.title).tag($0.rawValue) } }
                .disabled(!shake)
        }
        Card {
            SettingRow(symbol: "shift", title: L.modifierTitle, subtitle: L.modifierSubtitle) { SettingSwitch(on: $modifier) }
            Hairline()
            PopupRow(selection: $modifierKey) { ForEach(TriggerModifier.allCases) { Text($0.title).tag($0.rawValue) } }
                .disabled(!modifier)
        }
        Card {
            SettingRow(symbol: "keyboard", title: L.paneShortcuts) { Button("Edit...") { showShortcuts = true } }
        }
        Card {
            SettingRow(symbol: "macbook", title: L.notchTitle, subtitle: L.notchSubtitle) { SettingSwitch(on: $notch) }
            Hairline()
            PopupRow(selection: $notchHighlight) { ForEach(NotchHighlight.allCases) { Text($0.title).tag($0.rawValue) } }
                .disabled(!notch)
        }
        Card {
            SettingRow(symbol: "macwindow", title: L.shelfLocationTitle, subtitle: L.shelfLocationSubtitle) {
                menuPicker($location) { ForEach(ShelfLocation.allCases) { Text($0.title).tag($0.rawValue) } }
            }
            Hairline()
            SettingRow(symbol: "doc.badge.plus", title: L.inboundTitle, subtitle: L.inboundDescription, help: L.inboundHelp) {
                menuPicker($inbound) { ForEach(InboundBehavior.allCases) { Text($0.title).tag($0.rawValue) } }
            }
            Hairline()
            SettingRow(symbol: "app.badge.checkmark", title: L.ignoredApplications) { Button("Edit...") { showIgnored = true } }
        }
        .sheet(isPresented: $showIgnored) { IgnoredAppsSheet() }
        .sheet(isPresented: $showShortcuts) { KeyboardShortcutsSheet() }
    }
}

struct KeyboardShortcutsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: 0) {
            ShortcutsPane().frame(height: 520)
            HStack { Spacer(); Button(L.done) { dismiss() }.keyboardShortcut(.defaultAction) }.padding(14)
        }
        .frame(width: 560)
    }
}

// MARK: - Shelf Interaction

struct InteractionPane: View {
    @AppStorage(PK.doubleClick) private var doubleClick = 0
    @AppStorage(PK.doubleClickEdge) private var edge = 0
    @AppStorage(PK.outboundDrag) private var outbound = OutboundDrag.automatic.rawValue
    @AppStorage(PK.alwaysCopy) private var alwaysCopy = false
    @AppStorage(PK.plainText) private var plainText = false
    @AppStorage(PK.retract) private var retract = false
    @AppStorage(PK.snap) private var snap = true
    @AppStorage(PK.colorLabels) private var colorLabels = false
    @AppStorage(PK.autoCloseDetail) private var autoClose = false
    @AppStorage(PK.takesFocus) private var takesFocus = false
    @AppStorage(PK.restrictSpace) private var restrictSpace = false
    @State private var showFavorites = false
    @State private var showScripts = false

    var body: some View {
        PaneHeader(title: L.paneInteraction)
        Card {
            SettingRow(symbol: "cursorarrow.click.2", title: L.doubleClickFiles) {
                menuPicker($doubleClick) { ForEach(DoubleClickAction.allCases) { Text($0.title).tag($0.rawValue) } }
            }
            Hairline()
            SettingRow(symbol: "rectangle.lefthalf.inset.filled", title: L.doubleClickEdge) {
                menuPicker($edge) { ForEach(EdgeDoubleClick.allCases) { Text($0.title).tag($0.rawValue) } }
            }
        }
        Card {
            SettingRow(symbol: "arrow.up.right.square", title: L.closeOnDragOut, help: L.closeOnDragOutHelp) {
                menuPicker($outbound) { ForEach(OutboundDrag.allCases) { Text($0.title).tag($0.rawValue) } }
            }
            Hairline()
            SettingRow(symbol: "doc.on.doc", title: L.alwaysCopy, help: L.alwaysCopyHelp) { SettingSwitch(on: $alwaysCopy) }
            Hairline()
            SettingRow(symbol: "textformat", title: L.plainText, help: L.plainTextHelp) { SettingSwitch(on: $plainText) }
        }
        Card {
            SettingRow(symbol: "arrow.left.to.line", title: L.retract, help: L.retractHelp) { SettingSwitch(on: $retract) }
            Hairline()
            SettingRow(symbol: "square.grid.3x3.square", title: L.snap, help: L.snapHelp) { SettingSwitch(on: $snap) }
            Hairline()
            SettingRow(symbol: "paintpalette", title: L.colorLabels, help: L.colorLabelsHelp) { SettingSwitch(on: $colorLabels) }
            Hairline()
            SettingRow(symbol: "rectangle.portrait.and.arrow.right", title: L.autoCloseDetail, help: L.autoCloseDetailHelp) { SettingSwitch(on: $autoClose) }
            Hairline()
            SettingRow(symbol: "scope", title: L.takesFocus, help: L.takesFocusHelp) { SettingSwitch(on: $takesFocus) }
            Hairline()
            SettingRow(symbol: "rectangle.3.group", title: L.restrictSpace, help: L.restrictSpaceHelp) { SettingSwitch(on: $restrictSpace) }
        }
        if ShelfNames.isSupported {
            Card {
                SettingRow(symbol: "apple.intelligence", title: "Intelligent Shelf Names",
                           subtitle: "\(L.app) uses on-device intelligence only when files are added to a shelf, giving it a more descriptive name if the files clearly belong together. Otherwise, it keeps the standard name, such as \"4 Images.\"") {
                    SettingSwitch(on: Binding(get: { ShelfNames.enabled }, set: { ShelfNames.enabled = $0 }))
                }
            }
        }
        Card {
            SettingRow(symbol: "terminal", title: "Custom scripts", subtitle: "Manage UNIX or Automator scripts to perform actions on the files in the shelf.") {
                Button(L.manage) { showScripts = true }
            }
            Hairline()
            SettingRow(symbol: "list.bullet.rectangle", title: "Customize action menu", subtitle: "Show actions in the main menu or group in a submenu.") {
                Button(L.manage) { showFavorites = true }
            }
        }
        .sheet(isPresented: $showFavorites) { FavoritesSheet() }
        .sheet(isPresented: $showScripts) { CustomScriptsSheet() }
    }
}

// MARK: - General

struct GeneralPane: View {
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginNote: String?
    @AppStorage(PK.showMenuBar) private var showMenuBar = true
    @AppStorage(PK.menuBarIcon) private var menuBarIcon = MenuBarIcon.traditional.rawValue
    @AppStorage(PK.showInDock) private var showInDock = false
    @State private var showData = false
    @State private var showScreenshots = false
    @State private var confirmDock = false

    var body: some View {
        PaneHeader(title: L.paneGeneral)
        Card {
            SettingRow(symbol: "menubar.rectangle", title: L.showInMenuBar) { SettingSwitch(on: $showMenuBar) }
            Hairline()
            SettingRow(symbol: "tray", title: L.menuBarIcon) {
                menuPicker($menuBarIcon) {
                    ForEach(MenuBarIcon.allCases) { i in Label { Text(i.title) } icon: { Image(nsImage: i.image) }.tag(i.rawValue) }
                }
            }
            .disabled(!showMenuBar)
        }
        Card {
            SettingRow(symbol: "person.crop.circle", title: L.launchAtLogin, subtitle: loginNote) {
                SettingSwitch(on: Binding(get: { launchAtLogin }, set: setLogin))
            }
            Hairline()
            SettingRow(symbol: "dock.rectangle", title: L.showInDock) {
                SettingSwitch(on: Binding(get: { showInDock }, set: { v in if v { confirmDock = true } else { showInDock = false } }))
            }
        }
        Card {
            SettingRow(symbol: "puzzlepiece.extension", title: "Third party extensions") {
                Button("Install Alfred Workflow") { AlfredWorkflow.install() }
            }
        }
        Card {
            SettingRow(symbol: "camera.viewfinder", title: "Screenshot shelf", subtitle: "Automatically display new screenshots in a shelf.") {
                if ScreenshotShelf.shared.isSetUp {
                    Button("Manage...") { showScreenshots = true }
                } else {
                    Button("Setup...") { ScreenshotSetup.present() }
                }
            }
        }
        Card {
            SettingRow(symbol: "internaldrive", title: L.applicationData, subtitle: L.applicationDataDescription) {
                Button(L.manage) { showData = true }
            }
        }
        .sheet(isPresented: $showData) { AppDataSheet() }
        .sheet(isPresented: $showScreenshots) { ScreenshotSettingsSheet() }
        .alert(L.dockConfirmButton, isPresented: $confirmDock) {
            Button(L.dockConfirmButton) { showInDock = true }
            Button(L.cancel, role: .cancel) {}
        } message: { Text(L.dockConfirmBody) }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginNote = SMAppService.mainApp.status == .requiresApproval ? L.launchAtLoginApproval : nil
        } catch {
            loginNote = L.launchAtLoginError + " " + L.launchAtLoginRecovery
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled || SMAppService.mainApp.status == .requiresApproval
    }
}

// MARK: - Instant Actions

struct InstantActionsPane: View {
    @State private var enabled = InstantActions.enabled
    @State private var ids = InstantActions.ids
    @State private var closeShelf = InstantActions.closeShelfAfterSuccess
    @State private var showPicker = false
    @State private var iconTick = 0

    var body: some View {
        PaneHeader(title: "Instant Actions",
                   subtitle: "Instant Actions appear below a new shelf when you drag files onto it. Drop files on an action to perform it.")
        Card {
            SettingRow(title: "Enable Instant Actions") {
                SettingSwitch(on: Binding(get: { enabled }, set: { enabled = $0; InstantActions.enabled = $0 }))
            }
        }
        Card {
            List {
                ForEach(ids, id: \.self) { id in
                    if let a = InstantActions.action(id).map(InstantActions.withIcon) {
                        HStack(spacing: 12) {
                            Image(nsImage: a.image).resizable().aspectRatio(contentMode: .fit).frame(width: 28, height: 28)
                            Text(a.title).font(.system(size: 13))
                            Spacer()
                            Menu {
                                Button("Change Icon...") {
                                    let p = NSOpenPanel()
                                    p.allowedContentTypes = [.image]
                                    if p.runModal() == .OK { InstantActions.setIcon(p.url, for: id); iconTick += 1 }
                                }
                                if InstantActions.icon(id) != nil {
                                    Button(L.restoreDefaults) { InstantActions.setIcon(nil, for: id); iconTick += 1 }
                                }
                                Divider()
                                Button(L.remove) { ids.removeAll { $0 == id }; save() }
                            } label: { Image(systemName: "ellipsis.circle") }
                            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                        .listRowSeparator(.visible)
                    }
                }
                .onMove { from, to in ids.move(fromOffsets: from, toOffset: to); save() }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .frame(height: CGFloat(max(1, ids.count)) * 52)
            .id(iconTick)
        }
        .disabled(!enabled)
        HStack {
            Button(L.restoreDefaults) { ids = InstantActions.defaultIDs; save() }
            Spacer()
            Button("Add New...") { showPicker = true }
        }
        .disabled(!enabled)
        Card {
            SettingRow(title: "After a successful action",
                       subtitle: "By default, the shelf closes after a successful action. It remains open if the action fails.") {
                Picker("", selection: Binding(get: { closeShelf }, set: { closeShelf = $0; InstantActions.closeShelfAfterSuccess = $0 })) {
                    Text("Close shelf").tag(true)
                    Text("Keep shelf open").tag(false)
                }
                .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
            }
        }
        .disabled(!enabled)
        .sheet(isPresented: $showPicker) {
            InstantActionPicker(existing: ids) { new in ids.append(new); save() }
        }
    }

    private func save() { InstantActions.ids = ids }
}

struct InstantActionPicker: View {
    @Environment(\.dismiss) private var dismiss
    let existing: [String]
    let add: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Add Instant Action").font(.headline)
            List {
                ForEach(InstantActions.catalog(), id: \.0) { title, actions in
                    Section(title) {
                        ForEach(actions) { a in
                            Button { add(a.id); dismiss() } label: {
                                HStack(spacing: 10) {
                                    Image(nsImage: a.image).resizable().aspectRatio(contentMode: .fit).frame(width: 22, height: 22)
                                    Text(a.title)
                                    Spacer()
                                    if existing.contains(a.id) { Image(systemName: "checkmark").foregroundStyle(.secondary) }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(existing.contains(a.id))
                        }
                    }
                }
            }
            .frame(height: 360)
            HStack { Spacer(); Button(L.cancel) { dismiss() }.keyboardShortcut(.cancelAction) }
        }
        .padding(20)
        .frame(width: 380)
    }
}


struct CloudPane: View {
    @State private var oauthSheet: CloudService?
    @State private var refresh = 0
    @State private var showS3 = false
    @State private var s3On = S3Config.load()?.isComplete ?? false
    @State private var history = UploadHistory.all
    @State private var showHistory = false

    var body: some View {
        PaneHeader(title: "Cloud Sharing", subtitle: "Manage and customize your cloud services to upload files and share public links.")
        Card {
            HStack(spacing: 12) {
                serviceLogo(.icloud)
                VStack(alignment: .leading, spacing: 2) {
                    Text("iCloud")
                    Text(ICloudLinks.isEnabled
                         ? "Automatically enabled because you are signed in to iCloud and iCloud Drive is turned on."
                         : "Disabled because you are either not signed in to iCloud or iCloud Drive is turned off in System Settings.")
                        .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: ICloudLinks.isEnabled ? "checkmark.circle.fill" : "xmark.circle")
                    .foregroundStyle(ICloudLinks.isEnabled ? .green : .secondary)
            }
            .padding(.vertical, 10)
            Hairline()
            Button { showS3 = true } label: {
                HStack(spacing: 12) {
                    serviceLogo(.s3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Amazon S3")
                        Text("Upload files to your S3-compatible storage and get a shareable link.")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if s3On { Text("Active").font(.system(size: 11)).foregroundStyle(.secondary) }
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        Card {
            ForEach(Array([CloudService.dropbox, .googleDrive, .oneDrive, .imgur].enumerated()), id: \.offset) { i, svc in
                if i > 0 { Hairline() }
                Button { oauthSheet = svc } label: {
                    HStack(spacing: 12) {
                        serviceLogo(svc)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(svc.title)
                            Text(OAuthService(svc)!.statusLine).font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .id(refresh)
        Card {
            SettingRow(symbol: "clock.arrow.circlepath", title: "Recent Uploads",
                       subtitle: history.isEmpty ? "No items" : L.count(history.count, "upload", "uploads")) {
                Button("Manage uploads") { showHistory = true }
            }
        }
        .sheet(isPresented: $showHistory, onDismiss: { history = UploadHistory.all }) { UploadHistoryView() }
        .sheet(isPresented: $showS3, onDismiss: { s3On = S3Config.load()?.isComplete ?? false }) { S3Sheet() }
        .sheet(item: $oauthSheet, onDismiss: { refresh += 1 }) { ServiceSheet(service: $0) }
    }

    private func serviceLogo(_ svc: CloudService) -> some View {
        Image(nsImage: svc.logoTile).resizable().frame(width: 32, height: 32)
    }

    private func serviceIcon(_ symbol: String, _ color: Color) -> some View {
        Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(color)
            .frame(width: 30, height: 30).background(.white, in: RoundedRectangle(cornerRadius: 7))
    }
}

/// Amazon S3 setup (service.s3.*): Credentials, Link Options, File Path.
struct S3Sheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var c = S3Config.load() ?? S3Config()
    @State private var secret = S3Config.load()?.secret ?? ""
    @State private var error: String?
    @State private var testing = false
    @State private var testResult: (ok: Bool, title: String, message: String?)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Amazon S3").font(.title2.bold())
            Text("Upload files to your S3-compatible storage and get a shareable link.").foregroundStyle(.secondary)
            Form {
                Section("Credentials") {
                    Picker("Provider:", selection: $c.provider) { ForEach(S3Provider.allCases) { Text($0.title).tag($0) } }
                    TextField("Access Key ID:", text: $c.accessKey)
                    SecureField("Secret Access Key:", text: $secret)
                    TextField("Bucket:", text: $c.bucket)
                    TextField("Region:", text: $c.region)
                    if c.provider == .other {
                        TextField("Endpoint:", text: $c.endpoint, prompt: Text("https://bucket.example.com"))
                        Text("Enter the full endpoint URL with your bucket. Add the region if required by your provider.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button("Test Credentials", action: test).disabled(testing)
                        if testing { ProgressView().controlSize(.small) }
                        if let r = testResult {
                            Image(systemName: r.ok ? "checkmark.circle.fill" : "xmark.octagon.fill").foregroundStyle(r.ok ? .green : .red)
                            Text(r.title).font(.caption)
                        }
                    }
                    if let m = testResult?.message { Text(m).font(.caption).foregroundStyle(.secondary) }
                }
                Section("Link Options") {
                    Toggle("Presign URL", isOn: $c.presign)
                    if c.presign {
                        Picker("Expiration:", selection: $c.expiration) { ForEach(S3Expiration.allCases) { Text($0.title).tag($0) } }
                    }
                    Text("All objects on S3 are private by default. Only the object owner has permission to access these objects.\n\nSelect this option to let \(L.app) generate a presigned URL. Anyone who receives the presigned URL, within the selected expiration time, can access the uploaded content.")
                        .font(.caption).foregroundStyle(.secondary)
                    Toggle("Apply ACL", isOn: $c.applyACL)
                    if c.applyACL {
                        Picker("ACL:", selection: $c.acl) { ForEach(S3ACL.allCases) { Text($0.rawValue).tag($0) } }
                    }
                    Text("Control who can access the uploaded object by setting an ACL (Access Control List). If disabled, the default bucket policy will apply.\n\nNote: Some ACL options may not be supported by all S3-compatible providers — check your provider’s documentation for details.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("File Path") {
                    TextField("File Path:", text: $c.path)
                    Text("Tokens: {uuid}, {date}, {filename}. Example: \(c.objectKey(for: "Filename.txt"))")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Restore Default Settings") { c.path = S3Config().path }
                }
            }
            .formStyle(.grouped)
            .frame(height: 430)
            if let error { Text(error).foregroundStyle(.red).font(.caption) }
            HStack {
                if S3Config.load() != nil {
                    Button("Disable", role: .destructive) { S3Config.disable(); dismiss() }
                }
                Spacer()
                Button(L.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L.done, action: save).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private func save() {
        if let e = c.validationError(secret: secret) { error = e; return }
        Keychain.set(secret, "s3-secret")
        c.save()
        InstantActions.adoptConfiguredServices()
        dismiss()
    }

    private func test() {
        if let e = c.validationError(secret: secret) { error = e; return }
        error = nil
        Keychain.set(secret, "s3-secret")
        testing = true
        let cfg = c
        Task {
            let r = await S3Client.smokeTest(cfg)
            await MainActor.run { testResult = r; testing = false }
        }
    }
}

struct FoldersPane: View {
    @ObservedObject private var m = FolderMonitor.shared
    @State private var editing: WatchedFolder?
    @State private var error: String?

    var body: some View {
        PaneHeader(title: "Folder Monitoring", subtitle: "Monitor folders for file changes and automatically show the added file in a shelf.")
        Card {
            if m.folders.isEmpty {
                Text("No Monitored Folders").font(.system(size: 13)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
            }
            ForEach(Array(m.folders.enumerated()), id: \.element.id) { i, f in
                if i > 0 { Hairline() }
                Button { editing = f } label: {
                    HStack(spacing: 12) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 28, height: 28)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(f.name)
                            Text(f.rules.isEmpty ? "All new files" : L.count(f.rules.count, "rule", "rules"))
                                .font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        let st = m.status[f.id] ?? .stopped
                        Text(st.title).font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background((st == .active ? Color.green : st == .stopped ? Color.secondary : Color.orange).opacity(0.18), in: Capsule())
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        if let error { Text(error).font(.system(size: 12)).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
        HStack {
            Spacer()
            Button("Add New Folder...") { error = m.addFolder() }
        }
        .sheet(item: $editing) { WatchedFolderEditor(folder: $0) }
    }
}

struct WatchedFolderEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var folder: WatchedFolder
    @ObservedObject private var m = FolderMonitor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path)).resizable().frame(width: 32, height: 32)
                Text(folder.name).font(.title2.bold())
                Spacer()
                Toggle("Active", isOn: $folder.enabled).toggleStyle(.switch)
            }
            issue
            Form {
                Section("Options") {
                    Toggle(isOn: $folder.includeSubfolders) {
                        Text("Include nested subfolders changes")
                        Text("Monitor all subfolders within \(folder.name) for changes. Performance may be impacted if \(folder.name) contains a large number of subfolders.")
                    }
                    Toggle(isOn: $folder.delay) {
                        Text("Delay processing")
                        Text("Wait 3 seconds after the last detected file before adding new files to a shelf.")
                    }
                    Toggle(isOn: $folder.shelfPerFile) {
                        Text("Create new shelf for each file")
                        Text("Place each newly detected file in a separate shelf.")
                    }
                }
                Section {
                    if folder.rules.isEmpty {
                        Text("Set up rules to determine when a shelf appears after a new file is added to the folder.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Picker("Match", selection: $folder.matchAll) {
                            Text("And").tag(true)
                            Text("Or").tag(false)
                        }
                        .pickerStyle(.segmented)
                        Toggle("Case-sensitive rules", isOn: $folder.caseSensitive)
                    }
                    ForEach($folder.rules) { $r in RuleRow(rule: $r) { folder.rules.removeAll { $0.id == r.id } } }
                    Button { folder.rules.append(FolderRule()) } label: { Label("Add Rule", systemImage: "plus") }
                } header: { Text("Folder Rules") }
            }
            .formStyle(.grouped)
            .frame(height: 380)
            HStack {
                Button(L.remove, role: .destructive) {
                    m.folders.removeAll { $0.id == folder.id }
                    m.save()
                    dismiss()
                }
                Spacer()
                Button(L.cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L.save) {
                    if let i = m.folders.firstIndex(where: { $0.id == folder.id }) { m.folders[i] = folder }
                    m.save()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    @ViewBuilder private var issue: some View {
        switch m.status[folder.id] {
        case .missing:
            issueBox("Folder Moved or Missing", "The selected folder can't be found. It might have been moved or deleted. Reselect the folder and try again.", "Re-select Folder")
        case .denied:
            issueBox("Folder Access Denied", "\(L.app) doesn't have permission to access this folder. Authorise the folder and try again.", "Select New Folder")
        default: EmptyView()
        }
    }

    private func issueBox(_ t: String, _ d: String, _ button: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(t).fontWeight(.semibold)
            Text(d).font(.caption).foregroundStyle(.secondary)
            Button(button) {
                let p = NSOpenPanel()
                p.canChooseDirectories = true
                p.canChooseFiles = false
                p.prompt = "Select Folder"
                if p.runModal() == .OK, let u = p.url { folder.path = u.path; folder.bookmark = try? u.bookmarkData() }
            }
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct RuleRow: View {
    @Binding var rule: FolderRule
    let remove: () -> Void
    var body: some View {
        HStack {
            Picker("", selection: $rule.criterion) { ForEach(FolderRule.Criterion.allCases) { Text($0.title).tag($0) } }
                .labelsHidden().fixedSize()
                .onChange(of: rule.criterion) { _, c in if !c.operators.contains(rule.op) { rule.op = c.operators[0] } }
            Picker("", selection: $rule.op) { ForEach(rule.criterion.operators) { Text($0.title).tag($0) } }
                .labelsHidden().fixedSize()
            switch rule.criterion {
            case .kind:
                Picker("", selection: $rule.kind) { ForEach(FolderRule.Kind.allCases) { Text($0.title).tag($0) } }.labelsHidden()
            case .filesize:
                TextField("", value: $rule.size, format: .number).frame(width: 60)
                Text("MB").foregroundStyle(.secondary)
            default:
                TextField("", text: $rule.value)
            }
            Button(action: remove) { Image(systemName: "minus.circle") }.buttonStyle(.plain)
        }
    }
}

struct AboutPane: View {
    @State private var logTick = 0
    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 96, height: 96)
            Text(L.app).font(.system(size: 24, weight: .bold))
            Text(L.version(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""))
                .foregroundStyle(.secondary)
            Text("A drag-and-drop shelf for your Mac. Free, MIT licensed.").font(.system(size: 13)).foregroundStyle(.secondary)
            HStack {
                Toggle("File Logging", isOn: Binding(get: { Log.enabled }, set: { Log.enabled = $0; logTick += 1 })).toggleStyle(.switch)
                Button("Reveal Logs") { NSWorkspace.shared.activateFileViewerSelecting([Log.file.deletingLastPathComponent()]) }
            }
            .id(logTick)
            .padding(.top, 20)
            HStack {
                Button("Quick Start Guide...") { Onboarding.showQuickStart() }
                Button("New in This Version...") { Onboarding.showWhatsNew() }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }
}


/// Connect a Dropbox, Google Drive or OneDrive account, or set Imgur's Client ID
/// (settings.connectable-service.*, configuration.*.description).
struct ServiceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let service: CloudService
    @State private var key = ""
    @State private var secret = ""
    @State private var connected = false
    @State private var account: String?
    @State private var working = false
    @State private var error: String?

    private var o: OAuthService { OAuthService(service)! }

    private var description: String {
        switch service {
        case .dropbox: "Use your Dropbox account to directly upload dragged content and create a shareable link."
        case .googleDrive: "Use your Google Drive account to directly upload dragged files and create a shareable link."
        case .oneDrive: "Use your Microsoft OneDrive account to directly upload dragged files and create a shareable link."
        default: "Drag and upload images to Imgur for an instant shareable link. All uploads are anonymous and not linked to any account."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(service.title).font(.title2.bold())
            Text(description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Form {
                Section {
                    TextField(o.keyName, text: $key)
                    if o.needsSecret { SecureField("Client secret", text: $secret) }
                    if service != .imgur {
                        LabeledContent("Redirect URI") {
                            HStack {
                                Text(OAuthService.redirectURI).textSelection(.enabled).font(.system(.body, design: .monospaced))
                                Button("Copy") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(OAuthService.redirectURI, forType: .string)
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                } header: {
                    Text("Your \(service.title) app")
                } footer: {
                    Text(setupHint).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if service == .imgur {
                    Section {
                        LabeledContent("Supported files", value: "Images")
                    }
                } else {
                    Section {
                        if connected {
                            LabeledContent("Connected Account", value: account ?? service.title)
                            Button("Disconnect \(service.title)") { o.disconnect(); connected = false; account = nil }
                        } else {
                            LabeledContent("Connect Account") {
                                HStack {
                                    if working { ProgressView().controlSize(.small) }
                                    Button("Connect \(service.title)", action: connect).disabled(working || key.isEmpty)
                                }
                            }
                            Text("Connect your \(service.title) account to \(L.app).").font(.caption).foregroundStyle(.secondary)
                        }
                    } footer: {
                        if service != .googleDrive {
                            Text("\(L.app) only has access to the \"\(L.app)\" folder in your \(service.title) account.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .frame(height: 330)
            if let error { Text(error).foregroundStyle(.red).font(.caption).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                Button(L.done) { save(); dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 500)
        .onAppear {
            key = o.clientID
            secret = o.needsSecret ? o.clientSecret : ""
            connected = o.isConnected
            account = o.accountName
        }
    }

    private var setupHint: String {
        switch service {
        case .dropbox: "Create an app at dropbox.com/developers/apps (Scoped access, App folder named \"\(L.app)\", permissions files.content.write and sharing.write), add the redirect URI, then paste its App key."
        case .googleDrive: "Create a Desktop OAuth client in Google Cloud Console (APIs & Services › Credentials) with the Google Drive API enabled, then paste its Client ID and secret."
        case .oneDrive: "Register an app in Microsoft Entra (portal.azure.com › App registrations, any account type) with a Mobile and desktop redirect URI of the one above, then paste its Application (client) ID."
        default: "Register an application at api.imgur.com/oauth2/addclient (anonymous usage without user authorization), then paste its Client ID."
        }
    }

    private func save() {
        o.clientID = key
        if o.needsSecret { o.clientSecret = secret }
        InstantActions.adoptConfiguredServices()
    }

    private func connect() {
        save()
        error = nil
        working = true
        Task {
            do {
                try await o.connect()
                await MainActor.run { connected = true; account = o.accountName; working = false; InstantActions.adoptConfiguredServices() }
            } catch {
                await MainActor.run { self.error = error.localizedDescription; working = false }
            }
        }
    }
}


/// service-detail.upload-history.title "Manage uploads": every upload with its date, filtered by
/// Active / All / Expired, with Open in Browser, Remove From List and Delete (upload-history.*).
struct UploadHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    enum Filter: String, CaseIterable, Identifiable {
        case active = "Active", all = "All", expired = "Expired"
        var id: String { rawValue }
    }
    @State private var records = UploadHistory.all
    @State private var filter: Filter = .all
    @State private var selection: UploadRecord.ID?
    @State private var error: String?

    private func expired(_ r: UploadRecord) -> Bool { (r.expires ?? .distantFuture) < Date() }
    private var shown: [UploadRecord] {
        switch filter {
        case .all: records
        case .active: records.filter { !expired($0) }
        case .expired: records.filter(expired)
        }
    }
    private var selected: UploadRecord? { records.first { $0.id == selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Manage uploads").font(.title2.bold())
                Spacer()
                Menu {
                    Picker("", selection: $filter) { ForEach(Filter.allCases) { Text($0.rawValue).tag($0) } }
                        .pickerStyle(.inline).labelsHidden()
                    Divider()
                    Button("Remove Expired Items") {
                        records.filter(expired).forEach(UploadHistory.remove)
                        records = UploadHistory.all
                    }
                } label: { Label(filter.rawValue, systemImage: "line.3.horizontal.decrease.circle") }
                .fixedSize()
            }
            if shown.isEmpty {
                Text("No items").foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 240)
            } else {
                Table(shown, selection: $selection) {
                    TableColumn("Description") { r in
                        HStack(spacing: 6) {
                            Image(nsImage: r.service.logo).resizable().frame(width: 16, height: 16)
                            Text(r.title).lineLimit(1).truncationMode(.middle)
                            if expired(r) { Text("Expired").font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    TableColumn("Upload date") { r in Text(r.date.formatted(date: .abbreviated, time: .shortened)) }
                        .width(150)
                }
                .frame(height: 260)
            }
            if let error { Text(error).font(.caption).foregroundStyle(.red) }
            HStack {
                Button("Open in Browser") { if let r = selected { NSWorkspace.shared.open(r.url) } }
                    .disabled(selected == nil)
                Button("Copy Link") {
                    guard let r = selected else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(r.url.absoluteString, forType: .string)
                }
                .disabled(selected == nil)
                Button("Remove From List") {
                    if let r = selected { UploadHistory.remove(r); records = UploadHistory.all }
                }
                .disabled(selected == nil)
                Button(L.delete, role: .destructive) {
                    guard let r = selected else { return }
                    Task {
                        do { try await UploadHistory.revoke(r) } catch {
                            await MainActor.run { self.error = error.localizedDescription }
                        }
                        await MainActor.run { records = UploadHistory.all }
                    }
                }
                .disabled(selected == nil)
                Spacer()
                Button(L.done) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}
