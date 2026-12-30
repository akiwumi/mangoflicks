import Foundation
import Security

enum OpenSubtitlesError: LocalizedError {
    case missingKey
    case http(Int, String)
    case noLink

    var errorDescription: String? {
        switch self {
        case .missingKey:
            return "Add your OpenSubtitles API key in Settings ▸ Subtitles to search for subtitles."
        case .http(401, _):
            return "OpenSubtitles rejected the API key or login. Check them in Settings ▸ Subtitles."
        case .http(406, let message), .http(429, let message):
            return message.isEmpty ? "OpenSubtitles download limit reached for today. Signing in raises the limit." : message
        case .http(let code, let message):
            return message.isEmpty ? "OpenSubtitles request failed (HTTP \(code))." : message
        case .noLink:
            return "OpenSubtitles didn't return a download link."
        }
    }
}

enum SubtitleProvider: String, CaseIterable, Identifiable {
    case wyzie, subdl, openSubtitles
    var id: String { rawValue }
    var label: String {
        switch self {
        case .wyzie: return "Wyzie Subs"
        case .subdl: return "SubDL"
        case .openSubtitles: return "OpenSubtitles"
        }
    }
}

struct SubtitleResult: Identifiable, Hashable {
    let id: String
    var provider: SubtitleProvider = .openSubtitles
    /// OpenSubtitles file_id.
    var fileID: Int? = nil
    /// Wyzie direct download link.
    var downloadURL: URL? = nil
    var format: String = "srt"
    let language: String // two-letter code (or BCP 47 tag)
    let release: String
    let downloads: Int
    let hearingImpaired: Bool
    let hashMatch: Bool
    let fileName: String
}

/// Searches and downloads subtitles from OpenSubtitles.com (REST API v1).
struct OpenSubtitlesClient {
    let apiKey: String
    static let base = "https://api.opensubtitles.com/api/v1"
    static let userAgent = "MangoFlicks v0.2"

    private static var cachedToken: String?

    private func request(_ path: String, query: [String: String] = [:], body: [String: Any]? = nil,
                         token: String? = nil) async throws -> Data {
        guard !apiKey.isEmpty else { throw OpenSubtitlesError.missingKey }
        var comps = URLComponents(string: Self.base + path)!
        if !query.isEmpty {
            // The API asks for parameters in alphabetical order.
            comps.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        var req = URLRequest(url: comps.url!)
        req.setValue(apiKey, forHTTPHeaderField: "Api-Key")
        req.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
            throw OpenSubtitlesError.http(code, message ?? "")
        }
        return data
    }

    /// Signs in with the username in Settings and the password in the Keychain, if both are set.
    private func token() async -> String? {
        if let t = Self.cachedToken { return t }
        let user = AppSettings.openSubtitlesUser
        guard !user.isEmpty, let password = Keychain.read(account: user) else { return nil }
        guard let data = try? await request("/login", body: ["username": user, "password": password]),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let token = json["token"] as? String else { return nil }
        Self.cachedToken = token
        return token
    }

    static func resetLogin() { cachedToken = nil }

    func search(for job: VideoMetadata, file: URL?, languages: String) async throws -> [SubtitleResult] {
        var q: [String: String] = ["languages": languages]
        if let file, let hash = Self.movieHash(file) { q["moviehash"] = hash }
        if job.kind == .tvShow {
            if let id = job.tmdbID { q["parent_tmdb_id"] = String(id) } else { q["query"] = job.showName }
            q["season_number"] = String(job.season)
            q["episode_number"] = String(job.episode)
        } else {
            if let id = job.tmdbID { q["tmdb_id"] = String(id) } else {
                q["query"] = job.title
                if !job.year.isEmpty { q["year"] = job.year }
            }
        }
        var results = try parse(try await request("/subtitles", query: q))
        if results.isEmpty, q["moviehash"] != nil {
            q["moviehash"] = nil
            results = try parse(try await request("/subtitles", query: q))
        }
        return results.sorted {
            ($0.hashMatch ? 1 : 0, $0.downloads) > ($1.hashMatch ? 1 : 0, $1.downloads)
        }
    }

    private func parse(_ data: Data) throws -> [SubtitleResult] {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["data"] as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let a = item["attributes"] as? [String: Any],
                  let files = a["files"] as? [[String: Any]],
                  let file = files.first,
                  let fileID = file["file_id"] as? Int else { return nil }
            return SubtitleResult(
                id: "os-\(fileID)",
                fileID: fileID,
                language: a["language"] as? String ?? "",
                release: a["release"] as? String ?? (file["file_name"] as? String ?? "Unknown release"),
                downloads: a["download_count"] as? Int ?? 0,
                hearingImpaired: a["hearing_impaired"] as? Bool ?? false,
                hashMatch: a["moviehash_match"] as? Bool ?? false,
                fileName: file["file_name"] as? String ?? "subtitle"
            )
        }
    }

    /// Downloads a subtitle as .srt into `folder` and returns the file.
    func download(_ result: SubtitleResult, baseName: String, into folder: URL) async throws -> URL {
        let auth = await token()
        guard let fileID = result.fileID else { throw OpenSubtitlesError.noLink }
        let data = try await request("/download", body: ["file_id": fileID, "sub_format": "srt"], token: auth)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let link = (json["link"] as? String).flatMap(URL.init(string:)) else { throw OpenSubtitlesError.noLink }
        let (file, response) = try await URLSession.shared.data(from: link)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw OpenSubtitlesError.http(code, "The subtitle download failed (HTTP \(code)).") }
        try SubtitleFiles.check(file, name: result.fileName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lang = result.language.isEmpty ? "und" : result.language
        var url = folder.appendingPathComponent("\(baseName).\(lang).srt")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(baseName).\(lang).\(n).srt")
            n += 1
        }
        try file.write(to: url)
        return url
    }

    /// OpenSubtitles hash: file size plus the 64-bit sums of the first and last 64 KB.
    static func movieHash(_ url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size >= 131_072 else { return nil }
        var hash = size
        func add(_ data: Data) {
            data.withUnsafeBytes { raw in
                for i in stride(from: 0, to: data.count - 7, by: 8) {
                    hash &+= raw.loadUnaligned(fromByteOffset: i, as: UInt64.self).littleEndian
                }
            }
        }
        do {
            try handle.seek(toOffset: 0)
            add(try handle.read(upToCount: 65_536) ?? Data())
            try handle.seek(toOffset: size - 65_536)
            add(try handle.read(upToCount: 65_536) ?? Data())
        } catch { return nil }
        return String(format: "%016llx", hash)
    }

    /// Where downloaded subtitles are kept.
    static var downloadFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangoFlicks/Subtitles", isDirectory: true)
    }
}

/// Minimal Keychain storage for the OpenSubtitles password.
enum Keychain {
    static let service = "app.mangoflicks.opensubtitles"

    static func save(_ password: String, account: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account]
        SecItemDelete(query as CFDictionary)
        guard !password.isEmpty else { return }
        var add = query
        add[kSecValueData as String] = Data(password.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    static func read(account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service,
                                    kSecAttrAccount as String: account,
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
