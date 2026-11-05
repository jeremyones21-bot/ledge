import AppKit
import CryptoKit
import Network

/// Dropbox, Google Drive and OneDrive (OAuth 2 with PKCE through a loopback redirect) and Imgur
/// (anonymous uploads with a Client ID). Each needs an app registered by the user with that
/// service; Ledge ships no keys. See docs/cloud-setup.md for what to register.
struct OAuthService {
    let service: CloudService

    static let imgur = OAuthService(service: .imgur)
    static let redirectPort: UInt16 = 53682
    static var redirectURI: String { "http://localhost:\(redirectPort)/" }

    init?(_ s: CloudService) {
        guard [.dropbox, .googleDrive, .oneDrive, .imgur].contains(s) else { return nil }
        service = s
    }
    private init(service: CloudService) { self.service = service }

    // MARK: App keys (entered in Settings › Cloud Sharing)

    var clientID: String {
        get { UserDefaults.standard.string(forKey: "OAuthClientID.\(service.rawValue)") ?? "" }
        nonmutating set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "OAuthClientID.\(service.rawValue)") }
    }
    /// Google desktop clients also come with a client secret (not confidential for installed apps).
    var clientSecret: String {
        get { Keychain.get("oauth-secret-\(service.rawValue)") ?? "" }
        nonmutating set { Keychain.set(newValue.trimmingCharacters(in: .whitespaces), "oauth-secret-\(service.rawValue)") }
    }
    var needsSecret: Bool { service == .googleDrive }
    var keyName: String {
        switch service {
        case .dropbox: "App key"
        case .googleDrive: "Client ID"
        case .oneDrive: "Application (client) ID"
        default: "Client ID"
        }
    }

    // MARK: Tokens

    private var tokenAccount: String { "oauth-token-\(service.rawValue)" }
    private struct Token: Codable { var access: String; var refresh: String?; var expires: Date; var account: String? }
    private var token: Token? {
        get { Keychain.get(tokenAccount).flatMap { try? JSONDecoder().decode(Token.self, from: Data($0.utf8)) } }
        nonmutating set {
            if let newValue, let d = try? JSONEncoder().encode(newValue) { Keychain.set(String(decoding: d, as: UTF8.self), tokenAccount) }
            else { Keychain.delete(tokenAccount) }
        }
    }
    var isConnected: Bool { token != nil && !clientID.isEmpty }
    /// One line for the Cloud Sharing list.
    var statusLine: String {
        if service == .imgur { return clientID.isEmpty ? "Add your Imgur Client ID" : "Active" }
        if clientID.isEmpty { return "Add your \(service.title) \(keyName) to connect" }
        return isConnected ? "Connected\(accountName.map { " · \($0)" } ?? "")" : "Not connected"
    }
    var accountName: String? { token?.account }
    func disconnect() { token = nil }

    private var authURL: String {
        switch service {
        case .dropbox: "https://www.dropbox.com/oauth2/authorize"
        case .googleDrive: "https://accounts.google.com/o/oauth2/v2/auth"
        default: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize"
        }
    }
    private var tokenURL: String {
        switch service {
        case .dropbox: "https://api.dropboxapi.com/oauth2/token"
        case .googleDrive: "https://oauth2.googleapis.com/token"
        default: "https://login.microsoftonline.com/common/oauth2/v2.0/token"
        }
    }
    private var scope: String? {
        switch service {
        case .googleDrive: "https://www.googleapis.com/auth/drive.file"
        case .oneDrive: "Files.ReadWrite.AppFolder offline_access User.Read"
        default: nil  // Dropbox scopes come from the app's settings
        }
    }

    /// settings.connectable-service.unlinked-account.button: opens the browser to sign in, waits
    /// for the redirect on localhost, and trades the code for tokens.
    func connect() async throws {
        guard !clientID.isEmpty else { throw CloudError.message("Add your \(service.title) \(keyName) first.") }
        let verifier = Self.randomString(64)
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        let state = Self.randomString(24)
        var q = [("client_id", clientID), ("response_type", "code"), ("redirect_uri", Self.redirectURI),
                 ("code_challenge", challenge), ("code_challenge_method", "S256"), ("state", state)]
        if let scope { q.append(("scope", scope)) }
        switch service {
        case .dropbox: q.append(("token_access_type", "offline"))
        case .googleDrive: q += [("access_type", "offline"), ("prompt", "consent")]
        default: break
        }
        var comps = URLComponents(string: authURL)!
        comps.queryItems = q.map { URLQueryItem(name: $0.0, value: $0.1) }
        let listener = try LoopbackListener(port: Self.redirectPort)
        let signIn = comps.url!
        await MainActor.run { _ = NSWorkspace.shared.open(signIn) }
        let params = try await listener.waitForRedirect(timeout: 300)
        guard params["state"] == state else { throw CloudError.message("Sign-in was interrupted. Please try again.") }
        if let e = params["error"] { throw CloudError.message(params["error_description"] ?? e) }
        guard let code = params["code"] else { throw CloudError.message("Sign-in was cancelled.") }
        var body = ["grant_type": "authorization_code", "code": code, "client_id": clientID,
                    "redirect_uri": Self.redirectURI, "code_verifier": verifier]
        if needsSecret { body["client_secret"] = clientSecret }
        let json = try await Self.form(tokenURL, body)
        try store(json, keepRefresh: nil)
        let name = try? await fetchAccountName()
        if let name, var t = token { t.account = name; token = t }
    }

    private func store(_ json: [String: Any], keepRefresh: String?) throws {
        guard let access = json["access_token"] as? String else {
            throw CloudError.message((json["error_description"] as? String) ?? "Couldn't sign in to \(service.title).")
        }
        let expiresIn = (json["expires_in"] as? Double) ?? 3600
        token = Token(access: access, refresh: (json["refresh_token"] as? String) ?? keepRefresh,
                      expires: Date().addingTimeInterval(expiresIn - 60), account: token?.account)
    }

    /// A valid access token, refreshing it when it has expired.
    private func accessToken() async throws -> String {
        guard let t = token else { throw CloudError.message("Connect your \(service.title) account to \(L.app).") }
        if t.expires > Date() { return t.access }
        guard let refresh = t.refresh else { throw CloudError.message("Connect your \(service.title) account to \(L.app).") }
        var body = ["grant_type": "refresh_token", "refresh_token": refresh, "client_id": clientID]
        if needsSecret { body["client_secret"] = clientSecret }
        let json = try await Self.form(tokenURL, body)
        try store(json, keepRefresh: refresh)
        return token!.access
    }

    private func fetchAccountName() async throws -> String? {
        switch service {
        case .dropbox:
            let j = try await api("https://api.dropboxapi.com/2/users/get_current_account", method: "POST", json: nil, nullBody: true)
            return j["email"] as? String
        case .googleDrive:
            let j = try await api("https://www.googleapis.com/drive/v3/about?fields=user", method: "GET", json: nil)
            return (j["user"] as? [String: Any])?["emailAddress"] as? String
        default:
            let j = try await api("https://graph.microsoft.com/v1.0/me", method: "GET", json: nil)
            return (j["userPrincipalName"] as? String) ?? (j["mail"] as? String)
        }
    }

    // MARK: Upload and link

    static let mb = 1024 * 1024

    /// Uploads one file, or several into a new folder (ZIP off), and makes the link the options ask for.
    func upload(_ files: [URL], asFolder: Bool, options o: ShareOptions,
                progress: @escaping (Double) -> Void, creatingLink: @escaping () -> Void) async throws -> UploadRecord {
        let total = Double(files.reduce(Int64(0)) { $0 + ShelfItem.diskSize($1) }).nonZero
        var done = 0.0
        let stamp = PasteboardReader.stamp()
        let title = asFolder ? "Shared \(stamp)" : files[0].lastPathComponent
        switch service {
        case .imgur:
            return try await imgurUpload(files[0], progress: progress)

        case .dropbox:
            // App-folder apps see their own folder as the root ("… only has access to the … folder").
            var base = o.folder.map { "/\($0)" } ?? ""
            if asFolder { base += "/\(title)" }
            var lastPath = ""
            for f in files {
                lastPath = try await dropboxUpload(f, to: base + "/" + f.lastPathComponent) { sent in
                    progress((done + sent) / total)
                }
                done += Double(ShelfItem.diskSize(f))
            }
            let target = asFolder ? base : lastPath
            creatingLink()
            var settings: [String: Any] = ["requested_visibility": o.linkType == .password ? "password" : "public"]
            if o.linkType == .password { settings["link_password"] = o.password }
            if let e = o.expiration.date { settings["expires"] = ISO8601DateFormatter().string(from: e) }
            let j = try await api("https://api.dropboxapi.com/2/sharing/create_shared_link_with_settings", method: "POST",
                                  json: ["path": target, "settings": settings], allowError: true)
            var link = j["url"] as? String
            if link == nil {
                if let summary = j["error_summary"] as? String, !summary.hasPrefix("shared_link_already_exists") {
                    throw CloudError.message("Failed uploading: \(summary)")
                }
                let l = try await api("https://api.dropboxapi.com/2/sharing/list_shared_links", method: "POST",
                                      json: ["path": target, "direct_only": true])
                link = ((l["links"] as? [[String: Any]])?.first)?["url"] as? String
            }
            guard let link, let u = URL(string: link) else { throw CloudError.message("Failed uploading") }
            return UploadRecord(service: .dropbox, url: u, title: title, remoteID: target, expires: o.expiration.date)

        case .googleDrive:
            var parent = try await googleFolder()
            if let f = o.folder { parent = try await googleSubfolder(f, in: parent) }
            if asFolder { parent = try await googleCreateFolder(title, in: parent) }
            var lastID = ""
            for f in files {
                lastID = try await googleUpload(f, parent: parent) { sent in progress((done + sent) / total) }
                done += Double(ShelfItem.diskSize(f))
            }
            let target = asFolder ? parent : lastID
            creatingLink()
            if o.linkType == .email {
                var perm: [String: Any] = ["role": "reader", "type": "user", "emailAddress": o.email]
                if let e = o.expiration.date { perm["expirationTime"] = ISO8601DateFormatter().string(from: e) }
                var url = "https://www.googleapis.com/drive/v3/files/\(target)/permissions?sendNotificationEmail=true"
                if !o.message.isEmpty, let m = o.message.addingPercentEncoding(withAllowedCharacters: .s3Unreserved) { url += "&emailMessage=\(m)" }
                _ = try await api(url, method: "POST", json: perm)
            } else {
                _ = try await api("https://www.googleapis.com/drive/v3/files/\(target)/permissions", method: "POST",
                                  json: ["role": "reader", "type": "anyone"])
            }
            let meta = try await api("https://www.googleapis.com/drive/v3/files/\(target)?fields=webViewLink", method: "GET", json: nil)
            let link = (meta["webViewLink"] as? String) ?? "https://drive.google.com/open?id=\(target)"
            return UploadRecord(service: .googleDrive, url: URL(string: link)!, title: title, remoteID: target, expires: o.expiration.date)

        default:  // OneDrive, in the app's folder
            var base = o.folder ?? ""
            if asFolder { base += (base.isEmpty ? "" : "/") + title }
            var lastID = ""
            for f in files {
                let path = (base.isEmpty ? "" : base + "/") + f.lastPathComponent
                lastID = try await oneDriveUpload(f, path: path) { sent in progress((done + sent) / total) }
                done += Double(ShelfItem.diskSize(f))
            }
            var target = lastID
            if asFolder {
                let enc = base.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? base
                let item = try await api("https://graph.microsoft.com/v1.0/me/drive/special/approot:/\(enc)", method: "GET", json: nil)
                target = item["id"] as? String ?? lastID
            }
            creatingLink()
            var link: String?
            if o.linkType == .email {
                var body: [String: Any] = ["recipients": [["email": o.email]], "requireSignIn": false,
                                           "sendInvitation": true, "roles": ["read"], "message": o.message]
                if let e = o.expiration.date { body["expirationDateTime"] = ISO8601DateFormatter().string(from: e) }
                let j = try await api("https://graph.microsoft.com/v1.0/me/drive/items/\(target)/invite", method: "POST", json: body)
                link = (((j["value"] as? [[String: Any]])?.first)?["link"] as? [String: Any])?["webUrl"] as? String
            }
            if link == nil {
                var body: [String: Any] = ["type": "view", "scope": "anonymous"]
                if o.linkType == .password { body["password"] = o.password }
                if let e = o.expiration.date { body["expirationDateTime"] = ISO8601DateFormatter().string(from: e) }
                let l = try await api("https://graph.microsoft.com/v1.0/me/drive/items/\(target)/createLink", method: "POST", json: body)
                link = (l["link"] as? [String: Any])?["webUrl"] as? String
            }
            guard let link, let u = URL(string: link) else { throw CloudError.message("Failed uploading") }
            return UploadRecord(service: .oneDrive, url: u, title: title, remoteID: target, expires: o.expiration.date)
        }
    }

    func imgurUpload(_ file: URL, progress: @escaping (Double) -> Void) async throws -> UploadRecord {
        guard !clientID.isEmpty else { throw CloudError.message("Add your Imgur Client ID in Settings › Cloud Sharing.") }
        var req = URLRequest(url: URL(string: "https://api.imgur.com/3/image")!)
        req.httpMethod = "POST"
        req.setValue("Client-ID \(clientID)", forHTTPHeaderField: "Authorization")
        let (body, type) = try Self.multipart(file: file, field: "image")
        req.setValue(type, forHTTPHeaderField: "Content-Type")
        let j = try await send(req, body: body, progress: progress)
        guard let d = j["data"] as? [String: Any], let link = d["link"] as? String, let u = URL(string: link) else {
            throw CloudError.message("Failed uploading")
        }
        return UploadRecord(service: .imgur, url: u, title: file.lastPathComponent, remoteID: d["deletehash"] as? String)
    }

    // MARK: Large files

    /// Dropbox: one request up to 150 MB, an upload session (8 MB chunks) above that.
    private func dropboxUpload(_ f: URL, to path: String, sent: @escaping (Double) -> Void) async throws -> String {
        let size = ShelfItem.diskSize(f)
        let commit: [String: Any] = ["path": path, "mode": "add", "autorename": true]
        func arg(_ o: [String: Any]) throws -> String {
            String(decoding: try JSONSerialization.data(withJSONObject: o), as: UTF8.self).asciiEscaped
        }
        func req(_ url: String, _ a: [String: Any]) async throws -> URLRequest {
            var r = URLRequest(url: URL(string: url)!)
            r.httpMethod = "POST"
            r.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
            r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            r.setValue(try arg(a), forHTTPHeaderField: "Dropbox-API-Arg")
            return r
        }
        if size <= 150 * Int64(Self.mb) {
            let up = try await send(try await req("https://content.dropboxapi.com/2/files/upload", commit), file: f) { p in sent(p * Double(size)) }
            return (up["path_display"] as? String) ?? path
        }
        let chunk = 8 * Self.mb
        let h = try FileHandle(forReadingFrom: f)
        defer { try? h.close() }
        let first = try h.read(upToCount: chunk) ?? Data()
        let start = try await send(try await req("https://content.dropboxapi.com/2/files/upload_session/start", [:]), body: first) { _ in }
        guard let session = start["session_id"] as? String else { throw CloudError.message("Failed uploading") }
        var offset = Int64(first.count)
        sent(Double(offset))
        while offset < size {
            try Task.checkCancellation()
            let data = try h.read(upToCount: chunk) ?? Data()
            let cursor: [String: Any] = ["session_id": session, "offset": offset]
            if offset + Int64(data.count) >= size {
                let fin = try await send(try await req("https://content.dropboxapi.com/2/files/upload_session/finish",
                                                       ["cursor": cursor, "commit": commit]), body: data) { _ in }
                sent(Double(size))
                return (fin["path_display"] as? String) ?? path
            }
            _ = try await send(try await req("https://content.dropboxapi.com/2/files/upload_session/append_v2", ["cursor": cursor]), body: data) { _ in }
            offset += Int64(data.count)
            sent(Double(offset))
        }
        return path
    }

    /// Google Drive: a resumable upload in 8 MB chunks (multiples of 256 KB).
    private func googleUpload(_ f: URL, parent: String, sent: @escaping (Double) -> Void) async throws -> String {
        let size = ShelfItem.diskSize(f)
        var start = URLRequest(url: URL(string: "https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id")!)
        start.httpMethod = "POST"
        start.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        start.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        start.setValue(String(size), forHTTPHeaderField: "X-Upload-Content-Length")
        start.httpBody = try JSONSerialization.data(withJSONObject: ["name": f.lastPathComponent, "parents": [parent]])
        let (_, r) = try await URLSession.shared.data(for: start)
        guard let http = r as? HTTPURLResponse, http.statusCode == 200,
              let loc = http.value(forHTTPHeaderField: "Location"), let session = URL(string: loc) else {
            throw CloudError.message("Failed uploading (HTTP \((r as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        let chunk = 8 * Self.mb
        let h = try FileHandle(forReadingFrom: f)
        defer { try? h.close() }
        var offset: Int64 = 0
        while true {
            try Task.checkCancellation()
            let data = try h.read(upToCount: chunk) ?? Data()
            var put = URLRequest(url: session)
            put.httpMethod = "PUT"
            let end = offset + Int64(data.count) - 1
            put.setValue(size == 0 ? "bytes */0" : "bytes \(offset)-\(end)/\(size)", forHTTPHeaderField: "Content-Range")
            let (body, resp) = try await URLSession.shared.upload(for: put, from: data, delegate: UploadProgress { p in
                sent(Double(offset) + p * Double(data.count))
            })
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            offset += Int64(data.count)
            if code == 200 || code == 201 {
                let j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
                guard let id = j["id"] as? String else { throw CloudError.message("Failed uploading") }
                return id
            }
            guard code == 308 else { throw CloudError.message("Failed uploading (HTTP \(code)).") }
        }
    }

    /// OneDrive: a simple PUT up to 4 MB, an upload session (10 MB chunks, multiples of 320 KiB) above.
    private func oneDriveUpload(_ f: URL, path: String, sent: @escaping (Double) -> Void) async throws -> String {
        let size = ShelfItem.diskSize(f)
        let enc = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        if size <= 4 * Int64(Self.mb) {
            var req = URLRequest(url: URL(string: "https://graph.microsoft.com/v1.0/me/drive/special/approot:/\(enc):/content?@microsoft.graph.conflictBehavior=rename")!)
            req.httpMethod = "PUT"
            req.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
            let j = try await send(req, file: f) { p in sent(p * Double(size)) }
            guard let id = j["id"] as? String else { throw CloudError.message("Failed uploading") }
            return id
        }
        let s = try await api("https://graph.microsoft.com/v1.0/me/drive/special/approot:/\(enc):/createUploadSession", method: "POST",
                              json: ["item": ["@microsoft.graph.conflictBehavior": "rename"]])
        guard let uploadURL = (s["uploadUrl"] as? String).flatMap(URL.init(string:)) else { throw CloudError.message("Failed uploading") }
        let chunk = 32 * 327_680  // 10 MiB
        let h = try FileHandle(forReadingFrom: f)
        defer { try? h.close() }
        var offset: Int64 = 0
        while offset < size {
            do { try Task.checkCancellation() } catch {
                var del = URLRequest(url: uploadURL); del.httpMethod = "DELETE"
                _ = try? await URLSession.shared.data(for: del)
                throw error
            }
            let data = try h.read(upToCount: chunk) ?? Data()
            var put = URLRequest(url: uploadURL)
            put.httpMethod = "PUT"
            put.setValue("bytes \(offset)-\(offset + Int64(data.count) - 1)/\(size)", forHTTPHeaderField: "Content-Range")
            let (body, resp) = try await URLSession.shared.upload(for: put, from: data, delegate: UploadProgress { p in
                sent(Double(offset) + p * Double(data.count))
            })
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            offset += Int64(data.count)
            if code == 200 || code == 201 {
                let j = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
                guard let id = j["id"] as? String else { throw CloudError.message("Failed uploading") }
                return id
            }
            guard code == 202 else { throw CloudError.message("Failed uploading (HTTP \(code)).") }
        }
        throw CloudError.message("Failed uploading")
    }

    private func googleCreateFolder(_ name: String, in parent: String) async throws -> String {
        let j = try await api("https://www.googleapis.com/drive/v3/files?fields=id", method: "POST",
                              json: ["name": name, "mimeType": "application/vnd.google-apps.folder", "parents": [parent]])
        guard let id = j["id"] as? String else { throw CloudError.message("Failed uploading") }
        return id
    }

    /// Custom destination: a sub-folder of the Ledge folder, reused by name.
    private func googleSubfolder(_ name: String, in parent: String) async throws -> String {
        var known = UserDefaults.standard.dictionary(forKey: "GoogleDriveSubfolders") as? [String: String] ?? [:]
        if let id = known[name] { return id }
        let id = try await googleCreateFolder(name, in: parent)
        known[name] = id
        UserDefaults.standard.set(known, forKey: "GoogleDriveSubfolders")
        return id
    }

    /// Delete & Revoke.
    func delete(_ id: String) async throws {
        switch service {
        case .imgur:
            var req = URLRequest(url: URL(string: "https://api.imgur.com/3/image/\(id)")!)
            req.httpMethod = "DELETE"
            req.setValue("Client-ID \(clientID)", forHTTPHeaderField: "Authorization")
            let (_, r) = try await URLSession.shared.data(for: req)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else {
                throw CloudError.message("Failed to delete the item on Imgur. Please try again.")
            }
        case .dropbox:
            _ = try await api("https://api.dropboxapi.com/2/files/delete_v2", method: "POST", json: ["path": id])
        case .googleDrive:
            _ = try await api("https://www.googleapis.com/drive/v3/files/\(id)", method: "DELETE", json: nil)
        default:
            _ = try await api("https://graph.microsoft.com/v1.0/me/drive/items/\(id)", method: "DELETE", json: nil)
        }
    }

    /// The "Ledge" folder in Google Drive, created on first upload.
    private func googleFolder() async throws -> String {
        if let id = UserDefaults.standard.string(forKey: "GoogleDriveFolderID") { return id }
        let j = try await api("https://www.googleapis.com/drive/v3/files?fields=id", method: "POST",
                              json: ["name": L.app, "mimeType": "application/vnd.google-apps.folder"])
        guard let id = j["id"] as? String else { throw CloudError.message("Failed uploading") }
        UserDefaults.standard.set(id, forKey: "GoogleDriveFolderID")
        return id
    }

    // MARK: HTTP

    private func api(_ url: String, method: String, json: [String: Any]?, nullBody: Bool = false,
                     allowError: Bool = false) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = method
        req.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization")
        if let json {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: json)
        } else if nullBody {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = Data("null".utf8)
        }
        let (data, r) = try await URLSession.shared.data(for: req)
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if !(200..<300).contains(code) && !allowError { throw CloudError.message(Self.errorText(obj, code)) }
        return obj
    }

    private func send(_ req: URLRequest, body: Data? = nil, file: URL? = nil, progress: @escaping (Double) -> Void = { _ in }) async throws -> [String: Any] {
        let delegate = UploadProgress(progress)
        let (data, r): (Data, URLResponse)
        if let file { (data, r) = try await URLSession.shared.upload(for: req, fromFile: file, delegate: delegate) }
        else { (data, r) = try await URLSession.shared.upload(for: req, from: body ?? Data(), delegate: delegate) }
        let code = (r as? HTTPURLResponse)?.statusCode ?? 0
        let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        guard (200..<300).contains(code) else { throw CloudError.message(Self.errorText(obj, code)) }
        return obj
    }

    private static func errorText(_ obj: [String: Any], _ code: Int) -> String {
        if let s = obj["error_summary"] as? String { return "Failed uploading: \(s)" }
        if let e = obj["error"] as? [String: Any], let m = e["message"] as? String { return "Failed uploading: \(m)" }
        if let d = obj["data"] as? [String: Any], let m = d["error"] as? String { return "Failed uploading: \(m)" }
        return "Failed uploading (HTTP \(code))."
    }

    private static func form(_ url: String, _ body: [String: String]) async throws -> [String: Any] {
        var req = URLRequest(url: URL(string: url)!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = body.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .s3Unreserved) ?? $0.value)" }
            .joined(separator: "&").data(using: .utf8)
        let (data, _) = try await URLSession.shared.data(for: req)
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func multipart(file: URL, field: String) throws -> (Data, String) {
        let b = "ledge-\(UUID().uuidString)"
        var d = Data()
        d.append("--\(b)\r\nContent-Disposition: form-data; name=\"\(field)\"; filename=\"\(file.lastPathComponent)\"\r\nContent-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        d.append(try Data(contentsOf: file))
        d.append("\r\n--\(b)--\r\n".data(using: .utf8)!)
        return (d, "multipart/form-data; boundary=\(b)")
    }

    private static func related(meta: [String: Any], file: URL) throws -> (Data, String) {
        let b = "ledge-\(UUID().uuidString)"
        var d = Data()
        d.append("--\(b)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".data(using: .utf8)!)
        d.append(try JSONSerialization.data(withJSONObject: meta))
        d.append("\r\n--\(b)\r\nContent-Type: application/octet-stream\r\n\r\n".data(using: .utf8)!)
        d.append(try Data(contentsOf: file))
        d.append("\r\n--\(b)--\r\n".data(using: .utf8)!)
        return (d, "multipart/related; boundary=\(b)")
    }

    static func randomString(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return String((0..<n).map { _ in chars.randomElement()! })
    }
}

extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension String {
    /// Dropbox-API-Arg must be ASCII: non-ASCII characters as \u escapes.
    var asciiEscaped: String {
        unicodeScalars.map { $0.isASCII ? String($0) : String(format: "\\u%04x", $0.value) }.joined()
    }
}

/// One-shot HTTP listener on localhost for the OAuth redirect.
final class LoopbackListener {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "ledge.oauth.loopback")
    private var continuation: CheckedContinuation<[String: String], Error>?

    init(port: UInt16) throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        listener = try NWListener(using: params)
    }

    func waitForRedirect(timeout: TimeInterval) async throws -> [String: String] {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<[String: String], Error>) in
            continuation = c
            listener.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
            listener.stateUpdateHandler = { [weak self] st in
                if case .failed(let e) = st { self?.finish(.failure(e)) }
            }
            listener.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.finish(.failure(CloudError.message("Sign-in timed out. Please try again.")))
            }
        }
    }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, _ in
            let request = String(decoding: data ?? Data(), as: UTF8.self)
            let path = request.split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            guard path.hasPrefix("/?") || path.contains("code=") || path.contains("error=") else {
                conn.send(content: Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n".utf8), completion: .contentProcessed { _ in conn.cancel() })
                return
            }
            var params: [String: String] = [:]
            for item in URLComponents(string: "http://localhost\(path)")?.queryItems ?? [] { params[item.name] = item.value ?? "" }
            let html = "<html><body style='font:15px -apple-system;text-align:center;padding-top:80px'>You can close this tab and return to \(L.app).</body></html>"
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(html.utf8.count)\r\nConnection: close\r\n\r\n\(html)"
            conn.send(content: Data(resp.utf8), completion: .contentProcessed { _ in conn.cancel() })
            self?.queue.async { self?.finish(.success(params)) }
        }
    }

    private func finish(_ r: Result<[String: String], Error>) {
        guard let c = continuation else { return }
        continuation = nil
        listener.cancel()
        c.resume(with: r)
    }
}

extension Double {
    /// Avoids dividing by zero for empty files.
    var nonZero: Double { self > 0 ? self : 1 }
}
