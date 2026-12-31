import Foundation
import NaturalLanguage

enum SubtitleFileError: LocalizedError {
    case missing(String), notSubtitles(String), empty(String), lost(String)
    var errorDescription: String? {
        switch self {
        case .missing(let name):
            return "The subtitle file “\(name)” can't be found. Add it again or untick it under Tracks, then choose Convert Again."
        case .notSubtitles(let reason):
            return "This isn't a subtitle file MangoFlicks can read: \(reason)."
        case .empty(let name):
            return "The subtitle file “\(name)” has no subtitle lines in it. Remove it or untick it under Tracks, then choose Convert Again."
        case .lost(let detail):
            return "The subtitles didn't make it into the converted file (\(detail)). The original was left untouched."
        }
    }
}

/// Reads subtitle files in whatever text encoding they come in, and hands ffmpeg clean UTF-8.
///
/// ffmpeg skips every line it can't decode and still reports success, so a file in an older
/// encoding (Windows-1252, Shift-JIS…) would lose lines, or all of them, without a word.
enum SubtitleFiles {
    struct Prepared {
        let file: URL
        let cueCount: Int
    }

    /// The text of a subtitle file. Throws for archives, web pages and other things saved as .srt.
    static func decode(_ data: Data) throws -> String {
        if data.starts(with: [0x50, 0x4B]) { throw SubtitleFileError.notSubtitles("it's a ZIP archive, so unzip it first") }
        if data.starts(with: [0x1F, 0x8B]) { throw SubtitleFileError.notSubtitles("it's a compressed archive, so unpack it first") }
        if data.starts(with: Array("Rar!".utf8)) { throw SubtitleFileError.notSubtitles("it's a RAR archive, so unpack it first") }

        let text: String
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            text = String(decoding: data.dropFirst(3), as: UTF8.self)
        } else if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
                  let t = String(data: data, encoding: .utf16) {
            text = t
        } else if let encoding = bareUTF16(data), let t = String(data: data, encoding: encoding) {
            text = t
        } else if let t = String(data: data, encoding: .utf8) {
            text = t
        } else {
            text = legacy(data)
        }
        let start = text.prefix(400).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if start.hasPrefix("<!doctype") || start.hasPrefix("<html") {
            throw SubtitleFileError.notSubtitles("the site sent a web page instead of subtitles")
        }
        return text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\0", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    /// UTF-16 without a byte order mark: every other byte of the timing lines is zero.
    private static func bareUTF16(_ data: Data) -> String.Encoding? {
        let head = [UInt8](data.prefix(400))
        guard head.count >= 8 else { return nil }
        let even = stride(from: 0, to: head.count, by: 2).filter { head[$0] == 0 }.count
        let odd = stride(from: 1, to: head.count, by: 2).filter { head[$0] == 0 }.count
        if odd > head.count / 5, even == 0 { return .utf16LittleEndian }
        if even > head.count / 5, odd == 0 { return .utf16BigEndian }
        return nil
    }

    /// Older single- and double-byte encodings, guessed by macOS from the text itself.
    private static func legacy(_ data: Data) -> String {
        var converted: NSString?
        let found = NSString.stringEncoding(for: data, encodingOptions: [.allowLossyKey: false],
                                            convertedString: &converted, usedLossyConversion: nil)
        if found != 0, let converted { return converted as String }
        // Windows-1252 leaves a few bytes undefined; Latin-1 accepts every byte.
        return String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
            ?? String(decoding: data, as: UTF8.self)
    }

    /// The kind of subtitles by content, because downloads are sometimes named wrongly.
    static func format(of text: String, fallback: String) -> String {
        let head = text.prefix(4000)
        if head.contains("[Script Info]") || head.contains("[V4") { return "ass" }
        if head.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("WEBVTT") { return "vtt" }
        if text.contains("-->") { return "srt" }
        return fallback
    }

    static func cues(in text: String, format: String, keepStyle: Bool = false) -> [SubtitleCue] {
        format == "ass" || format == "ssa" ? SubtitleText.parseASS(text, keepStyle: keepStyle)
            : SubtitleText.parseSRT(text, keepStyle: keepStyle)
    }

    /// Compares a file's times with the speech in the film. Nil when it can't be read as text.
    static func fit(_ url: URL, to speech: SpeechTrack) -> SubtitleSync.Fit? {
        guard let data = try? Data(contentsOf: url), let text = try? decode(data) else { return nil }
        let format = format(of: text, fallback: url.pathExtension.lowercased())
        return SubtitleSync.fit(SubtitleText.flatten(cues(in: text, format: format, keepStyle: true)), to: speech)
    }

    /// Checks a download before it's saved, so a bad one is reported in the search window.
    static func check(_ data: Data, name: String) throws {
        let text = try decode(data)
        if cues(in: text, format: format(of: text, fallback: "srt")).isEmpty { throw SubtitleFileError.empty(name) }
    }

    /// Writes a clean UTF-8 copy for ffmpeg. Tracks that stay text become plain .srt; with `styled`
    /// (burning in) an .ass file keeps its own look. Lines after the film's end are dropped, because
    /// they would make the finished file longer than the film. `fit` corrects the times.
    static func prepare(_ url: URL, into folder: URL, name: String, styled: Bool, duration: Double,
                        fit: SubtitleSync.Fit? = nil) throws -> Prepared {
        guard FileManager.default.fileExists(atPath: url.path) else { throw SubtitleFileError.missing(url.lastPathComponent) }
        let text = try decode(Data(contentsOf: url))
        let format = format(of: text, fallback: url.pathExtension.lowercased())
        let fit = fit?.verdict == .moved ? fit : nil
        var cues = fit?.cues ?? SubtitleText.flatten(cues(in: text, format: format, keepStyle: true))
        if duration > 0 {
            cues = cues.filter { $0.start < duration }.map { SubtitleCue(start: $0.start, end: min($0.end, duration), text: $0.text) }
        }
        guard !cues.isEmpty else { throw SubtitleFileError.empty(url.lastPathComponent) }
        let keepsStyle = styled && format == "ass"
        let out = folder.appendingPathComponent("\(name).\(keepsStyle ? "ass" : "srt")")
        try (keepsStyle ? fit.map { SubtitleText.retimeASS(text, $0.time) } ?? text : SubtitleText.srt(cues)).write(to: out, atomically: true, encoding: .utf8)
        return Prepared(file: out, cueCount: cues.count)
    }

    /// A placeholder that some releases come with: a few lines that only name a website.
    static func isOnlyAdverts(_ url: URL) -> Bool {
        guard SubtitleTrack.textExtensions.contains(url.pathExtension.lowercased()),
              let data = try? Data(contentsOf: url), let text = try? decode(data) else { return false }
        let all = cues(in: text, format: format(of: text, fallback: url.pathExtension.lowercased()))
        return !all.isEmpty && all.count <= 12 && all.filter { SubtitleSync.isAdvert($0.text) }.count * 2 >= all.count
    }

    /// Subtitles found with the search (or made here) the last time this video was added: the newest
    /// one in each language.
    static func earlierDownloads(for source: URL) -> [URL] {
        let base = source.deletingPathExtension().lastPathComponent
        let files = ((try? FileManager.default.contentsOfDirectory(at: OpenSubtitlesClient.downloadFolder,
                                                                   includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.hasPrefix(base + ".") && SubtitleTrack.fileExtensions.contains($0.pathExtension.lowercased()) }
            .map { ($0, (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast) }
            .sorted { $0.1 > $1.1 }
        var languages = Set<String>()
        return files.map(\.0).filter {
            languages.insert(language(of: $0, named: SubtitleTrack.fromFile($0, baseName: base).language)).inserted
        }
    }

    /// The language of a subtitle file: from its name, unless the text clearly says otherwise. Release
    /// names mention other languages too, such as the film's own ("Film.2026.GERMAN.WEB.English.srt").
    static func language(of url: URL, named: String) -> String {
        guard !SubtitleTrack.imageExtensions.contains(url.pathExtension.lowercased()),
              let (written, confidence) = detect(url) else { return named }
        if named == "und" { return confidence > 0.6 ? written : named }
        // Too alike to overrule a name.
        let alike: [Set<String>] = [["nor", "nob", "nno", "dan"], ["hrv", "srp", "bos", "slv"], ["ind", "msa"], ["ces", "slk"], ["por", "glg"]]
        if alike.contains(where: { $0.contains(written) && $0.contains(named) }) { return named }
        return confidence > 0.95 ? written : named
    }

    private static func detect(_ url: URL) -> (language: String, confidence: Double)? {
        guard let data = try? Data(contentsOf: url), let text = try? decode(data) else { return nil }
        // Adverts and credits, often in another language, come first and last.
        var lines = cues(in: text, format: format(of: text, fallback: url.pathExtension.lowercased()))
            .filter { !SubtitleSync.isAdvert($0.text) }
        if lines.count > 40 { lines = Array(lines.dropFirst(5).dropLast(5)) }
        let sample = lines.prefix(300).map(\.text).joined(separator: "\n")
        guard sample.count > 40 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first,
              let code = Languages.alpha3(String(language.rawValue.prefix { $0 != "-" })) else { return nil }
        return (code, confidence)
    }
}
