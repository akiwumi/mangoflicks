import Foundation

/// Where a match came from.
enum MetadataSource: String, Codable, CaseIterable, Identifiable {
    case tmdb, tvdb
    var id: String { rawValue }
    var label: String { self == .tmdb ? "TMDb" : "TheTVDB" }
}

enum TVDBError: LocalizedError {
    case missingKey
    case http(Int)
    case notFound(String)

    var errorDescription: String? {
        switch self {
        case .missingKey: return "Add a TheTVDB API key in Settings ▸ Metadata to use TheTVDB."
        case .http(401): return "TheTVDB rejected the API key (or PIN). Check it in Settings ▸ Metadata."
        case .http(let code): return "TheTVDB request failed (HTTP \(code))."
        case .notFound(let what): return "No TheTVDB match for “\(what)”."
        }
    }
}

/// The sign-in token TheTVDB hands out for an API key; it lasts about a month, so it's kept for the session.
private actor TVDBSession {
    static let shared = TVDBSession()
    private var tokens: [String: String] = [:]

    func token(key: String, pin: String, login: () async throws -> String) async throws -> String {
        let id = key + "|" + pin
        if let t = tokens[id] { return t }
        let t = try await login()
        tokens[id] = t
        return t
    }

    func forget() { tokens = [:] }
}

/// TheTVDB API v4 (https://thetvdb.com/api-information): a second source for TV shows, used when TMDb
/// has no match or no episode, and for more artwork. The key lives only in this Mac's settings.
struct TVDBClient {
    let key: String
    var pin: String = AppSettings.tvdbPin
    /// ISO 639-2 language for episode titles and descriptions, e.g. "eng".
    var language: String = Languages.alpha3(String(AppSettings.metadataLanguage.prefix(2))) ?? "eng"

    static let base = "https://api4.thetvdb.com/v4"

    // MARK: Requests

    private struct Envelope<T: Decodable>: Decodable { let data: T? }

    private func login() async throws -> String {
        guard !key.isEmpty else { throw TVDBError.missingKey }
        var request = URLRequest(url: URL(string: Self.base + "/login")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body = ["apikey": key]
        if !pin.isEmpty { body["pin"] = pin }
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw TVDBError.http(code) }
        struct Token: Decodable { let token: String }
        guard let token = try JSONDecoder().decode(Envelope<Token>.self, from: data).data?.token else {
            throw TVDBError.http(401)
        }
        return token
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:], retry: Bool = true) async throws -> T {
        let token = try await TVDBSession.shared.token(key: key, pin: pin, login: login)
        var comps = URLComponents(string: Self.base + path)!
        if !query.isEmpty { comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) } }
        var request = URLRequest(url: comps.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && retry {
            await TVDBSession.shared.forget()
            return try await get(path, query, retry: false)
        }
        guard code == 200 else { throw TVDBError.http(code) }
        guard let value = try JSONDecoder().decode(Envelope<T>.self, from: data).data else { throw TVDBError.http(code) }
        return value
    }

    /// Signs in with the key: used by the Test button in Settings.
    func test() async throws {
        await TVDBSession.shared.forget()
        _ = try await TVDBSession.shared.token(key: key, pin: pin, login: login)
    }

    static func imageURL(_ s: String?) -> URL? {
        guard let s, !s.isEmpty else { return nil }
        if s.hasPrefix("http") { return URL(string: s) }
        return URL(string: "https://artworks.thetvdb.com" + (s.hasPrefix("/") ? s : "/" + s))
    }

    // MARK: Models

    private struct SearchHit: Decodable {
        let tvdbID: String?
        let name: String?
        let year: String?
        let overview: String?
        let imageURL: String?
        enum CodingKeys: String, CodingKey {
            case tvdbID = "tvdb_id", name, year, overview, imageURL = "image_url"
        }
    }
    private struct Named: Decodable { let name: String? }
    private struct SeasonType: Decodable { let type: String? }
    private struct Season: Decodable {
        let id: Int
        let number: Int?
        let image: String?
        let type: SeasonType?
    }
    private struct Series: Decodable {
        let id: Int
        let name: String?
        let image: String?
        let firstAired: String?
        let year: String?
        let overview: String?
        let genres: [Named]?
        let originalNetwork: Named?
        let latestNetwork: Named?
        let seasons: [Season]?
    }
    private struct Translation: Decodable { let name: String?; let overview: String? }
    private struct Episode: Decodable {
        let id: Int
        let name: String?
        let overview: String?
        let aired: String?
        let image: String?
        let number: Int?
        let seasonNumber: Int?
    }
    private struct EpisodePage: Decodable { let episodes: [Episode]? }
    private struct Artwork: Decodable {
        let image: String?
        let thumbnail: String?
        let language: String?
        let type: Int?
        let width: Int?
        let height: Int?
        let score: Double?
    }
    private struct ArtworkList: Decodable { let artworks: [Artwork]? }
    private struct SeasonExtended: Decodable { let artwork: [Artwork]? }

    // MARK: Search and match

    func search(_ query: String, year: String = "") async throws -> [TMDbCandidate] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        var params = ["query": q, "type": "series"]
        if !year.isEmpty { params["year"] = year }
        var hits: [SearchHit] = try await get("/search", params)
        if hits.isEmpty, !year.isEmpty { hits = try await get("/search", ["query": q, "type": "series"]) }
        return hits.prefix(12).compactMap { hit in
            guard let id = Int(hit.tvdbID ?? "") else { return nil }
            return TMDbCandidate(id: id, kind: .tvShow, title: hit.name ?? "?", year: hit.year ?? "",
                                 overview: hit.overview ?? "", posterURL: Self.imageURL(hit.imageURL), source: .tvdb)
        }
    }

    func autoMatch(_ m: VideoMetadata, knownSeriesID: Int? = nil) async throws -> TMDbMatch {
        if let id = knownSeriesID {
            let (meta, found) = try await apply(seriesID: id, to: m)
            return TMDbMatch(metadata: meta, candidates: [], certain: true, showID: id, episodeFound: found)
        }
        let candidates = try await search(m.showName, year: m.year)
        guard let best = candidates.first else { throw TVDBError.notFound(m.showName) }
        let (meta, found) = try await apply(seriesID: best.id, to: m)
        return TMDbMatch(metadata: meta, candidates: candidates,
                         certain: TMDbClient.isCertain(best, among: candidates, query: m.showName, year: m.year),
                         showID: best.id, episodeFound: found)
    }

    /// Fills show and episode details from TheTVDB. Says whether the episode itself was found.
    func apply(seriesID: Int, to m: VideoMetadata) async throws -> (VideoMetadata, Bool) {
        let show: Series = try await get("/series/\(seriesID)/extended", ["short": "true"])
        var out = m
        out.kind = .tvShow
        out.tvdbID = seriesID
        out.showName = show.name ?? m.showName
        out.genre = show.genres?.first?.name ?? out.genre
        out.network = show.originalNetwork?.name ?? show.latestNetwork?.name ?? out.network
        if let y = show.year, !y.isEmpty { out.year = y } else if let d = show.firstAired, d.count >= 4 { out.year = String(d.prefix(4)) }
        if let t: Translation = try? await get("/series/\(seriesID)/translations/\(language)") {
            if let name = t.name, !name.isEmpty { out.showName = name }
            if let o = t.overview, !o.isEmpty { out.overview = o }
        } else if let o = show.overview, !o.isEmpty {
            out.overview = o
        }

        // Season poster (official order), for the artwork style chosen in Settings.
        let season = show.seasons?.first { $0.number == m.season && ($0.type?.type ?? "official") == "official" }
        let seasonPoster = Self.imageURL(season?.image)
        let showPoster = Self.imageURL(show.image)

        var page: EpisodePage? = try? await get("/series/\(seriesID)/episodes/default/\(language)", ["season": String(m.season), "page": "0"])
        if page?.episodes?.isEmpty ?? true {
            page = try? await get("/series/\(seriesID)/episodes/default", ["season": String(m.season), "page": "0"])
        }
        let episode = page?.episodes?.first { $0.seasonNumber == m.season && $0.number == m.episode }
        let still = Self.imageURL(episode?.image)

        switch AppSettings.tvArtStyle {
        case .seasonPoster: out.artworkURL = seasonPoster ?? showPoster ?? out.artworkURL
        case .showPoster: out.artworkURL = showPoster ?? out.artworkURL
        case .episodeStill, .landscape: out.artworkURL = still ?? seasonPoster ?? showPoster ?? out.artworkURL
        }
        if let still { out.backdropURL = still }

        if let ep = episode {
            if let name = ep.name, !name.isEmpty { out.title = name }
            if let o = ep.overview, !o.isEmpty { out.overview = o }
            if let a = ep.aired, a.count >= 4 { out.year = String(a.prefix(4)) }
        }
        return (out, episode != nil)
    }

    // MARK: Artwork

    /// Posters, backgrounds, season posters and the episode still TheTVDB has for a show.
    func artwork(seriesID: Int, season: Int, episode: Int) async throws -> [ArtworkOption] {
        func option(_ a: Artwork, _ kind: ArtworkKind) -> ArtworkOption? {
            guard let full = Self.imageURL(a.image) else { return nil }
            let lang = a.language.flatMap { Languages.alpha2($0) }
            return ArtworkOption(kind: kind, path: full.absoluteString, width: a.width ?? 0, height: a.height ?? 0,
                                 language: lang, remoteURL: full, remoteThumb: Self.imageURL(a.thumbnail), source: "TheTVDB")
        }
        let list: ArtworkList = try await get("/series/\(seriesID)/artworks")
        let art = (list.artworks ?? []).sorted { ($0.score ?? 0) > ($1.score ?? 0) }
        // Artwork types: 2 poster, 3 background, 7 season poster.
        var out = art.filter { $0.type == 2 }.compactMap { option($0, .poster) }
            + art.filter { $0.type == 3 }.compactMap { option($0, .landscape) }

        if let show: Series = try? await get("/series/\(seriesID)/extended", ["short": "true"]),
           let s = show.seasons?.first(where: { $0.number == season && ($0.type?.type ?? "official") == "official" }),
           let ext: SeasonExtended = try? await get("/seasons/\(s.id)/extended") {
            out += (ext.artwork ?? []).filter { $0.type == 7 }
                .sorted { ($0.score ?? 0) > ($1.score ?? 0) }
                .compactMap { option($0, .seasonPoster) }
        }
        if let page: EpisodePage = try? await get("/series/\(seriesID)/episodes/default", ["season": String(season), "page": "0"]),
           let ep = page.episodes?.first(where: { $0.number == episode }), let still = Self.imageURL(ep.image) {
            out.append(ArtworkOption(kind: .episodeStill, path: still.absoluteString, width: 0, height: 0, language: nil,
                                     remoteURL: still, remoteThumb: nil, source: "TheTVDB"))
        }
        return out
    }
}

/// Matches you confirmed or picked, so the same kind of file name gets the same match next time.
enum MatchMemory {
    struct Entry: Codable, Equatable {
        var source: MetadataSource
        var id: Int
        var kind: MediaKind
    }

    private static func norm(_ s: String) -> String {
        s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The file-name pattern for a video: the show name for TV, title and year for films.
    static func key(for url: URL, kind: MediaKind) -> String? {
        let parsed = FilenameParser.parse(url)
        switch kind {
        case .tvShow:
            let show = norm(parsed.showName)
            return show.isEmpty ? nil : "tv:" + show
        case .movie:
            let title = norm(parsed.title)
            return title.isEmpty ? nil : "movie:" + title + (parsed.year.isEmpty ? "" : " " + parsed.year)
        case .homeVideo, .podcast, .education:
            return nil
        }
    }

    private static var all: [String: Entry] {
        get {
            guard let data = UserDefaults.standard.data(forKey: AppSettings.Key.matchCorrections),
                  let dict = try? JSONDecoder().decode([String: Entry].self, from: data) else { return [:] }
            return dict
        }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: AppSettings.Key.matchCorrections) }
    }

    static func lookup(_ url: URL, kind: MediaKind) -> Entry? {
        guard let k = key(for: url, kind: kind) else { return nil }
        return all[k]
    }

    static func remember(_ url: URL, entry: Entry) {
        guard let k = key(for: url, kind: entry.kind) else { return }
        var dict = all
        dict[k] = entry
        all = dict
    }

    static func forgetAll() { all = [:] }
    static var count: Int { all.count }
}
