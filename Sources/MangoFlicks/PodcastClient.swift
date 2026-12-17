import Foundation

/// Looks up podcasts and education series in Apple's podcast directory (iTunes Search API, no key needed).
struct PodcastClient {
    static let educationGenreID = "1304"

    struct Show: Identifiable, Hashable {
        let id: Int
        let name: String
        let author: String
        let genre: String
        let genreIDs: [String]
        let artworkURL: URL?
        let feedURL: URL?
        let episodeCount: Int
    }

    struct Episode: Identifiable, Hashable {
        let id: Int
        let showID: Int
        let showName: String
        let title: String
        let date: Date?
        let summary: String
        let duration: Double
        let artworkURL: URL?
        /// Position counted from the oldest episode we can see (Apple lists up to 200).
        var number: Int = 0
    }

    struct Match {
        var metadata: VideoMetadata
        var certain: Bool
    }

    enum PodcastError: LocalizedError {
        case notFound(String)
        var errorDescription: String? {
            switch self {
            case .notFound(let q): return "Couldn't find “\(q)” in the podcast directory. Choose a match by hand."
            }
        }
    }

    // MARK: Requests

    private func fetch(_ path: String, _ query: [String: String]) async throws -> [[String: Any]] {
        var comps = URLComponents(string: "https://itunes.apple.com" + path)!
        comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        var request = URLRequest(url: comps.url!)
        request.setValue("MangoFlicks", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 20
        let (data, _) = try await URLSession.shared.data(for: request)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        return json?["results"] as? [[String: Any]] ?? []
    }

    func searchShows(_ term: String, education: Bool = false) async throws -> [Show] {
        let items = try await fetch("/search", ["media": "podcast", "entity": "podcast", "term": term, "limit": "25"])
        let shows = items.compactMap(Self.show)
        if education {
            let edu = shows.filter { $0.genreIDs.contains(Self.educationGenreID) }
            return edu.isEmpty ? shows : edu + shows.filter { !edu.contains($0) }
        }
        return shows
    }

    func searchEpisodes(_ term: String) async throws -> [Episode] {
        let items = try await fetch("/search", ["media": "podcast", "entity": "podcastEpisode", "term": term, "limit": "25"])
        return items.compactMap(Self.episode)
    }

    /// The show's recent episodes (Apple returns up to 200), numbered oldest first.
    func episodes(of showID: Int) async throws -> [Episode] {
        let items = try await fetch("/lookup", ["id": String(showID), "entity": "podcastEpisode", "limit": "200"])
        var eps = items.compactMap(Self.episode).sorted { ($0.date ?? .distantPast) < ($1.date ?? .distantPast) }
        for i in eps.indices { eps[i].number = i + 1 }
        return eps
    }

    func show(id: Int) async throws -> Show? {
        try await fetch("/lookup", ["id": String(id)]).compactMap(Self.show).first
    }

    // MARK: Matching

    func autoMatch(_ m: VideoMetadata, duration: Double) async throws -> Match {
        let education = m.kind == .education
        let showQuery = m.showName.trimmingCharacters(in: .whitespaces)
        var show: Show?
        var episodes: [Episode] = []

        if !showQuery.isEmpty {
            show = try await searchShows(showQuery, education: education).first
            if let show { episodes = try await self.episodes(of: show.id) }
        } else if !m.title.isEmpty {
            // No show name: search for the episode itself, then load its show.
            if let hit = try await searchEpisodes(m.title).first {
                show = try await self.show(id: hit.showID)
                episodes = (try? await self.episodes(of: hit.showID)) ?? [hit]
            }
        }
        guard let show else { throw PodcastError.notFound(showQuery.isEmpty ? m.title : showQuery) }

        let scored = episodes.map { ($0, Self.score($0, title: m.title, number: m.episode, duration: duration)) }
            .sorted { $0.1 > $1.1 }
        let best = scored.first
        var out = apply(show: show, episode: best.map { $0.1 >= 0.35 ? $0.0 : nil } ?? nil, to: m)
        out.kind = m.kind
        return Match(metadata: out, certain: (best?.1 ?? 0) >= 0.7)
    }

    static func score(_ e: Episode, title: String, number: Int, duration: Double) -> Double {
        var s = 0.0
        let a = Set(words(title)), b = Set(words(e.title))
        if !a.isEmpty, !b.isEmpty {
            s += 0.7 * Double(a.intersection(b).count) / Double(max(a.count, 1))
        }
        if duration > 0, e.duration > 0 {
            let diff = abs(duration - e.duration)
            if diff < 5 { s += 0.4 } else if diff < 60 { s += 0.2 }
        }
        if number > 0, e.number == number { s += 0.1 }
        return min(s, 1)
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0.count > 1 }
    }

    func apply(show: Show, episode: Episode?, to m: VideoMetadata) -> VideoMetadata {
        var out = m
        out.showName = show.name
        out.network = show.author
        out.genre = show.genre
        out.podcastFeed = show.feedURL
        out.artworkURL = episode?.artworkURL ?? show.artworkURL
        if let episode {
            out.title = episode.title
            out.overview = episode.summary
            if episode.number > 0 { out.episode = episode.number }
            if let date = episode.date { out.year = String(Calendar.current.component(.year, from: date)) }
        }
        return out
    }

    // MARK: Parsing

    private static func show(_ d: [String: Any]) -> Show? {
        guard let id = d["collectionId"] as? Int, let name = d["collectionName"] as? String else { return nil }
        return Show(id: id, name: name, author: d["artistName"] as? String ?? "",
                    genre: d["primaryGenreName"] as? String ?? "",
                    genreIDs: d["genreIds"] as? [String] ?? [],
                    artworkURL: (d["artworkUrl600"] as? String).flatMap(URL.init(string:)),
                    feedURL: (d["feedUrl"] as? String).flatMap(URL.init(string:)),
                    episodeCount: d["trackCount"] as? Int ?? 0)
    }

    private static func episode(_ d: [String: Any]) -> Episode? {
        guard (d["kind"] as? String) == "podcast-episode" || d["wrapperType"] as? String == "podcastEpisode",
              let id = d["trackId"] as? Int, let title = d["trackName"] as? String else { return nil }
        let date = (d["releaseDate"] as? String).flatMap { ISO8601DateFormatter().date(from: $0) }
        let summary = (d["description"] as? String) ?? (d["shortDescription"] as? String) ?? ""
        return Episode(id: id, showID: d["collectionId"] as? Int ?? 0,
                       showName: d["collectionName"] as? String ?? "",
                       title: title, date: date, summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
                       duration: Double(d["trackTimeMillis"] as? Int ?? 0) / 1000,
                       artworkURL: (d["artworkUrl600"] as? String).flatMap(URL.init(string:)))
    }
}
