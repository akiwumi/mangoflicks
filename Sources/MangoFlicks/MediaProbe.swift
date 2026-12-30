import Foundation

/// The parts of `ffprobe -show_streams -show_format` output that MangoFlicks uses.
/// Codable so a restored queue doesn't need to read every file again.
struct ProbeResult: Codable {
    /// One entry of a stream's (or frame's) side data: Dolby Vision configuration, HDR mastering
    /// display and content light level. ffprobe mixes numbers and strings, so every field is optional.
    struct SideData: Codable {
        var type: String?
        // DOVI configuration record
        var dvProfile: Int?
        var dvLevel: Int?
        var elPresent: Int?
        var blCompatibility: Int?
        // Mastering display metadata ("34000/50000" style rationals)
        var redX: String?, redY: String?, greenX: String?, greenY: String?, blueX: String?, blueY: String?
        var whiteX: String?, whiteY: String?, minLuminance: String?, maxLuminance: String?
        // Content light level
        var maxContent: Int?
        var maxAverage: Int?

        enum CodingKeys: String, CodingKey {
            case type = "side_data_type"
            case dvProfile = "dv_profile", dvLevel = "dv_level", elPresent = "el_present_flag"
            case blCompatibility = "dv_bl_signal_compatibility_id"
            case redX = "red_x", redY = "red_y", greenX = "green_x", greenY = "green_y"
            case blueX = "blue_x", blueY = "blue_y", whiteX = "white_point_x", whiteY = "white_point_y"
            case minLuminance = "min_luminance", maxLuminance = "max_luminance"
            case maxContent = "max_content", maxAverage = "max_average"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            func int(_ k: CodingKeys) -> Int? {
                if let v = try? c.decodeIfPresent(Int.self, forKey: k) { return v }
                if let s = try? c.decodeIfPresent(String.self, forKey: k) { return Int(s) }
                return nil
            }
            func str(_ k: CodingKeys) -> String? {
                if let s = try? c.decodeIfPresent(String.self, forKey: k) { return s }
                if let v = try? c.decodeIfPresent(Int.self, forKey: k) { return String(v) }
                return nil
            }
            type = str(.type)
            dvProfile = int(.dvProfile); dvLevel = int(.dvLevel); elPresent = int(.elPresent)
            blCompatibility = int(.blCompatibility)
            redX = str(.redX); redY = str(.redY); greenX = str(.greenX); greenY = str(.greenY)
            blueX = str(.blueX); blueY = str(.blueY); whiteX = str(.whiteX); whiteY = str(.whiteY)
            minLuminance = str(.minLuminance); maxLuminance = str(.maxLuminance)
            maxContent = int(.maxContent); maxAverage = int(.maxAverage)
        }

        var isDolbyVision: Bool { (type ?? "").localizedCaseInsensitiveContains("DOVI") }
        var isMasteringDisplay: Bool { (type ?? "").localizedCaseInsensitiveContains("Mastering display") }
        var isContentLight: Bool { (type ?? "").localizedCaseInsensitiveContains("Content light") }
    }

    struct Stream: Codable {
        let index: Int
        let codecType: String?
        let codecName: String?
        let width: Int?
        let height: Int?
        let pixFmt: String?
        let channels: Int?
        let tags: [String: String]?
        let disposition: [String: Int]?
        var colorTransfer: String?
        var colorPrimaries: String?
        var colorSpace: String?
        var fieldOrder: String?
        var sideDataList: [SideData]?
        var nbFrames: String?
        var duration: String?

        enum CodingKeys: String, CodingKey {
            case index, width, height, channels, tags, disposition, duration
            case codecType = "codec_type"
            case codecName = "codec_name"
            case pixFmt = "pix_fmt"
            case colorTransfer = "color_transfer"
            case colorPrimaries = "color_primaries"
            case colorSpace = "color_space"
            case fieldOrder = "field_order"
            case sideDataList = "side_data_list"
            case nbFrames = "nb_frames"
        }

        var codec: String { codecName ?? "unknown" }
        /// The stream's own length in seconds. MKV keeps it in a DURATION tag ("01:58:03.120000000").
        var seconds: Double? {
            if let d = duration.flatMap(Double.init), d > 0 { return d }
            guard let tag = tags?.first(where: { $0.key.uppercased().hasPrefix("DURATION") })?.value else { return nil }
            let parts = tag.split(separator: ":").compactMap { Double($0) }
            guard parts.count == 3 else { return nil }
            let total = parts[0] * 3600 + parts[1] * 60 + parts[2]
            return total > 0 ? total : nil
        }
        var language: String? {
            let lang = tags?["language"] ?? tags?["LANGUAGE"]
            return (lang == nil || lang == "und") ? nil : lang
        }
        var title: String? { tags?["title"] ?? tags?["TITLE"] }
        var isAttachedPicture: Bool { (disposition?["attached_pic"] ?? 0) == 1 }
        var isTenBit: Bool {
            let f = pixFmt ?? ""
            return f.contains("10") || f.contains("12")
        }
        /// ffprobe's field order says the picture is interlaced.
        var isInterlacedByFieldOrder: Bool { ["tt", "bb", "tb", "bt"].contains(fieldOrder ?? "") }
        var fieldOrderUnknown: Bool { fieldOrder == nil || fieldOrder == "unknown" }
    }

    struct Format: Codable {
        let duration: String?
        let tags: [String: String]?
    }

    struct Chapter: Codable {
        let startTime: String?
        let tags: [String: String]?
        enum CodingKeys: String, CodingKey {
            case startTime = "start_time", tags
        }
    }

    let streams: [Stream]
    let format: Format
    let chapters: [Chapter]?

    var duration: Double { Double(format.duration ?? "") ?? 0 }
    var video: Stream? { streams.first { $0.codecType == "video" && !$0.isAttachedPicture } }
    var audio: [Stream] { streams.filter { $0.codecType == "audio" } }
    /// How long the picture itself runs (the sound, for audio files). The file's overall length can hide
    /// a missing ending, because subtitles may run on past the last picture.
    var pictureSeconds: Double { (video ?? audio.first)?.seconds ?? duration }
    var subtitles: [Stream] { streams.filter { $0.codecType == "subtitle" } }

    var sourceSummary: String {
        var parts: [String] = []
        if let v = video {
            parts.append("\(v.codec.uppercased()) \(v.width ?? 0)×\(v.height ?? 0)\(v.isTenBit ? " 10-bit" : "")")
            if let hdr = HDRInfo.from(v) { parts.append(hdr.badge) }
            if v.isInterlacedByFieldOrder { parts.append("interlaced") }
        }
        parts.append("\(audio.count) audio")
        parts.append("\(subtitles.count) subtitle")
        if duration > 0 {
            let total = Int(duration)
            parts.append(String(format: "%d:%02d:%02d", total / 3600, (total % 3600) / 60, total % 60))
        }
        return parts.joined(separator: " · ")
    }

    static func probe(_ url: URL) async throws -> ProbeResult {
        guard let ffprobe = FFmpegLocator.ffprobe else { throw FFmpegError.notInstalled }
        let data = try await ProcessRunner().run(ffprobe, [
            "-v", "error", "-print_format", "json", "-show_format", "-show_streams", "-show_chapters", url.path,
        ])
        return try JSONDecoder().decode(ProbeResult.self, from: data)
    }
}

/// HDR10, HLG or Dolby Vision details of a source video.
struct HDRInfo: Equatable, Codable {
    enum Format: String, Codable { case hdr10, hlg, dolbyVision }

    var format: Format
    /// The source's transfer characteristic: "smpte2084" (PQ) or "arib-std-b67" (HLG).
    var transfer: String
    var dvProfile: Int?
    /// Dolby Vision base-layer compatibility: 1 HDR10, 2 SDR, 4 HLG, 6 Blu-ray HDR10, 0 none (profile 5).
    var dvCompatibility: Int?
    var hasEnhancementLayer = false
    /// x265 style: "G(x,y)B(x,y)R(x,y)WP(x,y)L(max,min)".
    var masterDisplay: String?
    /// x265 style: "MaxCLL,MaxFALL".
    var maxCLL: String?

    var badge: String {
        switch format {
        case .hdr10: return "HDR10"
        case .hlg: return "HLG"
        case .dolbyVision: return "Dolby Vision P\(dvProfile.map(String.init) ?? "?")"
        }
    }

    var isPQ: Bool { transfer == "smpte2084" }
    /// Profile 5 has no HDR10 base layer: its colours are only right with Dolby Vision processing.
    var isDVProfile5: Bool { format == .dolbyVision && dvProfile == 5 }
    /// Profile 7 is dual-layer (Blu-ray). The TV app can't play it; the HDR10 base layer can.
    var isDVProfile7: Bool { format == .dolbyVision && dvProfile == 7 }
    /// Profiles 5 and 8.x play in the TV app when copied with a Dolby Vision tag.
    var isPlayableDV: Bool { format == .dolbyVision && (dvProfile == 5 || dvProfile == 8) }

    /// `transfer` overrides the stream's own value (some files only carry it in the first frame).
    static func from(_ v: ProbeResult.Stream, transfer: String? = nil) -> HDRInfo? {
        let trc = transfer ?? v.colorTransfer ?? ""
        let side = v.sideDataList ?? []
        let dovi = side.first(where: \.isDolbyVision)
        var info: HDRInfo
        if let dovi, let profile = dovi.dvProfile {
            let compat = dovi.blCompatibility
            // The base layer's own transfer, for the colour tags of a re-encode.
            let base = compat == 4 ? "arib-std-b67" : (trc.isEmpty || trc == "unknown" ? "smpte2084" : trc)
            info = HDRInfo(format: .dolbyVision, transfer: base, dvProfile: profile, dvCompatibility: compat,
                           hasEnhancementLayer: (dovi.elPresent ?? 0) == 1)
        } else if trc == "smpte2084" {
            info = HDRInfo(format: .hdr10, transfer: trc)
        } else if trc == "arib-std-b67" {
            info = HDRInfo(format: .hlg, transfer: trc)
        } else {
            return nil
        }
        info.merge(side)
        return info
    }

    /// Fills mastering display and content light values from stream or frame side data.
    mutating func merge(_ side: [ProbeResult.SideData]) {
        if masterDisplay == nil, let m = side.first(where: \.isMasteringDisplay) {
            func chroma(_ s: String?) -> Int? { Self.rational(s).map { Int(($0 * 50000).rounded()) } }
            func lum(_ s: String?) -> Int? { Self.rational(s).map { Int(($0 * 10000).rounded()) } }
            if let gx = chroma(m.greenX), let gy = chroma(m.greenY), let bx = chroma(m.blueX), let by = chroma(m.blueY),
               let rx = chroma(m.redX), let ry = chroma(m.redY), let wx = chroma(m.whiteX), let wy = chroma(m.whiteY),
               let maxL = lum(m.maxLuminance), let minL = lum(m.minLuminance) {
                masterDisplay = "G(\(gx),\(gy))B(\(bx),\(by))R(\(rx),\(ry))WP(\(wx),\(wy))L(\(maxL),\(minL))"
            }
        }
        if maxCLL == nil, let c = side.first(where: \.isContentLight), let mc = c.maxContent {
            maxCLL = "\(mc),\(c.maxAverage ?? 0)"
        }
    }

    private static func rational(_ s: String?) -> Double? {
        guard let s else { return nil }
        let parts = s.split(separator: "/").compactMap { Double($0) }
        if parts.count == 2, parts[1] != 0 { return parts[0] / parts[1] }
        return parts.count == 1 ? parts[0] : nil
    }
}

/// Extra, slower checks run once when a video is added.
enum VideoAnalysis {
    /// HDR details. The first frame is read too when the container doesn't say enough: MP4 and TS
    /// keep mastering display values in the HEVC stream, and some files only tag the transfer there.
    static func hdr(of url: URL, probe: ProbeResult) async -> HDRInfo? {
        guard let v = probe.video else { return nil }
        var info = HDRInfo.from(v)
        let needsFrame = info == nil ? v.isTenBit : (info?.masterDisplay == nil || info?.maxCLL == nil)
        guard needsFrame, let ffprobe = FFmpegLocator.ffprobe else { return info }
        struct Frames: Decodable {
            struct Frame: Decodable {
                let colorTransfer: String?
                let sideDataList: [ProbeResult.SideData]?
                enum CodingKeys: String, CodingKey {
                    case colorTransfer = "color_transfer", sideDataList = "side_data_list"
                }
            }
            let frames: [Frame]?
        }
        guard let data = try? await ProcessRunner().run(ffprobe, [
            "-v", "error", "-select_streams", "v:0", "-read_intervals", "%+#1",
            "-show_frames", "-show_entries", "frame=color_transfer,side_data_list", "-print_format", "json", url.path,
        ]), let frame = (try? JSONDecoder().decode(Frames.self, from: data))?.frames?.first else { return info }
        if info == nil { info = HDRInfo.from(v, transfer: frame.colorTransfer) }
        info?.merge(frame.sideDataList ?? [])
        return info
    }

    /// Codecs whose field order is often missing even when the picture is interlaced.
    static let idetCodecs: Set<String> = ["mpeg2video", "vc1", "h264", "mpeg1video", "wmv3"]

    /// Interlaced by field order, or by a quick idet pass over 500 frames when that's unknown.
    static func isInterlaced(_ url: URL, probe: ProbeResult) async -> Bool {
        guard let v = probe.video else { return false }
        if v.isInterlacedByFieldOrder { return true }
        guard v.fieldOrderUnknown, idetCodecs.contains(v.codec), let ffmpeg = FFmpegLocator.ffmpeg else { return false }
        // Skip into the video a little so opening titles and black frames don't decide it.
        let start = probe.duration > 120 ? min(probe.duration * 0.1, 300) : 0
        // Brief and capped: 500 frames, and never more than a minute (a slow network share gives up early).
        let runner = ProcessRunner(stallTimeout: 30, timeLimit: 60)
        do {
            try await runner.run(ffmpeg, ["-hide_banner", "-nostdin", "-loglevel", "info",
                                          "-ss", String(format: "%.1f", start), "-i", url.path,
                                          "-map", "0:\(v.index)", "-filter:v", "idet", "-frames:v", "500",
                                          "-an", "-sn", "-f", "null", "-"])
        } catch {
            return false
        }
        return parseIdet(runner.standardErrorText)
    }

    /// Reads "Multi frame detection: TFF: 410 BFF: 0 Progressive: 80 Undetermined: 10".
    static func parseIdet(_ text: String) -> Bool {
        guard let line = text.split(whereSeparator: \.isNewline).last(where: { $0.contains("Multi frame detection") })
        else { return false }
        func value(_ name: String) -> Int {
            guard let r = line.range(of: name + ":") else { return 0 }
            let rest = line[r.upperBound...].trimmingCharacters(in: .whitespaces)
            return Int(rest.prefix { $0.isNumber }) ?? 0
        }
        let interlaced = value("TFF") + value("BFF")
        let progressive = value("Progressive")
        return interlaced > 20 && interlaced > progressive
    }
}
