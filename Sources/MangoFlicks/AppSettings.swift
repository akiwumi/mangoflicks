import Foundation

/// What happens to the original after a successful conversion. Originals are only ever moved to the
/// Trash (never deleted), and MangoFlicks never empties the Trash, so they can always be put back.
enum AfterConversion: String, CaseIterable, Identifiable {
    case keep, trash
    var id: String { rawValue }
    var label: String {
        switch self {
        case .keep: return "Keep the original"
        case .trash: return "Move the original to the Trash"
        }
    }
}

/// When interlaced video is deinterlaced while re-encoding.
enum DeinterlaceMode: String, CaseIterable, Identifiable, Codable {
    case automatic, always, never
    var id: String { rawValue }
    var label: String {
        switch self {
        case .automatic: return "Automatic"
        case .always: return "Always"
        case .never: return "Never"
        }
    }
}

/// Which service is asked first for TV shows.
enum TVShowSource: String, CaseIterable, Identifiable {
    case tmdbFirst, tvdbFirst
    var id: String { rawValue }
    var label: String { self == .tmdbFirst ? "TMDb first" : "TheTVDB first" }
}

enum VideoQuality: String, CaseIterable, Identifiable {
    case high, balanced, small
    var id: String { rawValue }
    var label: String {
        switch self {
        case .high: return "High (bigger files)"
        case .balanced: return "Balanced"
        case .small: return "Small (lower quality)"
        }
    }
    var bitrateFactor: Double {
        switch self {
        case .high: return 1.5
        case .balanced: return 1.0
        case .small: return 0.6
        }
    }
}

enum VideoCodecChoice: String, CaseIterable, Identifiable {
    case h264, hevc
    var id: String { rawValue }
    var label: String { self == .h264 ? "H.264 (every device)" : "HEVC / H.265 (smaller, newer devices)" }
}

enum AppSettings {
    enum Key {
        static let outputFolder = "outputFolder"
        static let preset = "preset"
        static let useHardware = "useHardware"
        static let addToTV = "addToTV"
        static let addToRemoteTV = "addToRemoteTV"
        static let remoteTVFolder = "remoteTVFolder"
        static let afterConversion = "afterConversion"
        static let tmdbKey = "tmdbKey"
        static let includeAdult = "includeAdult"
        static let ratingsCountry = "ratingsCountry"
        static let autoLookup = "autoLookup"
        static let ffmpegFolder = "ffmpegFolder"
        static let metadataLanguage = "metadataLanguage"
        static let encodeLocallyForNetwork = "encodeLocallyForNetwork"
        static let autoStart = "autoStart"
        static let movieArtStyle = "movieArtStyle"
        static let defaultMode = "defaultMode"
        static let appearance = "appearance"
        static let rules = "rules"
        static let queueLayout = "queueLayout"
        static let groupShows = "groupShows"
        static let tvArtStyle = "tvArtStyle"
        static let openSubtitlesKey = "openSubtitlesKey"
        static let wyzieKey = "wyzieKey"
        static let subdlKey = "subdlKey"
        static let subtitleProvider = "subtitleProvider"
        static let openSubtitlesUser = "openSubtitlesUser"
        static let subtitleLanguages = "subtitleLanguages"
        static let holdUncertain = "holdUncertain"
        static let watchFolders = "watchFolders"
        static let watchEnabled = "watchEnabled"
        static let watchSeen = "watchSeen"
        static let deinterlace = "deinterlace"
        static let tvdbKey = "tvdbKey"
        static let tvdbPin = "tvdbPin"
        static let tvShowSource = "tvShowSource"
        static let matchCorrections = "matchCorrections"
        static let notifyDone = "notifyDone"
        static let notifyFailed = "notifyFailed"
        static let notifyQueue = "notifyQueue"
        static let showMenuBar = "showMenuBar"
        static let showSplash = "showSplash"
        static let customToneMap = "customToneMap"
        // Custom preset
        static let customCodec = "customCodec"
        static let customMaxHeight = "customMaxHeight"
        static let customQuality = "customQuality"
        static let customCopyCompatible = "customCopyCompatible"
        static let customSurround = "customSurround"
        static let customStereoBitrate = "customStereoBitrate"
        static let customSubtitles = "customSubtitles"
    }

    static var defaultOutputFolder: String {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Movies/MangoFlicks").path
    }

    static func registerDefaults() {
        // 0.5: the tactile design follows the Mac's light or dark mode. Earlier versions could leave the app
        // pinned to Light or Dark, so move everyone back to Match System once; they can still pick one after.
        let followsMac = "appearanceFollowsMac.0.5"
        if !d.bool(forKey: followsMac) {
            d.set(AppAppearance.system.rawValue, forKey: Key.appearance)
            d.set(true, forKey: followsMac)
        }
        UserDefaults.standard.register(defaults: [
            Key.outputFolder: defaultOutputFolder,
            Key.preset: ConversionPreset.smart.rawValue,
            Key.useHardware: true,
            Key.addToTV: true,
            Key.addToRemoteTV: false,
            Key.remoteTVFolder: "",
            Key.afterConversion: AfterConversion.keep.rawValue,
            Key.tmdbKey: "",
            Key.autoLookup: true,
            Key.ffmpegFolder: "",
            Key.metadataLanguage: "en-US",
            Key.encodeLocallyForNetwork: true,
            Key.autoStart: false,
            Key.movieArtStyle: MovieArtStyle.poster.rawValue,
            Key.defaultMode: ProcessingMode.convert.rawValue,
            Key.appearance: AppAppearance.system.rawValue,
            Key.queueLayout: "grid",
            Key.groupShows: true,
            Key.tvArtStyle: TVArtStyle.seasonPoster.rawValue,
            Key.openSubtitlesKey: "",
            Key.wyzieKey: "",
            Key.subdlKey: "",
            Key.subtitleProvider: "both",
            Key.openSubtitlesUser: "",
            Key.subtitleLanguages: "en",
            Key.holdUncertain: true,
            Key.watchFolders: [String](),
            Key.watchEnabled: false,
            Key.watchSeen: [String](),
            Key.deinterlace: DeinterlaceMode.automatic.rawValue,
            Key.tvdbKey: "",
            Key.tvdbPin: "",
            Key.tvShowSource: TVShowSource.tmdbFirst.rawValue,
            Key.notifyDone: true,
            Key.notifyFailed: true,
            Key.notifyQueue: true,
            Key.showMenuBar: true,
            Key.showSplash: true,
            Key.customToneMap: false,
            Key.customCodec: VideoCodecChoice.hevc.rawValue,
            Key.customMaxHeight: 0,
            Key.customQuality: VideoQuality.balanced.rawValue,
            Key.customCopyCompatible: true,
            Key.customSurround: true,
            Key.customStereoBitrate: 192,
            Key.customSubtitles: true,
        ])
        // Permanent deletion was removed: a stored "delete" choice now moves originals to the Trash.
        if d.string(forKey: Key.afterConversion) == "delete" {
            d.set(AfterConversion.trash.rawValue, forKey: Key.afterConversion)
        }
    }

    private static var d: UserDefaults { .standard }

    static var outputFolder: URL {
        let path = d.string(forKey: Key.outputFolder) ?? defaultOutputFolder
        return URL(fileURLWithPath: path.isEmpty ? defaultOutputFolder : path, isDirectory: true)
    }
    static var preset: ConversionPreset {
        ConversionPreset(rawValue: d.string(forKey: Key.preset) ?? "") ?? .smart
    }
    static var useHardware: Bool { d.bool(forKey: Key.useHardware) }
    static var addToTV: Bool { d.bool(forKey: Key.addToTV) }
    static var addToRemoteTV: Bool { d.bool(forKey: Key.addToRemoteTV) }
    static var remoteTVFolder: URL? {
        let path = d.string(forKey: Key.remoteTVFolder) ?? ""
        return path.isEmpty ? nil : URL(fileURLWithPath: path, isDirectory: true)
    }
    static var afterConversion: AfterConversion {
        AfterConversion(rawValue: d.string(forKey: Key.afterConversion) ?? "") ?? .keep
    }
    static var deinterlace: DeinterlaceMode {
        DeinterlaceMode(rawValue: d.string(forKey: Key.deinterlace) ?? "") ?? .automatic
    }
    static var tvdbKey: String {
        (d.string(forKey: Key.tvdbKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var tvdbPin: String {
        (d.string(forKey: Key.tvdbPin) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var tvShowSource: TVShowSource {
        TVShowSource(rawValue: d.string(forKey: Key.tvShowSource) ?? "") ?? .tmdbFirst
    }
    static var notifyDone: Bool { d.bool(forKey: Key.notifyDone) }
    static var notifyFailed: Bool { d.bool(forKey: Key.notifyFailed) }
    static var notifyQueue: Bool { d.bool(forKey: Key.notifyQueue) }
    static var encodeLocallyForNetwork: Bool { d.bool(forKey: Key.encodeLocallyForNetwork) }
    static var autoStart: Bool { d.bool(forKey: Key.autoStart) }
    static var defaultMode: ProcessingMode {
        ProcessingMode(rawValue: d.string(forKey: Key.defaultMode) ?? "") ?? .convert
    }
    static var appearance: AppAppearance {
        AppAppearance(rawValue: d.string(forKey: Key.appearance) ?? "") ?? .system
    }
    static var movieArtStyle: MovieArtStyle {
        MovieArtStyle(rawValue: d.string(forKey: Key.movieArtStyle) ?? "") ?? .poster
    }
    static var tvArtStyle: TVArtStyle {
        TVArtStyle(rawValue: d.string(forKey: Key.tvArtStyle) ?? "") ?? .seasonPoster
    }
    static var wyzieKey: String {
        (d.string(forKey: Key.wyzieKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var openSubtitlesKey: String {
        (d.string(forKey: Key.openSubtitlesKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var openSubtitlesUser: String {
        (d.string(forKey: Key.openSubtitlesUser) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Two-letter codes, comma separated, e.g. "en,fr".
    static var subtitleLanguages: String {
        let l = (d.string(forKey: Key.subtitleLanguages) ?? "en").replacingOccurrences(of: " ", with: "")
        return l.isEmpty ? "en" : l.lowercased()
    }
    static var holdUncertain: Bool { d.bool(forKey: Key.holdUncertain) }
    static var watchEnabled: Bool { d.bool(forKey: Key.watchEnabled) }
    static var watchFolders: [String] {
        get { d.stringArray(forKey: Key.watchFolders) ?? [] }
        set { d.set(newValue, forKey: Key.watchFolders) }
    }
    /// Files already picked up from watch folders, so kept originals aren't converted twice.
    static var watchSeen: Set<String> {
        get { Set(d.stringArray(forKey: Key.watchSeen) ?? []) }
        set { d.set(Array(newValue.suffix(5000)), forKey: Key.watchSeen) }
    }
    /// The user's own TMDb key when they've set one, otherwise the key built into the app.
    static var tmdbKey: String {
        let own = ownTMDbKey
        return own.isEmpty ? builtInTMDbKey : own
    }
    static var ownTMDbKey: String {
        (d.string(forKey: Key.tmdbKey) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var builtInTMDbKey: String {
        (Bundle.main.object(forInfoDictionaryKey: "MFBuiltInTMDbKey") as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    static var includeAdult: Bool { d.bool(forKey: Key.includeAdult) }
    static var ratingsCountry: String { d.string(forKey: Key.ratingsCountry) ?? "" }
    static var autoLookup: Bool { d.bool(forKey: Key.autoLookup) }
    static var ffmpegFolder: String { d.string(forKey: Key.ffmpegFolder) ?? "" }
    static var metadataLanguage: String {
        let l = d.string(forKey: Key.metadataLanguage) ?? "en-US"
        return l.isEmpty ? "en-US" : l
    }

    static var customProfile: EncodingProfile {
        EncodingProfile(
            codec: VideoCodecChoice(rawValue: d.string(forKey: Key.customCodec) ?? "") ?? .hevc,
            maxHeight: d.integer(forKey: Key.customMaxHeight),
            quality: VideoQuality(rawValue: d.string(forKey: Key.customQuality) ?? "") ?? .balanced,
            copyCompatible: d.bool(forKey: Key.customCopyCompatible),
            includeSurround: d.bool(forKey: Key.customSurround),
            stereoBitrate: max(96, d.integer(forKey: Key.customStereoBitrate)),
            keepSubtitles: d.bool(forKey: Key.customSubtitles),
            toneMapHDR: d.bool(forKey: Key.customToneMap)
        )
    }
}

/// Whether a folder lives on a network share (SMB, AFP, NFS) rather than a local disk.
enum VolumeInfo {
    static func isNetwork(_ url: URL) -> Bool {
        var probe = url
        // Walk up to the nearest existing folder so we can ask about its volume.
        while !FileManager.default.fileExists(atPath: probe.path), probe.pathComponents.count > 1 {
            probe.deleteLastPathComponent()
        }
        let values = try? probe.resourceValues(forKeys: [.volumeIsLocalKey])
        return values?.volumeIsLocal == false
    }

    /// For a path under /Volumes, whether that volume is currently mounted.
    static func isReachable(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.pathComponents
        if parts.count >= 3, parts[1] == "Volumes" {
            return FileManager.default.fileExists(atPath: "/Volumes/" + parts[2])
        }
        return true
    }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: return "Match the Mac"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}
