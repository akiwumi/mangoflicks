import Foundation
import Observation

/// What the TV app should file the video under.
enum MediaKind: String, CaseIterable, Identifiable, Codable {
    /// Podcasts and education are series of episodes looked up in Apple's podcast directory.
    var isSeries: Bool { self == .tvShow || self == .podcast || self == .education }
    var usesPodcastDirectory: Bool { self == .podcast || self == .education }
    case movie = "Movie"
    case tvShow = "TV Show"
    case homeVideo = "Home Video"
    case podcast = "Podcast"
    case education = "Education"

    var id: String { rawValue }

    /// iTunes "stik" atom value written into the file.
    var symbol: String {
        switch self {
        case .movie: return "film"
        case .tvShow: return "tv"
        case .homeVideo: return "video"
        case .podcast: return "mic"
        case .education: return "graduationcap"
        }
    }

    var stik: Int {
        switch self {
        case .movie: return 9
        case .tvShow: return 10
        case .homeVideo: return 0
        case .podcast: return 21
        case .education: return 23   // iTunes U / education
        }
    }
}

struct VideoMetadata: Equatable, Codable {
    var kind: MediaKind = .movie
    /// Film title, or the episode title for TV shows.
    var title: String = ""
    var year: String = ""
    var genre: String = ""
    var overview: String = ""
    var showName: String = ""
    var season: Int = 1
    var episode: Int = 1
    var network: String = ""
    var cast: String = ""
    var director: String = ""
    /// Local image file or remote https URL, from a lookup or picked from the artwork browser.
    var artworkURL: URL? = nil
    /// A poster you added yourself. It wins over looked-up artwork and lookups never replace it.
    var ownArtworkURL: URL? = nil
    /// The poster that is shown and embedded.
    var posterURL: URL? { ownArtworkURL ?? artworkURL }
    /// Landscape image used for the queue grid (not embedded unless chosen as artwork).
    var backdropURL: URL? = nil
    /// TMDb id of the matched film or show (used for artwork and subtitle searches).
    var tmdbID: Int? = nil
    /// Age rating as the label used in its country, such as "PG-13", "15" or "Från 11 År".
    var rating: String? = nil
    /// The country the rating comes from (ISO code, e.g. "SE").
    var ratingCountry: String? = nil
    /// TheTVDB id of the matched show, when TheTVDB supplied the match or artwork.
    var tvdbID: Int? = nil
    /// Podcast feed the episode was matched from.
    var podcastFeed: URL? = nil
    /// Free-text comment, shown as Comments in the TV app.
    var comment: String = ""
    /// Further tags from the Advanced, Cast & Crew and Sorting sections, by key (see `ExtraTag`).
    var extra: [String: String]? = nil

    subscript(extra key: ExtraTag) -> String {
        get { extra?[key.rawValue] ?? "" }
        set {
            var d = extra ?? [:]
            let v = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if v.isEmpty { d[key.rawValue] = nil } else { d[key.rawValue] = newValue }
            extra = d.isEmpty ? nil : d
        }
    }

    var episodeID: String { String(format: "S%02dE%02d", season, episode) }

    /// The name shown in the TV app: the film's title, or the episode's own title.
    var displayTitle: String {
        switch kind {
        case .tvShow: return title.isEmpty ? "Episode \(episode)" : title
        case .podcast: return title.isEmpty ? "Episode \(episode)" : title
        case .education: return title.isEmpty ? "Lesson \(episode)" : title
        case .movie, .homeVideo: return title.isEmpty ? "Untitled" : title
        }
    }

    /// A file name typed in Settings, without the extension. Empty uses the automatic name.
    var customFileName: String? = nil

    var outputBaseName: String {
        let custom = (customFileName ?? "").trimmingCharacters(in: .whitespaces)
        if !custom.isEmpty { return custom.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-") }
        return automaticBaseName
    }

    /// The name MangoFlicks gives the file from its details.
    var automaticBaseName: String { automaticPath.last ?? "Untitled" }

    /// Folders the file name pattern puts the file in, inside the destination.
    var outputSubfolders: [String] { Array(automaticPath.dropLast()) }

    /// Films and TV follow the patterns in Settings › Output; the rest have fixed names.
    private var automaticPath: [String] {
        switch kind {
        case .movie: return NamePattern.render(NamePattern.moviePattern, self)
        case .tvShow: return NamePattern.render(NamePattern.tvPattern, self)
        default: return [fixedBaseName]
        }
    }

    private var fixedBaseName: String {
        switch kind {
        case .tvShow:
            // "Show S01E02": the show, the season and the episode only.
            let show = showName.isEmpty ? "Unknown Show" : showName
            return "\(show) \(episodeID)"
        case .education:
            // "Course - Lesson title"
            let course = showName.isEmpty ? "Course" : showName
            return "\(course) - \(displayTitle)"
        case .podcast:
            // "Podcast - Episode title"
            let show = showName.isEmpty ? "Podcast" : showName
            return "\(show) - \(displayTitle)"
        case .movie, .homeVideo:
            // "Title (Year)": the film's title and release year only.
            let t = title.isEmpty ? "Untitled" : title
            return year.isEmpty ? t : "\(t) (\(year))"
        }
    }
}

/// Which artwork is embedded for films.
enum MovieArtStyle: String, CaseIterable, Identifiable {
    case poster, landscape
    var id: String { rawValue }
    var label: String { self == .poster ? "Portrait poster" : "Landscape (16:9 backdrop)" }
}

/// Which artwork is embedded for TV episodes.
enum TVArtStyle: String, CaseIterable, Identifiable {
    case seasonPoster, showPoster, episodeStill, landscape
    var id: String { rawValue }
    var label: String {
        switch self {
        case .seasonPoster: return "Season poster (portrait)"
        case .showPoster: return "Show poster (portrait)"
        case .episodeStill: return "Episode still (landscape 16:9)"
        case .landscape: return "Show backdrop (landscape 16:9)"
        }
    }
}

/// A preset: one of the built-in ones, or one the user made in Settings › Output (raw value "user:<id>").
struct ConversionPreset: Hashable, Identifiable {
    let rawValue: String
    private init(raw: String) { rawValue = raw }

    static let smart = ConversionPreset(raw: "smart")
    static let allDevices = ConversionPreset(raw: "allDevices")
    static let appleTV4K = ConversionPreset(raw: "appleTV4K")
    static let compact = ConversionPreset(raw: "compact")
    /// Re-encodes HEVC (H.265) sources as H.264 at their own size, turning HDR into SDR.
    static let toH264 = ConversionPreset(raw: "toH264")
    static let builtIns: [ConversionPreset] = [.smart, .allDevices, .toH264, .appleTV4K, .compact]

    /// The built-in presets, then the user's own.
    static var allCases: [ConversionPreset] { builtIns + PresetStore.all.map { ConversionPreset(user: $0) } }

    init(user: UserPreset) { rawValue = "user:" + user.id }

    init?(rawValue: String) {
        // The old single Custom preset became a user preset with the id "custom".
        let raw = rawValue == "custom" ? "user:custom" : rawValue
        if Self.builtIns.contains(where: { $0.rawValue == raw }) { self.rawValue = raw; return }
        if raw.hasPrefix("user:"), PresetStore.find(String(raw.dropFirst(5))) != nil { self.rawValue = raw; return }
        return nil
    }

    var id: String { rawValue }
    var isBuiltIn: Bool { !rawValue.hasPrefix("user:") }
    var userPreset: UserPreset? { isBuiltIn ? nil : PresetStore.find(String(rawValue.dropFirst(5))) }

    var label: String {
        switch rawValue {
        case "smart": return "Smart (fastest)"
        case "allDevices": return "All Apple devices (H.264 1080p)"
        case "appleTV4K": return "Apple TV 4K (HEVC, keeps 4K)"
        case "compact": return "Small file (HEVC 720p)"
        case "toH264": return "HEVC to H.264 (keeps size)"
        default: return userPreset?.name ?? "Missing preset"
        }
    }

    var explanation: String {
        switch rawValue {
        case "smart":
            return "Keeps H.264/HEVC video untouched (no quality loss, very fast) and only re-encodes video Apple devices can't play."
        case "allDevices":
            return "H.264 up to 1080p. Plays on every iPhone, iPad, Mac and Apple TV, including older models."
        case "appleTV4K":
            return "HEVC at the source resolution, including 4K and 10-bit. Best quality per GB for Apple TV 4K and recent devices."
        case "compact":
            return "HEVC scaled down to 720p with stereo audio only. Good for iPhone and iPad storage."
        case "toH264":
            return "Re-encodes H.265 (HEVC) films as H.264 at their original resolution. H.264 sources are copied untouched. HDR is turned into SDR, because H.264 can't carry HDR."
        default:
            return userPreset.map { $0.summary } ?? "This preset was deleted. The Smart preset is used instead."
        }
    }

    var profile: EncodingProfile {
        switch rawValue {
        case "smart":
            return EncodingProfile(codec: .hevc, maxHeight: 0, quality: .balanced, copyCompatible: true,
                                   includeSurround: true, stereoBitrate: 192, keepSubtitles: true)
        case "allDevices":
            return EncodingProfile(codec: .h264, maxHeight: 1080, quality: .balanced, copyCompatible: true,
                                   includeSurround: true, stereoBitrate: 192, keepSubtitles: true)
        case "appleTV4K":
            return EncodingProfile(codec: .hevc, maxHeight: 0, quality: .high, copyCompatible: true,
                                   includeSurround: true, stereoBitrate: 256, keepSubtitles: true)
        case "compact":
            return EncodingProfile(codec: .hevc, maxHeight: 720, quality: .small, copyCompatible: true,
                                   includeSurround: false, stereoBitrate: 128, keepSubtitles: true)
        case "toH264":
            return EncodingProfile(codec: .h264, maxHeight: 0, quality: .high, copyCompatible: true,
                                   includeSurround: true, stereoBitrate: 192, keepSubtitles: true,
                                   toneMapHDR: true)
        default:
            return userPreset?.profile ?? ConversionPreset.smart.profile
        }
    }
}

/// The concrete encoding choices a preset stands for.
struct EncodingProfile: Equatable {
    var codec: VideoCodecChoice
    /// 0 keeps the source resolution.
    var maxHeight: Int
    var quality: VideoQuality
    /// Copy video that's already compatible instead of re-encoding it.
    var copyCompatible: Bool
    var includeSurround: Bool
    /// AAC stereo bitrate in kbit/s.
    var stereoBitrate: Int
    var keepSubtitles: Bool
    /// Turn HDR into SDR instead of keeping it (needs ffmpeg's zscale filter).
    var toneMapHDR: Bool = false
}

enum JobStatus: Equatable {
    case probing
    case ready
    /// Turning picture subtitles into text with OCR, before the encode.
    case readingSubtitles(Double)
    case converting(Double)
    case tagging
    /// Delivering the finished file (across the network if needed), with the fraction copied.
    case copying(Double)
    case importing
    case done(URL)
    case failed(String)
    case cancelled

    var isActive: Bool {
        switch self {
        case .readingSubtitles, .converting, .tagging, .copying, .importing: return true
        default: return false
        }
    }

    /// The fraction done, for stages that report one.
    var progress: Double? {
        switch self {
        case .readingSubtitles(let p), .converting(let p), .copying(let p): return p
        default: return nil
        }
    }

    /// Which of the four stages this status belongs to.
    var phase: JobPhase? {
        switch self {
        case .readingSubtitles, .converting: return .converting
        case .tagging: return .tagging
        case .copying: return .optimizing
        case .importing: return .importing
        default: return nil
        }
    }
}

@Observable
final class ConversionJob: Identifiable {
    let id = UUID()
    let sourceURL: URL
    var metadata = VideoMetadata()
    var probe: ProbeResult?
    var status: JobStatus = .probing
    var speed: String = ""
    /// Where the finished file is being copied to, e.g. the share's name.
    var copyTarget: String = ""
    var isLookingUp = false
    /// Added while the encoder was running, so it joined the queue straight away.
    var addedWhileRunning = false
    var lookupMessage: String?
    /// Other TMDb results for the guessed title, for the match picker.
    var candidates: [TMDbCandidate] = []
    /// True when the automatic match was a guess; auto-processing waits for you to confirm it.
    var needsReview = false
    /// Set once a TMDb match has been applied (automatically or by you).
    var isMatched = false
    /// Which service the match came from (TMDb or TheTVDB).
    var matchSource: MetadataSource?
    /// In the encoding queue (waits for Start unless auto-start is on).
    var queued = false
    /// Non-fatal notes from the last run, e.g. "Original moved to the Trash".
    var notes: [String] = []

    // Per-video output settings (start from the app-wide defaults).
    var mode: ProcessingMode = .convert
    /// nil follows the toolbar preset.
    var presetOverride: ConversionPreset?
    /// nil uses the folder from Settings / the toolbar.
    var destinationOverride: URL?
    var addToTV = AppSettings.addToTV
    var addToRemoteTV = AppSettings.addToRemoteTV
    /// Move the original (and its sidecar subtitles) to the Trash once the new file is verified.
    var trashOriginal = AppSettings.afterConversion == .trash
    /// nil follows Settings ▸ Encoding.
    var deinterlaceOverride: DeinterlaceMode?

    // What the source turned out to be.
    /// HDR10, HLG or Dolby Vision details, when the source is HDR.
    var hdr: HDRInfo?
    /// The video is interlaced (from ffprobe's field order or an idet pass).
    var interlaced = false

    // Tracks and chapters.
    var audio: [AudioChoice] = []
    var subtitles: [SubtitleTrack] = []
    var chapters: [ChapterMark] = []
    var chaptersEdited = false

    /// A frame from the video, for the queue grid when there's no landscape artwork.
    var thumbnailURL: URL?
    /// Rules from Settings that matched this file.
    var appliedRules: [String] = []

    init(sourceURL: URL) {
        self.sourceURL = sourceURL
    }

    var effectivePreset: ConversionPreset { presetOverride ?? AppSettings.preset }
    var effectiveDestination: URL { destinationOverride ?? DestinationStore.defaultFolder(for: metadata.kind) }
    /// The destination plus any folders from the file name pattern.
    var effectiveFolder: URL {
        metadata.outputSubfolders.reduce(effectiveDestination) { $0.appendingPathComponent($1, isDirectory: true) }
    }
    var effectiveDeinterlace: DeinterlaceMode { deinterlaceOverride ?? AppSettings.deinterlace }
    /// Whether the encode will deinterlace (only when the video is re-encoded).
    var shouldDeinterlace: Bool {
        switch effectiveDeinterlace {
        case .automatic: return interlaced
        case .always: return true
        case .never: return false
        }
    }

    /// Fills the track and chapter lists from the probed file and sidecar subtitle files.
    func loadTracks(from probe: ProbeResult) {
        let profile = effectivePreset.profile
        audio = probe.audio.enumerated().map { n, a in
            AudioChoice(streamIndex: a.index, codec: a.codec, channels: a.channels ?? 2,
                        language: a.language.flatMap { Languages.alpha3($0) } ?? "und",
                        title: a.title ?? "", include: n < 4,
                        surround: (a.channels ?? 2) > 2 && profile.includeSurround)
        }
        var subs: [SubtitleTrack] = probe.subtitles.map { s in
            let lang = s.language.flatMap { Languages.alpha3($0) } ?? "und"
            var t = SubtitleTrack(source: .embedded(streamIndex: s.index, codec: s.codec), language: lang,
                                  title: s.title ?? Languages.name(lang), include: false)
            // Picture subtitles (PGS, VobSub, DVB) are read into text with OCR by default.
            t.include = profile.keepSubtitles && (!t.isImageBased || t.canOCR)
            t.ocr = t.isImageBased && t.canOCR
            t.isForced = (s.disposition?["forced"] ?? 0) == 1 || (s.title ?? "").lowercased().contains("forced")
            return t
        }
        let film = sourceURL.deletingPathExtension().lastPathComponent
        for file in ConversionPlanner.externalSubtitles(for: sourceURL) {
            var t = SubtitleTrack.fromFile(file.0, baseName: film)
            if t.language == "und", let lang = file.1 {
                t.language = lang
                t.title = Languages.name(lang) + (t.isForced ? " (forced)" : "")
            }
            t.include = profile.keepSubtitles
            t.ocr = t.isImageBased
            if SubtitleFiles.isOnlyAdverts(file.0) { continue }
            subs.append(t)
        }
        // Files for the same film under another release's name, and ones downloaded here before.
        for url in ConversionPlanner.similarSubtitles(for: sourceURL) + SubtitleFiles.earlierDownloads(for: sourceURL)
        where !SubtitleFiles.isOnlyAdverts(url) {
            var t = SubtitleTrack.fromFile(url, baseName: film)
            if t.language == "und", !t.isImageBased, let lang = SubtitleFiles.language(of: url) {
                t.language = lang
                t.title = Languages.name(lang) + (t.isForced ? " (forced)" : "")
            }
            t.include = profile.keepSubtitles
            t.ocr = t.isImageBased
            subs.append(t)
        }
        // Subtitles you added while the file was still being read stay, with the choices you made.
        let mine = subtitles.filter { t in
            guard case .file = t.source else { return false }
            return t.addedByUser
        }
        subtitles = subs.filter { s in !mine.contains { $0.source == s.source } } + mine
        chapters = (probe.chapters ?? []).enumerated().map { n, c in
            ChapterMark(start: Double(c.startTime ?? "") ?? 0,
                        title: c.tags?["title"] ?? "Chapter \(n + 1)")
        }
    }

    static let subtitleProblemPrefix = "Check the subtitles: "

    /// Something about the subtitles that you should know: shown on the video, in its notes and in
    /// the notification when it's done.
    func subtitleProblem(_ text: String) { notes.append(Self.subtitleProblemPrefix + text) }

    var subtitleProblem: String? {
        notes.first { $0.hasPrefix(Self.subtitleProblemPrefix) }.map { String($0.dropFirst(Self.subtitleProblemPrefix.count)) }
    }

    func addSubtitleFiles(_ urls: [URL]) {
        for url in urls where SubtitleTrack.fileExtensions.contains(url.pathExtension.lowercased()) {
            guard !subtitles.contains(where: { $0.source == .file(url) }) else { continue }
            var t = SubtitleTrack.fromFile(url, baseName: sourceURL.deletingPathExtension().lastPathComponent)
            t.ocr = t.isImageBased
            t.addedByUser = true
            if t.language == "und", !t.isImageBased, let lang = SubtitleFiles.language(of: url) {
                t.language = lang
                t.title = Languages.name(lang) + (t.isForced ? " (forced)" : "")
            }
            subtitles.append(t)
            if status.isActive {
                subtitleProblem("“\(url.lastPathComponent)” was added after converting had started, so it isn't in this copy. Choose Convert Again when it's done.")
            }
        }
    }
}

extension ConversionJob {
    /// "Copying to SmoothFly… 42% · 9.6 MB/s · 3 min left"
    func copyLabel(_ fraction: Double) -> String {
        let place = "Saving to \(saveName)…"
        let percent = "\(Int(fraction * 100))%"
        return speed.isEmpty ? "\(place) \(percent)" : "\(place) \(percent) · \(speed)"
    }
}


/// Tags beyond the main details, kept in `VideoMetadata.extra`.
enum ExtraTag: String, CaseIterable {
    // Advanced
    case contentID, episodeID, genreID, account, purchaseDate, creationDate, releaseDate
    case copyright, encodedBy, encodingTool, xid, finderTags
    // Cast & Crew
    case coDirectors, producers, screenwriters, studio
    // Sorting
    case album, grouping, artist, albumArtist, composer
    case sortAlbum, sortAlbumArtist, sortArtist, sortComposer, sortName, sortShow
    case discNumber, discCount, trackNumber, trackCount
    case useDVDOrder, dvdSeason, dvdEpisode
    // Details
    case tagline, seasonDescription, starRating, advisory, definition
    /// A kind label of the user's own, such as Documentary or Concert, on top of the built-in kind.
    case customKind
}
