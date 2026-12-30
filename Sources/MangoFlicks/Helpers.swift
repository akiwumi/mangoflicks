import Foundation
import AppKit

/// Grabs single frames from videos with ffmpeg (used for the queue grid and the preview scrubber).
enum Thumbnailer {
    static var cacheFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangoFlicks/Frames", isDirectory: true)
    }

    static func frame(of video: URL, at seconds: Double, width: Int = 640) async -> URL? {
        guard let ffmpeg = FFmpegLocator.ffmpeg else { return nil }
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        let key = "\(video.path.hashValue)-\(Int(seconds * 10))-\(width)"
        let out = cacheFolder.appendingPathComponent("\(key).jpg")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        let args = ["-hide_banner", "-y", "-nostdin", "-loglevel", "error",
                    "-ss", String(format: "%.2f", max(0, seconds)), "-i", video.path,
                    "-frames:v", "1", "-vf", "scale=\(width):-2", "-q:v", "4", out.path]
        do {
            try await ProcessRunner().run(ffmpeg, args)
            return FileManager.default.fileExists(atPath: out.path) ? out : nil
        } catch {
            return nil
        }
    }
}

/// Shows overall queue progress on the Dock icon.
@MainActor
enum DockProgress {
    weak static var store: QueueStore?
    private static var indicator: NSProgressIndicator?

    static func set(_ fraction: Double?, paused: Bool = false) {
        let tile = NSApplication.shared.dockTile
        guard let fraction else {
            tile.contentView = nil
            tile.badgeLabel = nil
            tile.display()
            indicator = nil
            return
        }
        if indicator == nil {
            let view = NSImageView(frame: NSRect(origin: .zero, size: tile.size))
            view.image = NSApplication.shared.applicationIconImage
            let bar = NSProgressIndicator(frame: NSRect(x: tile.size.width * 0.1, y: tile.size.height * 0.08,
                                                        width: tile.size.width * 0.8, height: 14))
            bar.style = .bar
            bar.isIndeterminate = false
            bar.minValue = 0
            bar.maxValue = 1
            view.addSubview(bar)
            tile.contentView = view
            indicator = bar
        }
        indicator?.doubleValue = fraction
        tile.badgeLabel = paused ? "❚❚" : nil
        tile.display()
    }
}

// MARK: - Rules

/// An "if … then …" rule applied to each video when it's added, or once its details are looked up.
struct MetadataRule: Identifiable, Codable, Equatable {
    enum Trigger: String, Codable, CaseIterable, Identifiable {
        case added, afterLookup
        var id: String { rawValue }
        var label: String { self == .added ? "When a video is added" : "After its details are looked up" }
    }
    enum Field: String, Codable, CaseIterable, Identifiable {
        case fileName, folderPath, kind, title, showName, year, genre, network
        case resolution, width, videoCodec, fileSize, bitRate, audioTracks, surroundTracks, subtitleTracks
        var id: String { rawValue }
        var label: String {
            switch self {
            case .fileName: return "File name"
            case .folderPath: return "Folder path"
            case .kind: return "Kind"
            case .title: return "Title"
            case .showName: return "Show name"
            case .year: return "Year"
            case .genre: return "Genre"
            case .network: return "Network"
            case .resolution: return "Video height (lines)"
            case .width: return "Video width"
            case .videoCodec: return "Video codec"
            case .fileSize: return "File size (MB)"
            case .bitRate: return "Bit rate (Mbit/s)"
            case .audioTracks: return "Audio tracks"
            case .surroundTracks: return "Surround audio tracks"
            case .subtitleTracks: return "Subtitle tracks"
            }
        }
    }
    enum Comparison: String, Codable, CaseIterable, Identifiable {
        case contains, doesNotContain, equals, atLeast, below
        var id: String { rawValue }
        var label: String {
            switch self {
            case .contains: return "contains"
            case .doesNotContain: return "doesn't contain"
            case .equals: return "is"
            case .atLeast: return "is at least"
            case .below: return "is below"
            }
        }
    }
    enum Action: String, Codable, CaseIterable, Identifiable {
        case setKind, setGenre, setTag, setPreset, setMode, setDestination, setFileName
        case removeSurround, removeSubtitles, keepOnlyLanguage, useDescriptionAsTagline
        case skipTVImport, addToQueue
        var id: String { rawValue }
        var label: String {
            switch self {
            case .setKind: return "Set kind to"
            case .setGenre: return "Set genre to"
            case .setTag: return "Set tag"
            case .setPreset: return "Use preset"
            case .setMode: return "Use processing mode"
            case .setDestination: return "Save to folder"
            case .setFileName: return "Name the file"
            case .removeSurround: return "Remove surround audio"
            case .removeSubtitles: return "Remove subtitle tracks"
            case .keepOnlyLanguage: return "Keep only audio and subtitles in"
            case .useDescriptionAsTagline: return "Use the description as tagline"
            case .skipTVImport: return "Don't add to the TV app"
            case .addToQueue: return "Add to the encoding queue"
            }
        }
        var needsValue: Bool {
            ![.skipTVImport, .addToQueue, .removeSurround, .removeSubtitles, .useDescriptionAsTagline].contains(self)
        }
        /// Text values can use tokens such as {Show} and a text function.
        var takesText: Bool { [.setGenre, .setTag, .setFileName].contains(self) }
    }
    /// Tags a rule can set.
    enum Tag: String, Codable, CaseIterable, Identifiable {
        case title, show, year, network, comment, overview, tagline, studio, grouping, album, artist
        case copyright, encodedBy, advisory, definition, finderTags, sortName, sortShow
        var id: String { rawValue }
        var label: String {
            switch self {
            case .title: return "Title"
            case .show: return "Show"
            case .year: return "Year"
            case .network: return "Network"
            case .comment: return "Comments"
            case .overview: return "Description"
            case .tagline: return "Tagline"
            case .studio: return "Studio"
            case .grouping: return "Grouping"
            case .album: return "Album"
            case .artist: return "Artist"
            case .copyright: return "Copyright"
            case .encodedBy: return "Encoded by"
            case .advisory: return "Advisory (clean or explicit)"
            case .definition: return "Definition (0 SD, 1 720p, 2 1080p, 3 4K)"
            case .finderTags: return "Finder tags"
            case .sortName: return "Sort name"
            case .sortShow: return "Sort show"
            }
        }
        func set(_ v: String, on m: inout VideoMetadata) {
            switch self {
            case .title: m.title = v
            case .show: m.showName = v
            case .year: m.year = v
            case .network: m.network = v
            case .comment: m.comment = v
            case .overview: m.overview = v
            case .tagline: m[extra: .tagline] = v
            case .studio: m[extra: .studio] = v
            case .grouping: m[extra: .grouping] = v
            case .album: m[extra: .album] = v
            case .artist: m[extra: .artist] = v
            case .copyright: m[extra: .copyright] = v
            case .encodedBy: m[extra: .encodedBy] = v
            case .advisory: m[extra: .advisory] = v.lowercased()
            case .definition: m[extra: .definition] = v
            case .finderTags: m[extra: .finderTags] = v
            case .sortName: m[extra: .sortName] = v
            case .sortShow: m[extra: .sortShow] = v
            }
        }
    }
    /// A change made to the text before it's used.
    enum TextFunction: String, Codable, CaseIterable, Identifiable {
        case none, capitalize, uppercase, lowercase, strip, replace
        var id: String { rawValue }
        var label: String {
            switch self {
            case .none: return "as typed"
            case .capitalize: return "Capitalised"
            case .uppercase: return "UPPERCASE"
            case .lowercase: return "lowercase"
            case .strip: return "with spaces trimmed"
            case .replace: return "with find and replace"
            }
        }
    }

    var id = UUID()
    var enabled = true
    var trigger: Trigger = .added
    var field: Field = .fileName
    var comparison: Comparison = .contains
    var value = ""
    var action: Action = .setGenre
    var actionValue = ""
    var tag: Tag = .grouping
    var function: TextFunction = .none
    var find = ""
    var replace = ""

    init() {}

    // Rules saved by older versions lack the newer keys.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        trigger = (try? c.decodeIfPresent(Trigger.self, forKey: .trigger)) ?? .added
        field = (try? c.decodeIfPresent(Field.self, forKey: .field)) ?? .fileName
        comparison = (try? c.decodeIfPresent(Comparison.self, forKey: .comparison)) ?? .contains
        value = try c.decodeIfPresent(String.self, forKey: .value) ?? ""
        action = (try? c.decodeIfPresent(Action.self, forKey: .action)) ?? .setGenre
        actionValue = try c.decodeIfPresent(String.self, forKey: .actionValue) ?? ""
        tag = (try? c.decodeIfPresent(Tag.self, forKey: .tag)) ?? .grouping
        function = (try? c.decodeIfPresent(TextFunction.self, forKey: .function)) ?? .none
        find = try c.decodeIfPresent(String.self, forKey: .find) ?? ""
        replace = try c.decodeIfPresent(String.self, forKey: .replace) ?? ""
    }

    var summary: String {
        let what = action == .setTag ? "set \(tag.label.lowercased()) to \(actionValue)"
            : action.needsValue ? "\(action.label.lowercased()) \(actionValue)" : action.label.lowercased()
        return "If \(field.label.lowercased()) \(comparison.label) “\(value)”, \(what)"
    }
}

@MainActor
enum RulesEngine {
    static var rules: [MetadataRule] {
        get {
            guard let data = UserDefaults.standard.data(forKey: AppSettings.Key.rules),
                  let list = try? JSONDecoder().decode([MetadataRule].self, from: data) else { return [] }
            return list
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: AppSettings.Key.rules)
        }
    }

    static func subject(_ field: MetadataRule.Field, _ job: ConversionJob) -> String {
        let m = job.metadata
        let probe = job.probe
        switch field {
        case .fileName: return job.sourceURL.lastPathComponent
        case .folderPath: return job.sourceURL.deletingLastPathComponent().path
        case .kind: return m[extra: .customKind].isEmpty ? m.kind.rawValue : m[extra: .customKind]
        case .title: return m.title
        case .showName: return m.showName
        case .year: return m.year
        case .genre: return m.genre
        case .network: return m.network
        case .resolution: return String(probe?.video?.height ?? 0)
        case .width: return String(probe?.video?.width ?? 0)
        case .videoCodec: return probe?.video?.codec ?? ""
        case .fileSize:
            let bytes = (try? job.sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return String(bytes / 1_000_000)
        case .bitRate:
            let bytes = Double((try? job.sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            let secs = probe?.duration ?? 0
            return secs > 0 ? String(format: "%.1f", bytes * 8 / secs / 1_000_000) : "0"
        case .audioTracks: return String(probe?.audio.count ?? 0)
        case .surroundTracks: return String(probe?.audio.filter { ($0.channels ?? 2) > 2 }.count ?? 0)
        case .subtitleTracks: return String(probe?.subtitles.count ?? 0)
        }
    }

    static func matches(_ rule: MetadataRule, _ job: ConversionJob) -> Bool {
        let a = subject(rule.field, job).lowercased()
        let b = rule.value.lowercased()
        switch rule.comparison {
        case .contains: return !b.isEmpty && a.contains(b)
        case .doesNotContain: return !a.contains(b)
        case .equals: return a == b
        case .atLeast: return (Double(a) ?? 0) >= (Double(b) ?? .infinity)
        case .below: return (Double(a) ?? .infinity) < (Double(b) ?? 0)
        }
    }

    /// The rule's text with tokens such as {Show} filled in and its text function applied.
    static func text(_ rule: MetadataRule, _ m: VideoMetadata) -> String {
        var v = rule.actionValue
        for (k, value) in NamePattern.values(m) { v = v.replacingOccurrences(of: "{\(k)}", with: value) }
        switch rule.function {
        case .none: break
        case .capitalize: v = v.capitalized
        case .uppercase: v = v.uppercased()
        case .lowercase: v = v.lowercased()
        case .strip: v = v.trimmingCharacters(in: .whitespacesAndNewlines)
        case .replace: if !rule.find.isEmpty { v = v.replacingOccurrences(of: rule.find, with: rule.replace) }
        }
        return v
    }

    static func apply(to job: ConversionJob, when trigger: MetadataRule.Trigger = .added) {
        for rule in rules where rule.enabled && rule.trigger == trigger && matches(rule, job) {
            let v = rule.action.takesText ? text(rule, job.metadata) : rule.actionValue
            switch rule.action {
            case .setKind:
                if let kind = MediaKind.allCases.first(where: { $0.rawValue.lowercased() == v.lowercased() }) {
                    job.metadata.kind = kind
                }
            case .setGenre: job.metadata.genre = v
            case .setTag: rule.tag.set(v, on: &job.metadata)
            case .setPreset:
                job.presetOverride = ConversionPreset(rawValue: v) ?? ConversionPreset.allCases.first { $0.label == v }
            case .setMode:
                job.mode = ProcessingMode.allCases.first { $0.rawValue == v || $0.label == v } ?? job.mode
            case .setDestination:
                if !v.isEmpty { job.destinationOverride = URL(fileURLWithPath: v, isDirectory: true) }
            case .setFileName:
                job.metadata.customFileName = v.isEmpty ? nil : v
            case .removeSurround:
                for i in job.audio.indices { job.audio[i].surround = false }
                for i in job.audio.indices where job.audio[i].channels > 2 && job.audio.count > 1 { job.audio[i].include = false }
                if !job.audio.contains(where: \.include), !job.audio.isEmpty { job.audio[0].include = true }
            case .removeSubtitles:
                // Rules are for what comes with the film, not for subtitles you added yourself.
                for i in job.subtitles.indices where !job.subtitles[i].addedByUser { job.subtitles[i].include = false }
            case .keepOnlyLanguage:
                let code = Languages.alpha3(v.trimmingCharacters(in: .whitespaces).lowercased()) ?? v.lowercased()
                if job.audio.contains(where: { $0.language == code }) {
                    for i in job.audio.indices { job.audio[i].include = job.audio[i].language == code }
                }
                for i in job.subtitles.indices where !job.subtitles[i].addedByUser {
                    job.subtitles[i].include = job.subtitles[i].language == code
                }
            case .useDescriptionAsTagline:
                let first = job.metadata.overview.split(separator: ".").first.map { String($0) + "." } ?? ""
                if job.metadata[extra: .tagline].isEmpty { job.metadata[extra: .tagline] = first }
            case .skipTVImport:
                job.addToTV = false
                job.addToRemoteTV = false
            case .addToQueue:
                job.queued = true
            }
            job.appliedRules.append(rule.summary)
        }
    }
}
