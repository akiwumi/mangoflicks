import Foundation

/// How much work a video gets.
enum ProcessingMode: String, CaseIterable, Identifiable {
    /// Keep every compatible stream exactly as it is and only write tags (fastest).
    case tagOnly
    /// Copy the video, fix up audio/subtitles for Apple devices.
    case passthrough
    /// Use the preset: re-encode whatever needs it.
    case convert

    var id: String { rawValue }
    var label: String {
        switch self {
        case .tagOnly: return "Tags only"
        case .passthrough: return "Passthrough (copy video)"
        case .convert: return "Convert with preset"
        }
    }
    var explanation: String {
        switch self {
        case .tagOnly:
            return "Copies every Apple-compatible track untouched and writes metadata, artwork and chapters. Nothing is re-encoded."
        case .passthrough:
            return "Copies the video stream as it is and makes the audio and subtitles Apple-friendly. Fast, with no loss of picture quality."
        case .convert:
            return "Follows the chosen preset and re-encodes whatever Apple devices can't play."
        }
    }
}

/// The four stages a queue item goes through.
enum JobPhase: Int, CaseIterable {
    case converting, tagging, optimizing, importing
    var label: String {
        switch self {
        case .converting: return "Converting"
        case .tagging: return "Tagging"
        case .optimizing: return "Saving"
        case .importing: return "TV App"
        }
    }
    var symbol: String {
        switch self {
        case .converting: return "film"
        case .tagging: return "tag"
        case .optimizing: return "square.and.arrow.down"
        case .importing: return "tv"
        }
    }
}

/// One subtitle track: from the source file, a file you added, or a download.
struct SubtitleTrack: Identifiable, Equatable {
    enum Source: Equatable {
        case embedded(streamIndex: Int, codec: String)
        case file(URL)
    }

    let id = UUID()
    var source: Source
    /// ISO 639-2 code, e.g. "eng".
    var language: String
    var title: String
    var include: Bool
    var isDefault = false
    var isForced = false
    var burnIn = false
    /// Picture subtitles only: read them into a text track with OCR during the job.
    var ocr = false
    /// You added this track yourself (file, download, AI or study), rather than it coming with the film.
    var addedByUser = false
    /// Subtitle files only: correct the times when they don't match the speech in the film.
    var fitTiming = true
    /// Found not to match the film while converting; goes after the tracks that do.
    var doubtful = false

    static let textCodecs: Set<String> = ["subrip", "srt", "ass", "ssa", "mov_text", "webvtt", "text"]
    static let textExtensions: Set<String> = ["srt", "ass", "ssa", "vtt"]
    static let imageExtensions: Set<String> = ["sup"]
    static var fileExtensions: Set<String> { textExtensions.union(imageExtensions) }

    /// Image subtitles (PGS, VobSub) can only be burned into the picture in an .m4v.
    var isImageBased: Bool {
        switch source {
        case .embedded(_, let codec): return !Self.textCodecs.contains(codec)
        case .file(let url): return Self.imageExtensions.contains(url.pathExtension.lowercased())
        }
    }

    /// Bitmap formats MangoFlicks can render and read with OCR.
    static let ocrCodecs: Set<String> = ["hdmv_pgs_subtitle", "dvd_subtitle", "dvb_subtitle", "pgssub", "dvdsub", "dvbsub", "xsub"]

    var canOCR: Bool {
        switch source {
        case .embedded(_, let codec): return Self.ocrCodecs.contains(codec)
        case .file(let url): return Self.imageExtensions.contains(url.pathExtension.lowercased())
        }
    }

    /// A text file whose times are compared with the film's speech when the job runs.
    var needsFitting: Bool {
        guard case .file = source else { return false }
        return include && fitTiming && !isImageBased
    }

    /// The track will be turned into text with OCR when the job runs.
    var willOCR: Bool { include && ocr && isImageBased && !burnIn }

    var sourceLabel: String {
        switch source {
        case .embedded(let index, let codec): return "Track \(index) · \(codec.uppercased())"
        case .file(let url): return url.lastPathComponent
        }
    }

    mutating func setLanguage(_ code: String) {
        language = code
        title = Languages.name(code) + (isForced ? " (forced)" : "")
    }

    /// "Film.en.forced", "Film [Forced]" and "Film_forced_en", but not a film called "Forced Entry".
    static func saysForced(_ name: String, film: String?) -> Bool {
        func words(_ s: String) -> [Substring] { s.lowercased().split { !$0.isLetter && !$0.isNumber } }
        var rest = words(name)[...]
        let title = words(film ?? "")
        if !title.isEmpty, rest.starts(with: title) { rest = rest.dropFirst(title.count) }
        else if title.contains("forced") { return false }
        else { rest = rest.dropFirst() }
        return rest.contains("forced") || (film != nil && words(name) == ["forced"])
    }

    static func fromFile(_ url: URL, baseName: String? = nil) -> SubtitleTrack {
        // "Film.en.srt", "Film.eng.forced.srt", "English.srt"
        let parts = url.deletingPathExtension().lastPathComponent.lowercased().split(separator: ".").map(String.init)
        var lang = "und"
        var forced = false
        for part in parts.dropFirst() {
            // Only languages that also have a two-letter code: "dts" in a release name is a rare language's code.
            if let code = Languages.alpha3(part), Locale.LanguageCode(code).identifier(.alpha2) != nil { lang = code }
        }
        forced = saysForced(url.deletingPathExtension().lastPathComponent, film: baseName)
        if lang == "und", let code = Languages.alpha3(parts.first ?? "") { lang = code }
        return SubtitleTrack(source: .file(url), language: lang, title: Languages.name(lang) + (forced ? " (forced)" : ""),
                             include: true, isForced: forced)
    }
}

/// One source audio track and what to make from it.
struct AudioChoice: Identifiable, Equatable, Codable {
    var id: Int { streamIndex }
    let streamIndex: Int
    let codec: String
    let channels: Int
    var language: String
    var title: String
    var include: Bool
    /// Add an AC3 5.1 surround track as well as the AAC stereo one.
    var surround: Bool
    /// Volume change in dB; 0 leaves the sound as it is.
    var gain: Double = 0

    init(streamIndex: Int, codec: String, channels: Int, language: String, title: String, include: Bool, surround: Bool) {
        self.streamIndex = streamIndex; self.codec = codec; self.channels = channels
        self.language = language; self.title = title; self.include = include; self.surround = surround
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        streamIndex = try c.decode(Int.self, forKey: .streamIndex)
        codec = try c.decode(String.self, forKey: .codec)
        channels = try c.decode(Int.self, forKey: .channels)
        language = try c.decode(String.self, forKey: .language)
        title = try c.decode(String.self, forKey: .title)
        include = try c.decode(Bool.self, forKey: .include)
        surround = try c.decode(Bool.self, forKey: .surround)
        gain = try c.decodeIfPresent(Double.self, forKey: .gain) ?? 0
    }
}

struct ChapterMark: Identifiable, Equatable {
    let id = UUID()
    /// Seconds from the start.
    var start: Double
    var title: String

    var timecode: String {
        let t = Int(start.rounded())
        return String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60)
    }

    static func parse(_ text: String) -> Double? {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty, parts.count <= 3 else { return nil }
        return parts.reduce(0) { $0 * 60 + $1 }
    }
}

enum Languages {
    /// Converts "en", "eng", "english" to ISO 639-2 ("eng"). Returns nil for anything else.
    static func alpha3(_ text: String) -> String? {
        let t = text.lowercased()
        if t.count == 2 || t.count == 3 {
            let lang = Locale.Language(identifier: t)
            if let code = lang.languageCode, Locale.current.localizedString(forLanguageCode: code.identifier) != nil {
                return code.identifier(.alpha3) ?? (t.count == 3 ? t : nil)
            }
        }
        for code in Locale.LanguageCode.isoLanguageCodes {
            if let name = Locale(identifier: "en").localizedString(forLanguageCode: code.identifier),
               name.lowercased() == t {
                return code.identifier(.alpha3)
            }
        }
        return nil
    }

    static func alpha2(_ code: String) -> String {
        Locale.Language(identifier: code).languageCode?.identifier(.alpha2) ?? String(code.prefix(2))
    }

    static func name(_ code: String) -> String {
        guard code != "und" else { return "Unknown" }
        return Locale.current.localizedString(forLanguageCode: code) ?? code
    }

    /// Common choices for pickers (ISO 639-2).
    static let common = ["eng", "fra", "deu", "spa", "ita", "por", "nld", "swe", "nor", "dan", "fin",
                         "pol", "rus", "tur", "ara", "heb", "hin", "jpn", "kor", "zho", "und"]
}
