import Foundation

enum TMDbError: LocalizedError {
    case missingKey
    case http(Int)
    case notFound(String)

    var errorDescription: String? {
        switch self {
        case .missingKey: return "Add a TMDb API key in Settings to look up metadata and artwork."
        case .http(401): return "TMDb rejected the API key. Check it in Settings."
        case .http(let code): return "TMDb request failed (HTTP \(code))."
        case .notFound(let what): return "No TMDb match for “\(what)”. Edit the title and try again."
        }
    }
}

/// Looks up films and TV episodes on The Movie Database (themoviedb.org).
struct TMDbClient {
    let key: String
    var language: String = AppSettings.metadataLanguage

    static let imageBase = "https://image.tmdb.org/t/p/"

    // MARK: Response models

    private struct Genre: Decodable { let name: String }
    private struct Person: Decodable { let name: String; let job: String? }
    private struct Credits: Decodable { let cast: [Person]?; let crew: [Person]? }
    private struct Network: Decodable { let name: String }

    private struct SearchResults<T: Decodable>: Decodable { let results: [T] }
    private struct MovieHit: Decodable {
        let id: Int
        let title: String?
        let releaseDate: String?
        let overview: String?
        let posterPath: String?
    }
    private struct TVHit: Decodable {
        let id: Int
        let name: String?
        let firstAirDate: String?
        let overview: String?
        let posterPath: String?
    }

    private struct MovieDetails: Decodable {
        let title: String
        let releaseDate: String?
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        let genres: [Genre]?
        let credits: Credits?
        let releaseDates: ReleaseDates?
        let tagline: String?
        let productionCompanies: [Network]?
    }

    private struct ReleaseDates: Decodable {
        struct Country: Decodable {
            let iso31661: String
            let releaseDates: [Release]
        }
        struct Release: Decodable { let certification: String? }
        let results: [Country]
    }

    private struct ContentRatings: Decodable {
        struct Country: Decodable {
            let iso31661: String
            let rating: String
        }
        let results: [Country]
    }

    /// Producers, screenwriters and co-directors from a crew list.
    private static func fillCrew(_ m: inout VideoMetadata, crew: [Person]) {
        func names(_ jobs: Set<String>) -> String {
            var seen = Set<String>()
            return crew.filter { jobs.contains($0.job ?? "") }.map(\.name).filter { seen.insert($0).inserted }
                .prefix(6).joined(separator: ", ")
        }
        m[extra: .producers] = names(["Producer"])
        m[extra: .screenwriters] = names(["Screenplay", "Writer", "Teleplay"])
        m[extra: .coDirectors] = names(["Co-Director"])
    }

    /// The first rating for the home country that the TV app knows, else the US one.
    private static func pickRating(_ byCountry: [(String, String)], tv: Bool) -> (String, String)? {
        for country in [RatingTable.homeCountry, "US"] {
            for (iso, cert) in byCountry where iso == country {
                if let e = RatingTable.match(cert, country: country, tv: tv) { return (e.label, country) }
            }
        }
        return nil
    }

    private struct TVDetails: Decodable {
        let name: String
        let firstAirDate: String?
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        let genres: [Genre]?
        let networks: [Network]?
        let tagline: String?
        let productionCompanies: [Network]?
    }

    private struct SeasonDetails: Decodable {
        let posterPath: String?
        let overview: String?
    }

    private struct EpisodeDetails: Decodable {
        let name: String?
        let overview: String?
        let airDate: String?
        let stillPath: String?
        let crew: [Person]?
        let guestStars: [Person]?
    }

    // MARK: Requests

    private func get<T: Decodable>(_ path: String, _ query: [String: String] = [:]) async throws -> T {
        guard !key.isEmpty else { throw TMDbError.missingKey }
        var comps = URLComponents(string: "https://api.themoviedb.org/3" + path)!
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        items.append(URLQueryItem(name: "language", value: language))
        // TMDb offers a short v3 "API key" and a long v4 "Read Access Token"; accept either.
        let isBearer = key.count > 40
        if !isBearer { items.append(URLQueryItem(name: "api_key", value: key)) }
        comps.queryItems = items
        var request = URLRequest(url: comps.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if isBearer { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw TMDbError.http(code) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(T.self, from: data)
    }

    private static func image(_ path: String?, size: String = "original") -> URL? {
        guard let path, !path.isEmpty else { return nil }
        return URL(string: imageBase + size + path)
    }

    private static func year(_ date: String?) -> String {
        guard let date, date.count >= 4 else { return "" }
        return String(date.prefix(4))
    }

    // MARK: Search

    /// Candidate films or shows for a search, best first.
    func search(_ query: String, kind: MediaKind, year: String = "") async throws -> [TMDbCandidate] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        switch kind {
        case .tvShow:
            var params = ["query": q]
            if !year.isEmpty { params["first_air_date_year"] = year }
            var hits: SearchResults<TVHit> = try await get("/search/tv", params)
            if hits.results.isEmpty, !year.isEmpty { hits = try await get("/search/tv", ["query": q]) }
            return hits.results.prefix(12).map {
                TMDbCandidate(id: $0.id, kind: .tvShow, title: $0.name ?? "?", year: Self.year($0.firstAirDate),
                              overview: $0.overview ?? "", posterURL: Self.image($0.posterPath, size: "w185"))
            }
        case .movie, .homeVideo, .podcast, .education:
            var params = ["query": q, "include_adult": AppSettings.includeAdult ? "true" : "false"]
            if !year.isEmpty { params["year"] = year }
            var hits: SearchResults<MovieHit> = try await get("/search/movie", params)
            // Release years in file names are often off by one; retry without the year.
            if hits.results.isEmpty, !year.isEmpty { hits = try await get("/search/movie", ["query": q]) }
            return hits.results.prefix(12).map {
                TMDbCandidate(id: $0.id, kind: .movie, title: $0.title ?? "?", year: Self.year($0.releaseDate),
                              overview: $0.overview ?? "", posterURL: Self.image($0.posterPath, size: "w185"))
            }
        }
    }

    // MARK: Lookup

    /// Searches using the file's guessed title, applies the best match, and says whether
    /// the match is certain enough to process without asking.
    func autoMatch(_ m: VideoMetadata, knownShowID: Int? = nil) async throws -> TMDbMatch {
        if m.kind == .tvShow, let id = knownShowID {
            let (meta, found) = try await applyShow(showID: id, to: m)
            return TMDbMatch(metadata: meta, candidates: [], certain: true, showID: id, episodeFound: found)
        }
        let query = m.kind == .tvShow ? m.showName : m.title
        let candidates = try await search(query, kind: m.kind, year: m.year)
        guard let best = candidates.first else { throw TMDbError.notFound(query) }
        var found = true
        let metadata: VideoMetadata
        if best.kind == .tvShow {
            let shown = try await applyShow(showID: best.id, to: m)
            metadata = shown.0
            found = shown.1
        } else {
            metadata = try await apply(best, to: m)
        }
        return TMDbMatch(metadata: metadata, candidates: candidates,
                         certain: Self.isCertain(best, among: candidates, query: query, year: m.year),
                         showID: best.kind == .tvShow ? best.id : nil, episodeFound: found)
    }

    /// Certain when the top hit's title matches the file, the year agrees (if known),
    /// and no other hit has the same title.
    static func isCertain(_ best: TMDbCandidate, among all: [TMDbCandidate], query: String, year: String) -> Bool {
        func norm(_ s: String) -> String {
            s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
                .components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
        }
        let q = norm(query)
        guard norm(best.title) == q else { return all.count == 1 }
        if !year.isEmpty, let y = Int(year), let by = Int(best.year), abs(y - by) > 1 { return false }
        let sameTitle = all.filter { norm($0.title) == q }
        return sameTitle.count == 1 || !year.isEmpty
    }

    /// Fills metadata from a chosen candidate.
    func apply(_ candidate: TMDbCandidate, to m: VideoMetadata) async throws -> VideoMetadata {
        switch candidate.kind {
        case .tvShow: return try await apply(showID: candidate.id, to: m)
        case .movie, .homeVideo, .podcast, .education: return try await apply(movieID: candidate.id, to: m)
        }
    }

    func apply(movieID: Int, to m: VideoMetadata) async throws -> VideoMetadata {
        let d: MovieDetails = try await get("/movie/\(movieID)", ["append_to_response": "credits,release_dates"])
        var out = m
        out.kind = .movie
        out.title = d.title
        out.year = Self.year(d.releaseDate).isEmpty ? m.year : Self.year(d.releaseDate)
        out.overview = d.overview ?? ""
        out.genre = d.genres?.first?.name ?? ""
        out.cast = (d.credits?.cast ?? []).prefix(8).map(\.name).joined(separator: ", ")
        out.director = (d.credits?.crew ?? []).filter { $0.job == "Director" }.map(\.name).joined(separator: ", ")
        out.network = ""
        out.tmdbID = movieID
        let crew = d.credits?.crew ?? []
        Self.fillCrew(&out, crew: crew)
        out[extra: .tagline] = d.tagline ?? ""
        out[extra: .releaseDate] = d.releaseDate ?? ""
        out[extra: .studio] = (d.productionCompanies ?? []).prefix(4).map(\.name).joined(separator: ", ")
        let certs = (d.releaseDates?.results ?? []).flatMap { c in c.releaseDates.compactMap { r in
            (r.certification ?? "").isEmpty ? nil : (c.iso31661, r.certification!) } }
        if let (label, country) = Self.pickRating(certs, tv: false) {
            out.rating = label; out.ratingCountry = country
        }
        out.backdropURL = Self.image(d.backdropPath, size: "w780")
        let preferred = AppSettings.movieArtStyle == .landscape ? d.backdropPath : d.posterPath
        if let art = Self.image(preferred) ?? Self.image(d.posterPath) { out.artworkURL = art }
        return out
    }

    func apply(showID: Int, to m: VideoMetadata) async throws -> VideoMetadata {
        try await applyShow(showID: showID, to: m).0
    }

    /// TheTVDB id for a TMDb show, so TheTVDB artwork can be offered too.
    func tvdbID(forShow id: Int) async -> Int? {
        struct External: Decodable { let tvdbId: Int? }
        let ext: External? = try? await get("/tv/\(id)/external_ids")
        return ext?.tvdbId
    }

    /// Show and episode details. The Bool says whether TMDb knew the episode itself.
    func applyShow(showID: Int, to m: VideoMetadata) async throws -> (VideoMetadata, Bool) {
        let show: TVDetails = try await get("/tv/\(showID)")
        var out = m
        out.kind = .tvShow
        out.showName = show.name
        out.genre = show.genres?.first?.name ?? ""
        out.network = show.networks?.first?.name ?? ""
        out.overview = show.overview ?? ""
        out.year = Self.year(show.firstAirDate)
        out.tmdbID = showID
        out[extra: .tagline] = show.tagline ?? ""
        out[extra: .studio] = (show.productionCompanies ?? []).prefix(4).map(\.name).joined(separator: ", ")
        if let ratings: ContentRatings = try? await get("/tv/\(showID)/content_ratings"),
           let (label, country) = Self.pickRating(ratings.results.map { ($0.iso31661, $0.rating) }, tv: true) {
            out.rating = label; out.ratingCountry = country
        }

        let season: SeasonDetails? = try? await get("/tv/\(showID)/season/\(m.season)")
        let episode: EpisodeDetails? = try? await get("/tv/\(showID)/season/\(m.season)/episode/\(m.episode)")

        out.backdropURL = Self.image(episode?.stillPath ?? show.backdropPath, size: "w780")
        // Artwork in the style chosen in Settings, falling back to the show poster.
        let preferred: String?
        switch AppSettings.tvArtStyle {
        case .seasonPoster: preferred = season?.posterPath
        case .showPoster: preferred = show.posterPath
        case .episodeStill: preferred = episode?.stillPath ?? show.backdropPath
        case .landscape: preferred = show.backdropPath
        }
        if let art = Self.image(preferred) ?? Self.image(season?.posterPath) ?? Self.image(show.posterPath) {
            out.artworkURL = art
        }

        out[extra: .seasonDescription] = season?.overview ?? ""
        out[extra: .releaseDate] = episode?.airDate ?? show.firstAirDate ?? ""
        if let ep = episode {
            Self.fillCrew(&out, crew: ep.crew ?? [])
            if let name = ep.name, !name.isEmpty { out.title = name }
            if let overview = ep.overview, !overview.isEmpty { out.overview = overview }
            let airYear = Self.year(ep.airDate)
            if !airYear.isEmpty { out.year = airYear }
            out.director = (ep.crew ?? []).filter { $0.job == "Director" }.map(\.name).joined(separator: ", ")
            out.cast = (ep.guestStars ?? []).prefix(6).map(\.name).joined(separator: ", ")
        }
        return (out, episode != nil)
    }

    // MARK: Artwork variations

    private struct ImageList: Decodable {
        let posters: [ImageInfo]?
        let backdrops: [ImageInfo]?
        let stills: [ImageInfo]?
    }
    private struct ImageInfo: Decodable {
        let filePath: String
        let width: Int
        let height: Int
        let iso6391: String?
        let voteAverage: Double?

        enum CodingKeys: String, CodingKey {
            case filePath = "file_path", width, height
            case iso6391 = "iso_639_1", voteAverage = "vote_average"
        }
    }

    private func imageList(_ path: String) async throws -> ImageList {
        // Keep artwork in your metadata language, English, and text-free variants.
        let lang = String(language.prefix(2))
        let langs = Set([lang, "en", "null"]).joined(separator: ",")
        return try await getRaw(path, ["include_image_language": langs])
    }

    /// Every poster, backdrop, season poster and episode still TMDb has for a match.
    func artwork(for m: VideoMetadata) async throws -> [ArtworkOption] {
        guard let id = m.tmdbID else { throw TMDbError.notFound(m.kind == .tvShow ? m.showName : m.title) }
        func options(_ list: [ImageInfo]?, _ kind: ArtworkKind) -> [ArtworkOption] {
            (list ?? [])
                .sorted { ($0.voteAverage ?? 0) > ($1.voteAverage ?? 0) }
                .map { ArtworkOption(kind: kind, path: $0.filePath, width: $0.width, height: $0.height,
                                     language: $0.iso6391) }
        }
        if m.kind == .tvShow {
            async let show = imageList("/tv/\(id)/images")
            async let season = try? imageList("/tv/\(id)/season/\(m.season)/images")
            async let episode = try? imageList("/tv/\(id)/season/\(m.season)/episode/\(m.episode)/images")
            let (s, se, ep) = try await (show, season, episode)
            return options(se?.posters, .seasonPoster) + options(ep?.stills, .episodeStill)
                + options(s.backdrops, .landscape) + options(s.posters, .poster)
        } else {
            let list = try await imageList("/movie/\(id)/images")
            return options(list.posters, .poster) + options(list.backdrops, .landscape)
        }
    }

    /// Like `get`, but without TMDb's language filter (images use include_image_language).
    private func getRaw<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        guard !key.isEmpty else { throw TMDbError.missingKey }
        var comps = URLComponents(string: "https://api.themoviedb.org/3" + path)!
        var items = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        let isBearer = key.count > 40
        if !isBearer { items.append(URLQueryItem(name: "api_key", value: key)) }
        comps.queryItems = items
        var request = URLRequest(url: comps.url!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if isBearer { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw TMDbError.http(code) }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

struct TMDbCandidate: Identifiable, Hashable {
    let id: Int
    let kind: MediaKind
    let title: String
    let year: String
    let overview: String
    let posterURL: URL?
    var source: MetadataSource = .tmdb
}

struct TMDbMatch {
    let metadata: VideoMetadata
    let candidates: [TMDbCandidate]
    let certain: Bool
    let showID: Int?
    /// For TV: the episode itself was found (not just the show).
    var episodeFound = true
}

/// Downloads remote artwork to a temporary file so ffmpeg can embed it.
enum ArtworkFetcher {
    static func localFile(for url: URL?) async throws -> (url: URL, isTemporary: Bool)? {
        guard let url else { return nil }
        if url.isFileURL { return (url, false) }
        let (data, response) = try await URLSession.shared.data(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else { return nil }
        let ext = url.pathExtension.isEmpty ? "jpg" : url.pathExtension
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("mangoflicks-art-\(UUID().uuidString)")
            .appendingPathExtension(ext)
        try data.write(to: tmp)
        return (tmp, true)
    }
}

enum ArtworkKind: String, CaseIterable, Identifiable {
    case poster, landscape, seasonPoster, episodeStill
    var id: String { rawValue }
    var label: String {
        switch self {
        case .poster: return "Posters"
        case .landscape: return "Landscape"
        case .seasonPoster: return "Season Posters"
        case .episodeStill: return "Episode Stills"
        }
    }
    var isLandscape: Bool { self == .landscape || self == .episodeStill }
}

struct ArtworkOption: Identifiable, Hashable {
    let kind: ArtworkKind
    let path: String
    let width: Int
    let height: Int
    let language: String?
    /// Full image address for sources other than TMDb (TheTVDB).
    var remoteURL: URL? = nil
    var remoteThumb: URL? = nil
    var source = "TMDb"
    var id: String { source + kind.rawValue + path }
    var thumbnailURL: URL {
        if let remoteURL { return remoteThumb ?? remoteURL }
        return URL(string: TMDbClient.imageBase + (kind.isLandscape ? "w500" : "w342") + path)!
    }
    var fullURL: URL { remoteURL ?? URL(string: TMDbClient.imageBase + "original" + path)! }
}
