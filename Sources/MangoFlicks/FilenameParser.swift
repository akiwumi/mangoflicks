import Foundation

/// Guesses the film or episode from a file name such as
/// "The.Matrix.1999.1080p.BluRay.x264.mkv" or "Severance.S02E03.720p.WEB.mkv".
enum FilenameParser {
    static let junkTokens: Set<String> = [
        "2160p", "1080p", "1080i", "720p", "576p", "480p", "4k", "uhd", "hdr", "hdr10", "dv",
        "bluray", "blu", "brrip", "bdrip", "bdremux", "remux", "webrip", "web", "webdl", "dl",
        "hdtv", "dvdrip", "dvd", "x264", "x265", "h264", "h265", "hevc", "avc", "xvid", "divx",
        "aac", "ac3", "eac3", "dts", "truehd", "atmos", "ddp", "dd", "10bit", "8bit",
        "proper", "repack", "extended", "unrated", "remastered", "internal", "limited",
        "amzn", "nf", "dsnp", "hulu", "atvp", "hmax", "multi", "subs",
    ]

    static func parse(_ url: URL) -> VideoMetadata {
        // Use the parent folder name when the file name itself is meaningless (e.g. "movie.mkv").
        var name = url.deletingPathExtension().lastPathComponent
        if name.count < 4 || name.lowercased().hasPrefix("sample") {
            name = url.deletingLastPathComponent().lastPathComponent
        }
        var m = VideoMetadata()

        // Camera and phone clips ("IMG_1234.MOV", "VID_20230612_101500.mp4", "GOPR0042.MP4") are home videos.
        if match(#"^(IMG|VID|MVI|MOV|DSC|DSCF|GOPR|GH\d|GX\d|DJI|PXL|CIMG|MAH|HDV|clip)[_\-]?\d"#, name) != nil {
            m.kind = .homeVideo
            if let d = match(#"((?:19|20)\d{2})[\-_]?(\d{2})[\-_]?(\d{2})"#, name) {
                m.year = d[1]
                m.title = "Home Video \(d[1])-\(d[2])-\(d[3])"
            } else {
                m.title = clean(url.deletingLastPathComponent().lastPathComponent)
            }
            return m
        }

        // Anything in a folder called "Podcasts" is a podcast episode: the folder above it names the show.
        let folders = url.deletingLastPathComponent().pathComponents.map { $0.lowercased() }
        if folders.contains(where: { $0.contains("podcast") }) {
            m.kind = .podcast
            let parent = url.deletingLastPathComponent().lastPathComponent
            m.showName = parent.lowercased().contains("podcast") ? "" : clean(parent)
            if let e = match(#"(?:^|[\s._\-#])(?:ep|episode|e)?[\s._#]*(\d{1,4})[\s._\-]+(.+)$"#, name),
               let n = Int(e[1]) {
                m.episode = n
                m.title = clean(e[2])
            } else {
                m.title = clean(name)
            }
            return m
        }

        if let r = match(#"^(.*?)[\s._\-\[\(]*[Ss](\d{1,2})[\s._\-]*[Ee](\d{1,3})(.*)$"#, name)
            ?? match(#"^(.*?)[\s._\-]+(\d{1,2})x(\d{2,3})(.*)$"#, name) {
            m.kind = .tvShow
            var show = r[1]
            // Strip a trailing year from the show name: "Doctor Who 2005" -> "Doctor Who"
            if let y = match(#"^(.*?)[\s._\(\-]+((?:19|20)\d{2})\)?$"#, show) {
                show = y[1]
                m.year = y[2]
            }
            m.showName = clean(show)
            m.season = Int(r[2]) ?? 1
            m.episode = Int(r[3]) ?? 1
            m.title = clean(stripJunk(r[4]))
            if m.showName.isEmpty {
                m.showName = clean(url.deletingLastPathComponent().lastPathComponent)
            }
            return m
        }

        if let r = match(#"^(.*?)[\s._\(\[\-]+((?:19|20)\d{2})(?:[\s._\)\]\-]|$)"#, name),
           !clean(r[1]).isEmpty {
            m.title = clean(r[1])
            m.year = r[2]
            return m
        }

        m.title = clean(stripJunk(name))
        return m
    }

    /// Returns the full match plus capture groups, or nil.
    static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let result = regex.firstMatch(in: text, range: range) else { return nil }
        return (0..<result.numberOfRanges).map { i in
            guard let r = Range(result.range(at: i), in: text) else { return "" }
            return String(text[r])
        }
    }

    /// Keeps words up to the first release-group style token ("1080p", "WEB", ...).
    static func stripJunk(_ text: String) -> String {
        let tokens = text.split(whereSeparator: { " ._-[]()".contains($0) })
        var kept: [Substring] = []
        for token in tokens {
            if junkTokens.contains(token.lowercased()) { break }
            kept.append(token)
        }
        return kept.joined(separator: " ")
    }

    static func clean(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "_", with: " ")
        // Dots between words are separators, but keep them in abbreviations like "Mr." only if followed by space.
        s = s.replacingOccurrences(of: ".", with: " ")
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: CharacterSet(charactersIn: " -[](){}"))
    }
}
