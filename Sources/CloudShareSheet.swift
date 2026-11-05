import SwiftUI
import AppKit

struct ShareOptions: Codable, Equatable {
    enum LinkType: String, Codable, CaseIterable, Identifiable {
        case publicLink, password, email
        var id: String { rawValue }
        /// cloud-share.link-type.*
        var title: String {
            switch self {
            case .publicLink: "Public Link"
            case .password: "Password Protected"
            case .email: "Email Invite"
            }
        }
    }
    /// AppIntents enum.link-expiration.* plus "Never" (expiration.never).
    enum Expiration: Int, Codable, CaseIterable, Identifiable {
        case never = 0, hour = 3600, sixHours = 21600, day = 86400, threeDays = 259200,
             week = 604800, twoWeeks = 1209600, month = 2592000, threeMonths = 7776000
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .never: "Never"
            case .hour: "1 hour"
            case .sixHours: "6 hours"
            case .day: "1 day"
            case .threeDays: "3 days"
            case .week: "1 week"
            case .twoWeeks: "2 weeks"
            case .month: "1 month"
            case .threeMonths: "3 months"
            }
        }
        var date: Date? { self == .never ? nil : Date().addingTimeInterval(TimeInterval(rawValue)) }
    }

    var linkType: LinkType = .publicLink
    var password = ""
    var email = ""
    var message = ""
    /// nil = Default destination; otherwise the Custom sub-folder name.
    var folder: String?
    var expiration: Expiration = .never
    var zip = true

    static func linkTypes(_ s: CloudService) -> [LinkType] {
        switch s {
        case .dropbox: [.publicLink, .password]
        case .googleDrive: [.publicLink, .email]
        case .oneDrive: [.publicLink, .password, .email]
        default: [.publicLink]
        }
    }
    static func supportsExpiration(_ s: CloudService) -> Bool { [.dropbox, .googleDrive, .oneDrive].contains(s) }
    static func supportsFolder(_ s: CloudService) -> Bool { [.dropbox, .googleDrive, .oneDrive].contains(s) }
    static func hasSheet(_ s: CloudService) -> Bool { [.dropbox, .googleDrive, .oneDrive].contains(s) }

    static func askEachTime(_ s: CloudService) -> Bool {
        UserDefaults.standard.object(forKey: "ShareAskEachTime.\(s.rawValue)") as? Bool ?? true
    }
    static func setAskEachTime(_ on: Bool, _ s: CloudService) {
        UserDefaults.standard.set(on, forKey: "ShareAskEachTime.\(s.rawValue)")
    }
    static func defaults(_ s: CloudService) -> ShareOptions {
        guard let d = UserDefaults.standard.data(forKey: "ShareDefaults.\(s.rawValue)"),
              let o = try? JSONDecoder().decode(ShareOptions.self, from: d) else { return ShareOptions() }
        return o
    }
    func saveAsDefaults(_ s: CloudService) {
        var o = self
        o.password = ""; o.email = ""; o.message = ""  // never remembered
        UserDefaults.standard.set(try? JSONEncoder().encode(o), forKey: "ShareDefaults.\(s.rawValue)")
    }

    /// cloud-share.validation-error.*, action.google-drive.validation-error.*
    func validate(for s: CloudService) -> (String, String)? {
        if linkType == .password && password.count < 4 {
            return ("Invalid Password", "Password must have at least 4 characters")
        }
        if linkType == .email {
            let ok = email.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil
            if !ok { return ("Invalid Email", "Please provide a valid email address") }
        }
        if let f = folder, !(4...100).contains(f.count) {
            return ("Invalid Folder Name", "The folder must have at least 4 characters and a max. of 100 characters")
        }
        if s == .googleDrive && linkType == .publicLink && expiration != .never {
            return ("Expiration Not Allowed", "Google Drive does not allow expiration for public links.\n\nTo use expiration, select the email invite option for link type and try again.")
        }
        if s == .oneDrive, let f = folder, f.contains(where: { "\"*:<>?/\\|".contains($0) }) {
            return ("Invalid Folder Name", "Microsoft OneDrive folders does not allow the following characters:\n\n\" * : < > ? / \\ |")
        }
        return nil
    }
}

/// The share sheet inside the shelf ("Choose how you'd like to share content").
struct ShareSheetView: View {
    @ObservedObject var shelf: Shelf
    let service: CloudService
    let items: [ShelfItem]
    @State private var o = ShareOptions()
    @State private var custom = false
    @State private var folderName = ""
    @State private var ask = true
    @State private var error: (String, String)?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                GlassIconButton(symbol: "chevron.left", help: L.cancel, size: 30) { shelf.panel = nil }
                    .keyboardShortcut(.cancelAction)
                VStack(alignment: .leading, spacing: 1) {
                    Text(service.actionTitle).font(.system(size: 14, weight: .semibold))
                    Text("Choose how you'd like to share content").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                Button(action: share) {
                    Text("Share").font(.system(size: 13, weight: .semibold)).padding(.horizontal, 14).padding(.vertical, 6)
                }
                .buttonStyle(.plain).foregroundStyle(.white).background(Color.accentColor, in: Capsule())
                .keyboardShortcut(.defaultAction)
            }

            let types = ShareOptions.linkTypes(service)
            PanelCard {
                if types.count > 1 {
                    PanelRow("Link Type") {
                        Picker("", selection: $o.linkType) { ForEach(types) { Text($0.title).tag($0) } }
                            .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                    }
                }
                if o.linkType == .password {
                    Divider()
                    PanelRow("Password") { SecureField("Choose Password", text: $o.password).textFieldStyle(.roundedBorder).frame(width: 170) }
                }
                if o.linkType == .email {
                    Divider()
                    PanelRow("Email") { TextField("recipient@domain.com", text: $o.email).textFieldStyle(.roundedBorder).frame(width: 190) }
                    Divider()
                    TextField("Optional message", text: $o.message, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                        .padding(.vertical, 6)
                }
                if ShareOptions.supportsExpiration(service) {
                    Divider()
                    PanelRow("Expiration") {
                        Picker("", selection: $o.expiration) { ForEach(ShareOptions.Expiration.allCases) { Text($0.title).tag($0) } }
                            .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                    }
                }
            }
            if o.linkType == .password { note("\(service.title) link will be password protected.") }
            if o.linkType == .email { note("The recipient will automatically receive an email from \(service.title) with the link.") }

            if ShareOptions.supportsFolder(service) {
                PanelCard {
                    PanelRow("Destination") {
                        Picker("", selection: $custom) {
                            Text("Default").tag(false)
                            Text("Custom").tag(true)
                        }
                        .labelsHidden().fixedSize().pickerStyle(.menu).buttonStyle(.borderless)
                    }
                    if custom {
                        Divider()
                        PanelRow("Folder Name") { TextField("Folder Name", text: $folderName).textFieldStyle(.roundedBorder).frame(width: 170) }
                    }
                }
                note(custom ? "This sub-folder will be created inside the \(L.app) folder."
                            : "Files will be uploaded to \(L.app) subfolder.")
            }

            PanelCard {
                if items.count > 1 {
                    PanelRow("Create ZIP archive") { Toggle("", isOn: $o.zip).labelsHidden() }
                    Divider()
                }
                PanelRow("Ask me for each upload") { Toggle("", isOn: $ask).labelsHidden() }
            }

            if let error {
                VStack(alignment: .leading, spacing: 2) {
                    Text(error.0).font(.system(size: 11, weight: .semibold))
                    Text(error.1).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(.red)
            }
        }
        .padding(12)
        .frame(width: ConfigView.panelWidth, alignment: .leading)
        .font(.system(size: 13))
        .toggleStyle(.switch)
        .controlSize(.small)
        .onAppear {
            o = ShareOptions.defaults(service)
            if !ShareOptions.linkTypes(service).contains(o.linkType) { o.linkType = .publicLink }
            custom = o.folder != nil
            folderName = o.folder ?? ""
            ask = ShareOptions.askEachTime(service)
        }
    }

    private func note(_ t: String) -> some View {
        Text(t).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4)
    }

    private func share() {
        var opts = o
        opts.folder = custom ? folderName.trimmingCharacters(in: .whitespaces) : nil
        if let e = opts.validate(for: service) { error = e; return }
        opts.saveAsDefaults(service)
        ShareOptions.setAskEachTime(ask, service)
        shelf.panel = nil
        CloudShare.start(service, items: items, shelf: shelf, options: opts)
    }
}
