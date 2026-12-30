import Foundation

/// Searches and downloads subtitles from Wyzie Subs (sub.wyzie.io). Free keys allow 1,000 requests a day.
struct WyzieClient {
    let apiKey: String
    static let base = "https://sub.wyzie.io"

    enum WyzieError: LocalizedError {
        case missingKey, needsMatch, http(Int, String)
        var errorDescription: String? {
            switch self {
            case .missingKey: return "Add your Wyzie Subs key in Settings ▸ Subtitles."
            case .needsMatch: return "Match this video on TMDb first, so Wyzie Subs knows which film or episode it is."
            case .http(429, _): return "Wyzie Subs daily limit reached (1,000 requests). It resets at 01:00 Swedish time."
            case .http(let code, let message): return message.isEmpty ? "Wyzie Subs request failed (HTTP \(code))." : message
            }
        }
    }

    func search(for m: VideoMetadata, file: URL?, languages: String) async throws -> [SubtitleResult] {
        guard !apiKey.isEmpty else { throw WyzieError.missingKey }
        guard let id = m.tmdbID else { throw WyzieError.needsMatch }
        var comps = URLComponents(string: Self.base + "/search")!
        var items = [URLQueryItem(name: "id", value: String(id)),
                     URLQueryItem(name: "language", value: languages),
                     URLQueryItem(name: "format", value: "srt,ass"),
                     URLQueryItem(name: "source", value: "all"),
                     URLQueryItem(name: "machine", value: "exclude"),
                     URLQueryItem(name: "sort", value: "downloads"),
                     URLQueryItem(name: "limit", value: "100"),
                     URLQueryItem(name: "key", value: apiKey)]
        if m.kind == .tvShow {
            items += [URLQueryItem(name: "season", value: String(m.season)),
                      URLQueryItem(name: "episode", value: String(m.episode))]
        }
        if let file {
            items.append(URLQueryItem(name: "video", value: file.lastPathComponent))
            if let hash = OpenSubtitlesClient.movieHash(file) { items.append(URLQueryItem(name: "hash", value: hash)) }
        }
        comps.queryItems = items
        var req = URLRequest(url: comps.url!)
        req.setValue("MangoFlicks", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 30
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0?["message"] as? String) ?? ($0?["error"] as? String) } ?? ""
            if code == 404 { return [] }
            throw WyzieError.http(code, message)
        }
        guard let list = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return list.compactMap { d in
            guard let link = (d["url"] as? String).flatMap(URL.init(string:)) else { return nil }
            let rawID = d["id"].map { "\($0)" } ?? UUID().uuidString
            let lang = (d["language"] as? String ?? "").split(separator: "-").first.map(String.init) ?? ""
            return SubtitleResult(
                id: "wz-\(rawID)-\(d["source"] as? String ?? "")",
                provider: .wyzie,
                downloadURL: link,
                format: (d["format"] as? String ?? "srt").lowercased(),
                language: lang,
                release: ((d["ai"] as? Bool) == true ? "AI translation · " : "")
                    + (d["release"] as? String ?? (d["fileName"] as? String ?? (d["media"] as? String ?? ""))),
                downloads: d["downloadCount"] as? Int ?? 0,
                hearingImpaired: d["isHearingImpaired"] as? Bool ?? false,
                // Wyzie fills matchedRelease when the release matches the video file name or hash we sent.
                hashMatch: !(d["matchedRelease"] is NSNull || d["matchedRelease"] == nil),
                fileName: d["fileName"] as? String ?? "subtitle"
            )
        }
    }

    func download(_ result: SubtitleResult, baseName: String, into folder: URL) async throws -> URL {
        guard let link = result.downloadURL else { throw WyzieError.http(0, "No download link.") }
        var req = URLRequest(url: link)
        req.setValue("MangoFlicks", forHTTPHeaderField: "User-Agent")
        req.setValue(apiKey, forHTTPHeaderField: "X-Wyzie-Key")
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200, !data.isEmpty else { throw WyzieError.http(code, "") }
        try SubtitleFiles.check(data, name: result.fileName)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let lang = result.language.isEmpty ? "und" : result.language
        let ext = ["srt", "ass", "ssa", "vtt"].contains(result.format) ? result.format : "srt"
        var url = folder.appendingPathComponent("\(baseName).\(lang).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(baseName).\(lang).\(n).\(ext)")
            n += 1
        }
        try data.write(to: url)
        return url
    }
}
