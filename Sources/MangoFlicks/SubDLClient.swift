import Foundation

// SubDL search, modelled on the SubDL provider in GetSubtitle
// (https://github.com/fpenguin/getsubtitle, MIT License, © 2026 David Hahn).

/// Searches SubDL (subdl.com) by TMDb ID. Free API keys come from subdl.com/panel.
struct SubDLClient {
    let apiKey: String
    static let api = "https://api.subdl.com/api/v1/subtitles"
    static let downloadBase = "https://dl.subdl.com"

    enum SubDLError: LocalizedError {
        case missingKey, needsMatch, failed(String)
        var errorDescription: String? {
            switch self {
            case .missingKey: return "Add your SubDL key in Settings ▸ Subtitles."
            case .needsMatch: return "Match this video on TMDb first, so SubDL knows which film or episode it is."
            case .failed(let m): return "SubDL: \(m)"
            }
        }
    }

    static let subtitleExtensions: Set<String> = ["srt", "ass", "ssa", "vtt", "sub"]

    func search(for m: VideoMetadata, languages: String) async throws -> [SubtitleResult] {
        guard !apiKey.isEmpty else { throw SubDLError.missingKey }
        guard let id = m.tmdbID else { throw SubDLError.needsMatch }
        var comps = URLComponents(string: Self.api)!
        var q: [String: String] = [
            "api_key": apiKey,
            "tmdb_id": String(id),
            "languages": languages.uppercased(),
            "subs_per_page": "30",
            "releases": "1",
            "hi": "1",
            "unpack": "1",
        ]
        if m.kind == .tvShow {
            q["type"] = "tv"
            q["season_number"] = String(m.season)
            q["episode_number"] = String(m.episode)
        } else {
            q["type"] = "movie"
        }
        comps.queryItems = q.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        var req = URLRequest(url: comps.url!)
        req.setValue("MangoFlicks", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 30
        let (data, _) = try await URLSession.shared.data(for: req)
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        if (json["status"] as? Bool) == false {
            throw SubDLError.failed(json["error"] as? String ?? json["message"] as? String ?? "unknown error")
        }
        let items = (json["subtitles"] as? [[String: Any]]) ?? (json["results"] as? [[String: Any]]) ?? []

        // With unpack=1, season packs list their individual files; keep only this episode's.
        var flat: [[String: Any]] = []
        for item in items {
            guard let files = item["unpack_files"] as? [[String: Any]], !files.isEmpty else { flat.append(item); continue }
            for file in files {
                if m.kind == .tvShow {
                    if let ep = Self.int(file["episode"] ?? item["episode"]), ep != m.episode { continue }
                    if let se = Self.int(file["season"] ?? item["season"]), se != m.season { continue }
                }
                flat.append(item.merging(file) { _, new in new })
            }
        }

        return flat.compactMap { item in
            guard let raw = item["url"] as? String, !raw.isEmpty else { return nil }
            let url = raw.hasPrefix("http") ? URL(string: raw)
                : URL(string: Self.downloadBase + (raw.hasPrefix("/") ? raw : "/" + raw))
            guard let url else { return nil }
            let name = item["name"] as? String ?? ""
            let format = ((item["format"] as? String) ?? (name as NSString).pathExtension).lowercased()
            // Whole archives (.zip, .rar) are skipped; only single subtitle files can be added.
            guard Self.subtitleExtensions.contains(format.isEmpty ? "srt" : format) else { return nil }
            let lang = (item["lang"] as? String) ?? (item["language"] as? String) ?? ""
            return SubtitleResult(
                id: "sd-" + url.absoluteString,
                provider: .subdl,
                downloadURL: url,
                format: format.isEmpty ? "srt" : format,
                language: Languages.alpha2(Languages.alpha3(lang) ?? lang.lowercased()),
                release: item["release_name"] as? String ?? name,
                downloads: Self.int(item["download_count"]) ?? 0,
                hearingImpaired: (item["hi"] as? Bool) ?? ((item["hi"] as? Int) == 1),
                hashMatch: false,
                fileName: name.isEmpty ? "subtitle.\(format)" : name
            )
        }
    }

    func download(_ result: SubtitleResult, baseName: String, into folder: URL) async throws -> URL {
        guard let link = result.downloadURL else { throw SubDLError.failed("no download link") }
        var req = URLRequest(url: link)
        req.setValue("MangoFlicks", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else {
            throw SubDLError.failed("download failed")
        }
        if data.starts(with: [0x50, 0x4B]) { throw SubDLError.failed("this result is a ZIP archive; choose another") }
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

    private static func int(_ v: Any?) -> Int? {
        if let i = v as? Int { return i }
        if let s = v as? String { return Int(s) }
        return nil
    }
}

/// Web pages to search by hand when the APIs come up empty (idea from GetSubtitle's manual-search tabs).
enum ManualSubtitleSearch {
    static func links(for m: VideoMetadata, languages: [String]) -> [(String, URL)] {
        let name = m.kind == .tvShow ? "\(m.showName) \(m.episodeID)" : "\(m.title) \(m.year)"
        let q = name.trimmingCharacters(in: .whitespaces)
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }
        var out: [(String, URL)] = [
            ("Google", URL(string: "https://www.google.com/search?q=\(enc(q + " subtitles srt"))")!),
            ("SubDL", URL(string: "https://subdl.com/search/\(enc(m.kind == .tvShow ? m.showName : m.title))")!),
            ("Podnapisi", URL(string: "https://www.podnapisi.net/subtitles/search/?keywords=\(enc(m.kind == .tvShow ? m.showName : m.title))")!),
        ]
        if m.kind == .tvShow {
            out.append(("Addic7ed", URL(string: "https://www.addic7ed.com/search.php?search=\(enc(q))")!))
        }
        if languages.contains("ja") { out.append(("Jimaku (Japanese)", URL(string: "https://jimaku.cc/search?q=\(enc(m.title))")!)) }
        if languages.contains("zh") { out.append(("ASSRT (Chinese)", URL(string: "https://2.assrt.net/sub/?searchword=\(enc(m.title))")!)) }
        if languages.contains("ko") { out.append(("GOM Lab (Korean)", URL(string: "https://www.gomlab.com/en/subtitle-home")!)) }
        if languages.contains("es") { out.append(("Subdivx (Spanish)", URL(string: "https://www.subdivx.com/")!)) }
        return out
    }
}
