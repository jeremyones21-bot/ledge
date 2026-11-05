import AppKit
import CryptoKit
import Security

// MARK: - Services

/// Cloud services that turn shelf items into a shareable link (Settings › Cloud Sharing).
enum CloudService: String, CaseIterable, Codable, Identifiable {
    case icloud, s3, dropbox, googleDrive, oneDrive, imgur
    var id: String { rawValue }
    var title: String {
        switch self {
        case .icloud: "iCloud"
        case .s3: "Amazon S3"
        case .dropbox: "Dropbox"
        case .googleDrive: "Google Drive"
        case .oneDrive: "OneDrive"
        case .imgur: "Imgur"
        }
    }
    /// action.*.title
    var actionTitle: String {
        switch self {
        case .icloud: "Copy iCloud Link"
        case .s3: "Copy S3 Link"
        case .dropbox: "Copy Dropbox Link"
        case .googleDrive: "Copy Google Drive Link"
        case .oneDrive: "Copy OneDrive Link"
        case .imgur: "Copy Imgur Link"
        }
    }
    var symbol: String {
        switch self {
        case .icloud: "icloud"
        case .s3: "externaldrive.connected.to.line.below"
        case .dropbox: "shippingbox"
        case .googleDrive: "triangle"
        case .oneDrive: "cloud"
        case .imgur: "photo"
        }
    }

    var isAvailable: Bool {
        switch self {
        case .icloud: return ICloudLinks.isEnabled
        case .s3: return S3Config.load()?.isComplete ?? false
        case .imgur: return !OAuthService.imgur.clientID.isEmpty
        case .dropbox, .googleDrive, .oneDrive: return OAuthService(self)?.isConnected ?? false
        }
    }

    /// Imgur only takes images (settings.cloud.imgur.supported-files.value).
    func accepts(_ items: [ShelfItem]) -> Bool { self != .imgur || items.allSatisfy(\.isImage) }
}

/// Upload progress shown in the shelf (content.share-progress.*).
struct ShareState: Equatable {
    enum Phase: Equatable {
        case preparing, uploading(Double), creatingLink, done(URL), failed(String)
    }
    var service: CloudService
    var phase: Phase
}

enum CloudError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
}

/// Runs a "Copy … Link" action for a shelf: prepare (zip several files), upload, copy the link.
enum CloudShare {
    private static var tasks: [ObjectIdentifier: Task<Void, Never>] = [:]

    /// From a menu: services with a share sheet ask first when "Ask me for each upload" is on.
    static func begin(_ service: CloudService, items: [ShelfItem], shelf: Shelf, window: ShelfWindow?) {
        if ShareOptions.hasSheet(service) && ShareOptions.askEachTime(service) {
            shelf.panel = ActionPanel(kind: .share(service), items: items)
            window?.orderFrontRegardless()
            window?.makeKey()
        } else {
            start(service, items: items, shelf: shelf, options: ShareOptions.defaults(service))
        }
    }

    static func start(_ service: CloudService, items: [ShelfItem], shelf: Shelf, options: ShareOptions = ShareOptions()) {
        let urls = items.compactMap(\.url)
        guard !urls.isEmpty else {
            shelf.share = ShareState(service: service, phase: .failed("Could not correctly process the files to upload. If this issue persists, please contact the developer."))
            return
        }
        Prefs.noteRecentAction("cloud_\(service.rawValue)")
        shelf.share = ShareState(service: service, phase: .preparing)
        let key = ObjectIdentifier(shelf)
        tasks[key]?.cancel()
        tasks[key] = Task.detached(priority: .userInitiated) {
            do {
                if service == .imgur {
                    // Imgur takes images one by one; the links go on the clipboard together.
                    var links: [String] = []
                    for (i, u) in urls.enumerated() {
                        let r = try await OAuthService.imgur.imgurUpload(u, progress: { p in
                            Task { @MainActor in shelf.share?.phase = .uploading((Double(i) + p) / Double(urls.count)) }
                        })
                        await MainActor.run { UploadHistory.add(r) }
                        links.append(r.url.absoluteString)
                    }
                    let all = links
                    await MainActor.run {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(all.joined(separator: "\n"), forType: .string)
                        shelf.share = ShareState(service: service, phase: .done(URL(string: all[0])!))
                    }
                    return
                }
                // One file goes up as is; several files or a folder go up as one ZIP archive
                // (cloud-share.row.create-zip), unless ZIP is off: then the files go into a new
                // folder and the folder is shared.
                var file = urls[0]
                var isDir: ObjCBool = false
                FileManager.default.fileExists(atPath: file.path, isDirectory: &isDir)
                let asFolder = urls.count > 1 && !options.zip && ShareOptions.supportsFolder(service) && !isDir.boolValue
                    && urls.allSatisfy { u in var d: ObjCBool = false; FileManager.default.fileExists(atPath: u.path, isDirectory: &d); return !d.boolValue }
                if !asFolder && (urls.count > 1 || isDir.boolValue) {
                    let name = urls.count == 1 ? urls[0].lastPathComponent : "Archive"
                    file = try Operations.zip(urls, name: name, password: "", in: Dirs.temp("Archives"))
                }
                try Task.checkCancellation()
                let progress: (Double) -> Void = { p in
                    Task { @MainActor in if shelf.share?.service == service { shelf.share?.phase = .uploading(p) } }
                }
                let creating: () -> Void = {
                    Task { @MainActor in shelf.share?.phase = .creatingLink }
                }
                let result: UploadRecord
                switch service {
                case .icloud: result = try await ICloudLinks.upload(file, progress: progress, creatingLink: creating)
                case .s3: result = try await S3Client.upload(file, progress: progress, creatingLink: creating)
                case .imgur:
                    result = try await OAuthService.imgur.imgurUpload(file, progress: progress)
                case .dropbox, .googleDrive, .oneDrive:
                    result = try await OAuthService(service)!.upload(asFolder ? urls : [file], asFolder: asFolder, options: options,
                                                                     progress: progress, creatingLink: creating)
                }
                await MainActor.run {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(result.url.absoluteString, forType: .string)
                    UploadHistory.add(result)
                    shelf.share = ShareState(service: service, phase: .done(result.url))
                    InstantActions.closeAfterUpload(shelf)
                }
            } catch is CancellationError {
                await MainActor.run { shelf.share = nil }
            } catch {
                await MainActor.run {
                    shelf.share = ShareState(service: service, phase: .failed(error.localizedDescription))
                }
            }
        }
    }

    static func cancel(_ shelf: Shelf) {
        tasks[ObjectIdentifier(shelf)]?.cancel()
        tasks[ObjectIdentifier(shelf)] = nil
        shelf.share = nil
    }
}

// MARK: - Upload history (menu.item.share-history)

struct UploadRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var service: CloudService
    var url: URL
    var title: String
    var date = Date()
    /// What "Delete & Revoke" removes: the S3 object key, or the file in iCloud Drive.
    var s3Key: String?
    var icloudPath: String?
    /// Dropbox path, Google Drive / OneDrive item id, or Imgur delete hash.
    var remoteID: String?
    var expires: Date?
}

enum UploadHistory {
    private static let key = "UploadHistory"
    static var all: [UploadRecord] {
        guard let d = UserDefaults.standard.data(forKey: key),
              let r = try? JSONDecoder().decode([UploadRecord].self, from: d) else { return [] }
        return r
    }
    static func save(_ r: [UploadRecord]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(Array(r.prefix(30))), forKey: key)
    }
    static func add(_ r: UploadRecord) { save([r] + all) }
    static func remove(_ r: UploadRecord) { save(all.filter { $0.id != r.id }) }

    /// Delete & Revoke: removes the uploaded copy, which makes the link stop working.
    static func revoke(_ r: UploadRecord) async throws {
        switch r.service {
        case .s3:
            if let k = r.s3Key { try await S3Client.delete(key: k) }
        case .icloud:
            if let p = r.icloudPath { try FileManager.default.removeItem(atPath: p) }
        case .dropbox, .googleDrive, .oneDrive, .imgur:
            if let id = r.remoteID { try await OAuthService(r.service)!.delete(id) }
        }
        remove(r)
    }
}

// MARK: - iCloud

enum ICloudLinks {
    static var drive: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
    }
    static var folder: URL { drive.appendingPathComponent(L.app, isDirectory: true) }

    /// services.icloud.enabled-description / disabled-description
    static var isEnabled: Bool {
        FileManager.default.ubiquityIdentityToken != nil || FileManager.default.fileExists(atPath: drive.path)
    }

    static func upload(_ file: URL, progress: @escaping (Double) -> Void, creatingLink: @escaping () -> Void) async throws -> UploadRecord {
        guard isEnabled else {
            throw CloudError.message("It seems that iCloud Drive is not enabled or disabled for \(L.app).")
        }
        let fm = FileManager.default
        let dir = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do { try fm.createDirectory(at: dir, withIntermediateDirectories: true) } catch {
            throw CloudError.message("Failed to create directory in iCloud Drive. Please check if your account has sufficient rights.")
        }
        let dest = dir.appendingPathComponent(file.lastPathComponent)
        try fm.copyItem(at: file, to: dest)
        // Wait for iCloud to finish uploading (up to 10 minutes).
        let start = Date()
        while true {
            try Task.checkCancellation()
            let v = try? dest.resourceValues(forKeys: [.ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey, .ubiquitousItemUploadingErrorKey])
            if let e = v?.ubiquitousItemUploadingError { throw CloudError.message(e.localizedDescription) }
            if v?.ubiquitousItemIsUploaded == true { break }
            let elapsed = Date().timeIntervalSince(start)
            if elapsed > 600 {
                throw CloudError.message("Failed to upload file to iCloud. Please check your internet connection and try again.")
            }
            // macOS doesn't report a percentage for iCloud Drive files; show time-based progress.
            progress(min(0.95, elapsed / (elapsed + 4)))
            try await Task.sleep(nanoseconds: 500_000_000)
        }
        creatingLink()
        var expiration: NSDate?
        let url: URL
        do { url = try fm.url(forPublishingUbiquitousItemAt: dest, expiration: &expiration) } catch {
            throw CloudError.message("Failed preparing upload to iCloud: \(error.localizedDescription)")
        }
        return UploadRecord(service: .icloud, url: url, title: file.lastPathComponent, icloudPath: dir.path,
                            expires: expiration as Date?)
    }
}

// MARK: - S3

enum S3Provider: String, Codable, CaseIterable, Identifiable {
    case aws, other
    var id: String { rawValue }
    /// service.s3.provider.*
    var title: String { self == .aws ? "Amazon S3" : "S3-Compatible Provider" }
}

enum S3ACL: String, Codable, CaseIterable, Identifiable {
    case privateACL = "private", publicRead = "public-read", publicReadWrite = "public-read-write",
         authenticatedRead = "authenticated-read", awsExecRead = "aws-exec-read",
         bucketOwnerRead = "bucket-owner-read", bucketOwnerFullControl = "bucket-owner-full-control"
    var id: String { rawValue }
}

/// Presigned link lifetimes (S3 allows up to 7 days).
enum S3Expiration: Int, Codable, CaseIterable, Identifiable {
    case hour = 3600, sixHours = 21600, day = 86400, threeDays = 259200, week = 604800
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .hour: "1 hour"
        case .sixHours: "6 hours"
        case .day: "1 day"
        case .threeDays: "3 days"
        case .week: "7 days"
        }
    }
}

struct S3Config: Codable, Equatable {
    var provider: S3Provider = .aws
    var accessKey = ""
    var bucket = ""
    var region = "us-east-1"
    /// S3-compatible: the full endpoint URL including the bucket (service.s3.credentials.endoint.footnote-content).
    var endpoint = ""
    /// Link Options
    var presign = true
    var expiration: S3Expiration = .week
    var applyACL = false
    var acl: S3ACL = .publicRead
    var skipSheet = true
    /// File Path, with {uuid}, {date} and {filename} tokens (service.s3.upload-options.*).
    var path = "{uuid}/{filename}"

    var secret: String { Keychain.get("s3-secret") ?? "" }

    var isComplete: Bool {
        !accessKey.isEmpty && !secret.isEmpty && !bucket.isEmpty && !region.isEmpty
            && (provider == .aws || URL(string: endpoint)?.host != nil)
    }

    func validationError(secret: String) -> String? {
        if accessKey.isEmpty { return "Missing S3 access key." }
        if secret.isEmpty { return "Missing S3 secret key." }
        if bucket.isEmpty { return "Missing S3 bucket name." }
        if region.isEmpty { return "Missing S3 region." }
        if provider == .other {
            if endpoint.isEmpty { return "Endpoint is missing for the S3-compatible provider." }
            if URL(string: endpoint)?.host == nil { return "Invalid S3-compatible endpoint. Please enter a complete and valid URL." }
        }
        if S3Config.invalidPath(path) {
            return "The upload path must be a valid format. It should not start with a slash (/), contain double slashes (//), or include unsupported characters like ?, *, or \\. Avoid leading and trailing spaces."
        }
        return nil
    }

    static func invalidPath(_ p: String) -> Bool {
        p.hasPrefix("/") || p.contains("//") || p.contains("?") || p.contains("*") || p.contains("\\")
            || p != p.trimmingCharacters(in: .whitespaces) || p.isEmpty
    }

    static func load() -> S3Config? {
        guard let d = UserDefaults.standard.data(forKey: "S3Configuration") else { return nil }
        return try? JSONDecoder().decode(S3Config.self, from: d)
    }
    func save() { UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: "S3Configuration") }
    static func disable() {
        UserDefaults.standard.removeObject(forKey: "S3Configuration")
        Keychain.delete("s3-secret")
    }

    /// Object URL for a key (virtual-hosted style on AWS; the endpoint as given otherwise).
    func objectURL(_ key: String) -> URL {
        let escaped = key.split(separator: "/").map {
            String($0).addingPercentEncoding(withAllowedCharacters: .s3Unreserved) ?? String($0)
        }.joined(separator: "/")
        if provider == .aws {
            return URL(string: "https://\(bucket).s3.\(region).amazonaws.com/\(escaped)")!
        }
        var base = endpoint
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: "\(base)/\(escaped)")!
    }

    func objectKey(for filename: String) -> String {
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        return path.replacingOccurrences(of: "{uuid}", with: UUID().uuidString)
            .replacingOccurrences(of: "{date}", with: df.string(from: Date()))
            .replacingOccurrences(of: "{filename}", with: filename)
    }
}

extension CharacterSet {
    static let s3Unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
}

/// Minimal S3 client: Signature Version 4 PUT / DELETE and presigned GET.
enum S3Client {
    static func upload(_ file: URL, progress: @escaping (Double) -> Void, creatingLink: @escaping () -> Void,
                       config: S3Config? = nil) async throws -> UploadRecord {
        guard let c = config ?? S3Config.load(), c.isComplete else {
            throw CloudError.message("Could not obtain the credentials. Please re-enter your AWS credentials in \(L.app)'s settings.")
        }
        let key = c.objectKey(for: file.lastPathComponent)
        let url = c.objectURL(key)
        if ShelfItem.diskSize(file) > 64 * 1024 * 1024 {
            try await multipart(file, url: url, config: c, progress: progress)
            creatingLink()
            let link = c.presign ? presign(url, config: c, expires: c.expiration.rawValue) : url
            return UploadRecord(service: .s3, url: link, title: file.lastPathComponent, s3Key: key,
                                expires: c.presign ? Date().addingTimeInterval(TimeInterval(c.expiration.rawValue)) : nil)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "PUT"
        var headers: [String: String] = [:]
        if c.applyACL { headers["x-amz-acl"] = c.acl.rawValue }
        if let type = (try? file.resourceValues(forKeys: [.contentTypeKey]))?.contentType?.preferredMIMEType {
            headers["content-type"] = type
        }
        sign(&req, config: c, headers: headers, payloadHash: "UNSIGNED-PAYLOAD")
        let delegate = UploadProgress(progress)
        let (_, response) = try await URLSession.shared.upload(for: req, fromFile: file, delegate: delegate)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            throw CloudError.message("Failed uploading (HTTP \(code)).")
        }
        creatingLink()
        let link = c.presign ? presign(url, config: c, expires: c.expiration.rawValue) : url
        return UploadRecord(service: .s3, url: link, title: file.lastPathComponent, s3Key: key,
                            expires: c.presign ? Date().addingTimeInterval(TimeInterval(c.expiration.rawValue)) : nil)
    }

    /// Multipart upload in 16 MB parts; aborted if cancelled or failed.
    private static func multipart(_ file: URL, url: URL, config c: S3Config, progress: @escaping (Double) -> Void) async throws {
        func signed(_ u: URL, _ method: String, headers: [String: String] = [:]) -> URLRequest {
            var r = URLRequest(url: u)
            r.httpMethod = method
            sign(&r, config: c, headers: headers, payloadHash: "UNSIGNED-PAYLOAD")
            return r
        }
        func with(_ q: [URLQueryItem]) -> URL {
            var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            comps.queryItems = q
            return comps.url!
        }
        var initHeaders: [String: String] = [:]
        if c.applyACL { initHeaders["x-amz-acl"] = c.acl.rawValue }
        let (initData, initResp) = try await URLSession.shared.data(for: signed(with([URLQueryItem(name: "uploads", value: "")]), "POST", headers: initHeaders))
        guard (initResp as? HTTPURLResponse)?.statusCode == 200,
              let uploadID = xmlValue("UploadId", in: initData) else {
            throw CloudError.message("Failed uploading (HTTP \((initResp as? HTTPURLResponse)?.statusCode ?? 0)).")
        }
        let abort = { _ = try? await URLSession.shared.data(for: signed(with([URLQueryItem(name: "uploadId", value: uploadID)]), "DELETE")) }
        do {
            let size = ShelfItem.diskSize(file)
            let part = 16 * 1024 * 1024
            let h = try FileHandle(forReadingFrom: file)
            defer { try? h.close() }
            var etags: [String] = []
            var offset: Int64 = 0
            var n = 1
            while offset < size {
                try Task.checkCancellation()
                let data = try h.read(upToCount: part) ?? Data()
                let u = with([URLQueryItem(name: "partNumber", value: String(n)), URLQueryItem(name: "uploadId", value: uploadID)])
                let base = offset
                let (_, r) = try await URLSession.shared.upload(for: signed(u, "PUT"), from: data, delegate: UploadProgress { p in
                    progress((Double(base) + p * Double(data.count)) / Double(size))
                })
                guard let http = r as? HTTPURLResponse, http.statusCode == 200, let etag = http.value(forHTTPHeaderField: "ETag") else {
                    throw CloudError.message("Failed uploading (HTTP \((r as? HTTPURLResponse)?.statusCode ?? 0)).")
                }
                etags.append(etag)
                offset += Int64(data.count)
                n += 1
            }
            let xml = "<CompleteMultipartUpload>" + etags.enumerated().map {
                "<Part><PartNumber>\($0.offset + 1)</PartNumber><ETag>\($0.element)</ETag></Part>"
            }.joined() + "</CompleteMultipartUpload>"
            var done = signed(with([URLQueryItem(name: "uploadId", value: uploadID)]), "POST", headers: ["content-type": "application/xml"])
            done.httpBody = Data(xml.utf8)
            let (body, r) = try await URLSession.shared.data(for: done)
            guard (r as? HTTPURLResponse)?.statusCode == 200, xmlValue("Error", in: body) == nil,
                  !String(decoding: body, as: UTF8.self).contains("<Error>") else {
                throw CloudError.message("Failed uploading (multipart completion).")
            }
        } catch {
            await abort()
            throw error
        }
    }

    private static func xmlValue(_ tag: String, in data: Data) -> String? {
        let s = String(decoding: data, as: UTF8.self)
        guard let a = s.range(of: "<\(tag)>"), let b = s.range(of: "</\(tag)>", range: a.upperBound..<s.endIndex) else { return nil }
        return String(s[a.upperBound..<b.lowerBound])
    }

    static func delete(key: String, config: S3Config? = nil) async throws {
        guard let c = config ?? S3Config.load() else { return }
        var req = URLRequest(url: c.objectURL(key))
        req.httpMethod = "DELETE"
        sign(&req, config: c, headers: [:], payloadHash: sha256Hex(Data()))
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw CloudError.message("The entry has been removed from the list but the deletion on S3 has failed. In order to delete it there, please login to the S3 Console and manually remove the object.")
        }
    }

    /// Test Credentials: uploads a small file and deletes it (service.s3.credentials.smoke-run.*).
    static func smokeTest(_ c: S3Config) async -> (ok: Bool, title: String, message: String?) {
        let f = Dirs.temp("S3").appendingPathComponent("\(L.app.lowercased())-test-\(UUID().uuidString.prefix(8)).txt")
        try? "\(L.app) credentials test".write(to: f, atomically: true, encoding: .utf8)
        var test = c
        test.path = "{filename}"
        test.applyACL = false
        let compat = c.provider == .other
        do {
            let r = try await upload(f, progress: { _ in }, creatingLink: {}, config: test)
            do { try await delete(key: r.s3Key ?? f.lastPathComponent, config: test) } catch {
                return (true, "Could not delete test file",
                        "Deleting files from this bucket does not work with these credentials. You can continue to use these credentials but you will not be able to remove uploaded files.")
            }
            return (true, "Your credentials are working!", nil)
        } catch {
            let msg = compat
                ? "\(L.app) was not able to upload a test file with these credentials to the bucket.\n\nDouble check your entered credentials, bucket, region & endpoint and try again.\n\nNote: The endpoint must include the bucket name and the region (if applicable)."
                : "\(L.app) was not able to upload a test file with these credentials to the bucket.\n\nDouble check your entered credentials, bucket & region and try again."
            return (false, "Could not upload the test file", msg + "\n\n(\(error.localizedDescription))")
        }
    }

    // MARK: Signature V4

    /// Fixed clock for checking the signer against AWS's published examples.
    static var testDate: Date?
    static var testSecret: String?

    private static func amzDates() -> (String, String) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let stamp = f.string(from: testDate ?? Date())
        return (stamp, String(stamp.prefix(8)))
    }

    /// Query parameters sorted and encoded the way SigV4 wants ("uploads" becomes "uploads=").
    private static func canonicalQuery(_ url: URL) -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let enc: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .s3Unreserved) ?? $0 }
        return items.map { (enc($0.name), enc($0.value ?? "")) }.sorted { $0 < $1 }.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
    }

    private static func canonicalPath(_ url: URL) -> String {
        let p = url.path(percentEncoded: true)
        return p.isEmpty ? "/" : p
    }

    static func sign(_ req: inout URLRequest, config c: S3Config, headers extra: [String: String], payloadHash: String) {
        guard let url = req.url, let host = url.host else { return }
        let (amzDate, day) = amzDates()
        var headers = extra
        headers["host"] = host + (url.port.map { ":\($0)" } ?? "")
        headers["x-amz-date"] = amzDate
        headers["x-amz-content-sha256"] = payloadHash
        let names = headers.keys.map { $0.lowercased() }.sorted()
        let canonicalHeaders = names.map { "\($0):\(headers[$0]!.trimmingCharacters(in: .whitespaces))\n" }.joined()
        let signed = names.joined(separator: ";")
        let canonical = [req.httpMethod ?? "GET", canonicalPath(url), canonicalQuery(url),
                         canonicalHeaders, signed, payloadHash].joined(separator: "\n")
        let scope = "\(day)/\(c.region)/s3/aws4_request"
        let toSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(Data(canonical.utf8))].joined(separator: "\n")
        let sig = signature(toSign, day: day, config: c)
        for (k, v) in headers where k != "host" { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("AWS4-HMAC-SHA256 Credential=\(c.accessKey)/\(scope), SignedHeaders=\(signed), Signature=\(sig)",
                     forHTTPHeaderField: "Authorization")
    }

    static func presign(_ url: URL, config c: S3Config, expires: Int) -> URL {
        let (amzDate, day) = amzDates()
        let scope = "\(day)/\(c.region)/s3/aws4_request"
        let host = url.host! + (url.port.map { ":\($0)" } ?? "")
        let q: [(String, String)] = [
            ("X-Amz-Algorithm", "AWS4-HMAC-SHA256"),
            ("X-Amz-Credential", "\(c.accessKey)/\(scope)"),
            ("X-Amz-Date", amzDate),
            ("X-Amz-Expires", String(expires)),
            ("X-Amz-SignedHeaders", "host"),
        ]
        let enc: (String) -> String = { $0.addingPercentEncoding(withAllowedCharacters: .s3Unreserved)! }
        let query = q.map { (enc($0.0), enc($0.1)) }.sorted { $0.0 < $1.0 }.map { "\($0.0)=\($0.1)" }.joined(separator: "&")
        let canonical = ["GET", canonicalPath(url), query, "host:\(host)\n", "host", "UNSIGNED-PAYLOAD"].joined(separator: "\n")
        let toSign = ["AWS4-HMAC-SHA256", amzDate, scope, sha256Hex(Data(canonical.utf8))].joined(separator: "\n")
        let sig = signature(toSign, day: day, config: c)
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        comps.percentEncodedQuery = query + "&X-Amz-Signature=" + sig
        return comps.url!
    }

    private static func signature(_ toSign: String, day: String, config c: S3Config) -> String {
        func hmac(_ key: Data, _ msg: String) -> Data {
            Data(HMAC<SHA256>.authenticationCode(for: Data(msg.utf8), using: SymmetricKey(data: key)))
        }
        var k = hmac(Data("AWS4\(testSecret ?? c.secret)".utf8), day)
        k = hmac(k, c.region)
        k = hmac(k, "s3")
        k = hmac(k, "aws4_request")
        return hmac(k, toSign).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
}

final class UploadProgress: NSObject, URLSessionTaskDelegate {
    let report: (Double) -> Void
    init(_ r: @escaping (Double) -> Void) { report = r }
    func urlSession(_ s: URLSession, task: URLSessionTask, didSendBodyData _: Int64, totalBytesSent: Int64, totalBytesExpectedToSend: Int64) {
        guard totalBytesExpectedToSend > 0 else { return }
        report(Double(totalBytesSent) / Double(totalBytesExpectedToSend))
    }
}

// MARK: - Keychain

enum Keychain {
    private static let service = "com.jeremyjones.ledge"
    static func set(_ value: String, _ account: String) {
        delete(account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecValueData as String: Data(value.utf8)]
        SecItemAdd(q as CFDictionary, nil)
    }
    static func get(_ account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func delete(_ account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}
