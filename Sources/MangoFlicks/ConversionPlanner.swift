import Foundation

struct ConversionSettings {
    var preset: ConversionPreset
    var profile: EncodingProfile
    var useHardware: Bool
    var outputFolder: URL

    static func current() -> ConversionSettings {
        let preset = AppSettings.preset
        return ConversionSettings(
            preset: preset,
            profile: preset.profile,
            useHardware: AppSettings.useHardware,
            outputFolder: AppSettings.outputFolder
        )
    }
}

struct ConversionPlan {
    var arguments: [String]
    var summary: [String]
    var outputHeight: Int
    /// Things worth telling you about the result (added to the job's notes).
    var notes: [String] = []
}

/// Builds the ffmpeg command that turns any source into an Apple-friendly .m4v.
///
/// Track layout follows Apple's own convention so the file plays everywhere:
///  - video: H.264 or HEVC (tagged hvc1), copied when already compatible
///  - per audio language: AAC stereo (default) + AC3 5.1 for surround systems
///  - text subtitles as mov_text; image subtitles (PGS/VobSub) can't go in MP4 and are skipped
///  - embedded cover art and iTunes metadata atoms (stik, tvsh, tvsn, tves, hdvd …)
enum ConversionPlanner {
    static let maxAudioSources = 4

    private enum VideoCodec { case h264, hevc }

    /// Everything about one video that the planner needs.
    struct Job {
        var source: URL
        var probe: ProbeResult
        var metadata: VideoMetadata
        var mode: ProcessingMode = .convert
        var audio: [AudioChoice]
        var subtitles: [SubtitleTrack]
        /// Text subtitles to burn in, already converted to .ass in a temp folder.
        var burnInTextFile: URL?
        /// FFMETADATA file with edited chapters, or nil to copy the source chapters.
        var chaptersFile: URL?
        var artworkFile: URL?
        /// HDR10 / HLG / Dolby Vision details of the source.
        var hdr: HDRInfo?
        /// The source is interlaced.
        var interlaced = false
        /// Deinterlace while re-encoding (convert mode only).
        var deinterlace = false
    }

    /// Convenience used by previews: builds the job from a ConversionJob's current choices.
    static func plan(for job: ConversionJob, source: URL? = nil, settings: ConversionSettings, artworkFile: URL?,
                     burnInTextFile: URL? = nil, chaptersFile: URL? = nil,
                     subtitles: [SubtitleTrack]? = nil, output: URL) -> ConversionPlan? {
        guard let probe = job.probe else { return nil }
        return plan(Job(source: source ?? job.sourceURL, probe: probe, metadata: job.metadata, mode: job.mode,
                        audio: job.audio, subtitles: subtitles ?? job.subtitles, burnInTextFile: burnInTextFile,
                        chaptersFile: chaptersFile, artworkFile: artworkFile, hdr: job.hdr,
                        interlaced: job.interlaced, deinterlace: job.shouldDeinterlace),
                    settings: settings, output: output)
    }

    /// Goes into the file as a text track that can be turned on and off.
    static func isSoftTrack(_ t: SubtitleTrack) -> Bool { t.include && !t.burnIn && !t.isImageBased }

    /// The text tracks in the order they're written, which is the order of the player's menu: your
    /// default, then the ones you added, then those that came with the film, and forced ones last.
    static func softTracks(_ all: [SubtitleTrack]) -> [SubtitleTrack] {
        func rank(_ t: SubtitleTrack) -> Int { t.isDefault ? 0 : t.isForced ? 4 : t.doubtful ? 3 : t.addedByUser ? 1 : 2 }
        return all.filter(isSoftTrack).enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    static func plan(_ job: Job, settings: ConversionSettings, output: URL) -> ConversionPlan {
        let probe = job.probe
        var inputs: [String] = ["-hide_banner", "-y", "-nostdin", "-loglevel", "error",
                                "-progress", "pipe:1", "-nostats", "-i", job.source.path]
        var outputs: [String] = []
        var summary: [String] = []
        var notes: [String] = []
        var nextInput = 1
        let profile = settings.profile

        // Extra inputs first: subtitle files, then the burn-in image track, chapters, artwork.
        let softSubs = softTracks(job.subtitles)
        var subInputs: [UUID: Int] = [:]
        for sub in softSubs {
            if case .file(let url) = sub.source {
                inputs += ["-sub_charenc", "UTF-8", "-i", url.path]
                subInputs[sub.id] = nextInput
                nextInput += 1
            }
        }
        let burn = job.subtitles.first { $0.include && $0.burnIn }
        var burnImageInput: String?
        if let burn, burn.isImageBased {
            switch burn.source {
            case .embedded(let index, _): burnImageInput = "0:\(index)"
            case .file(let url):
                inputs += ["-i", url.path]
                burnImageInput = "\(nextInput):0"
                nextInput += 1
            }
        }
        var chaptersInput: Int?
        if let file = job.chaptersFile {
            inputs += ["-f", "ffmetadata", "-i", file.path]
            chaptersInput = nextInput
            nextInput += 1
        }
        var artworkInput: Int?
        if let art = job.artworkFile {
            inputs += ["-i", art.path]
            artworkInput = nextInput
            nextInput += 1
        }

        // MARK: Video
        var outHeight = probe.video?.height ?? 0
        if let v = probe.video {
            let w = v.width ?? 0
            let h = v.height ?? 0
            let codec = v.codec
            let hdr = job.hdr
            var target: VideoCodec = profile.codec == .h264 ? .h264 : .hevc

            let maxH = profile.maxHeight
            let maxW = maxH > 0 ? maxH * 16 / 9 : 0
            let tooBig = job.mode == .convert && maxH > 0 && (h > maxH + 8 || w > maxW + 16)

            // HDR: kept as HEVC 10-bit, unless the Custom preset asks for tone-mapping to SDR
            // and this ffmpeg has the zscale filter that does it properly.
            let wantsToneMap = job.mode == .convert && profile.toneMapHDR && hdr != nil
            let toneMap = wantsToneMap && FFmpegCapabilities.hasFilter("zscale")
            if wantsToneMap && !toneMap {
                notes.append("Tone-mapping HDR to SDR needs ffmpeg's zscale filter, which this ffmpeg doesn't have, so HDR was kept.")
            }
            let keepHDR = hdr != nil && !toneMap
            var forcedHEVC = false
            if keepHDR && target == .h264 {
                target = .hevc
                forcedHEVC = true
            }

            let deinterlace = job.mode == .convert && job.deinterlace
            let h264OK = codec == "h264" && !v.isTenBit
            let codecOK = target == .h264 ? h264OK : (h264OK || codec == "hevc")
            let mp4Copyable: Set<String> = ["h264", "hevc", "mpeg4", "av1", "mpeg2video", "vp9"]
            // Burning in, deinterlacing (interlaced H.264 included) and tone-mapping all need a re-encode.
            let mustEncode = burn != nil || deinterlace || toneMap
            let copy: Bool
            switch job.mode {
            case .tagOnly, .passthrough: copy = !mustEncode && mp4Copyable.contains(codec)
            case .convert: copy = !mustEncode && profile.copyCompatible && codecOK && !tooBig
            }

            if copy {
                outputs += ["-map", "0:\(v.index)", "-c:v:0", "copy"]
                var line = "Video: keep \(codec.uppercased()) \(w)×\(h) as-is (no quality loss)"
                if codec == "hevc" {
                    if let hdr, hdr.isDVProfile7 {
                        // Dual-layer Dolby Vision: drop the RPU and the enhancement layer, keep the HDR10 base.
                        var bsf: [String] = []
                        if FFmpegCapabilities.hasBSF("dovi_rpu") { bsf.append("dovi_rpu=strip=1") }
                        if FFmpegCapabilities.hasBSF("filter_units") { bsf.append("filter_units=remove_types=62|63") }
                        if !bsf.isEmpty { outputs += ["-bsf:v:0", bsf.joined(separator: ",")] }
                        outputs += ["-tag:v:0", "hvc1"]
                        line += ", HDR10 base layer only"
                        notes.append("Dolby Vision profile 7 (dual layer, from Blu-ray) doesn't play in the TV app, so only its HDR10 base layer was kept.")
                    } else if let hdr, hdr.isPlayableDV {
                        // -strict unofficial makes ffmpeg write the dvcC box the TV app looks for.
                        outputs += ["-tag:v:0", hdr.dvProfile == 5 ? "dvh1" : "hvc1", "-strict", "unofficial"]
                        line += ", \(hdr.badge) kept"
                    } else {
                        outputs += ["-tag:v:0", "hvc1"]
                        if let hdr { line += ", \(hdr.badge) kept" }
                    }
                } else if let hdr {
                    line += ", \(hdr.badge) kept"
                }
                if job.interlaced && job.mode != .convert {
                    line += ". Interlaced video is copied as it is; choose Convert to deinterlace it"
                }
                summary.append(line)
            } else {
                // Before scaling: deinterlace, then tone-map.
                var pre: [String] = []
                if deinterlace { pre.append("bwdif=mode=send_frame") }
                if toneMap {
                    pre.append("zscale=t=linear:npl=100,format=gbrpf32le,zscale=p=bt709,tonemap=tonemap=hable:desat=0,"
                               + "zscale=t=bt709:m=bt709:r=tv,format=yuv420p")
                }
                var post: [String] = []
                if let file = job.burnInTextFile, burn != nil, !(burn?.isImageBased ?? true) {
                    post.append("subtitles=\(file.path)")
                }
                if tooBig {
                    post.append("scale=\(maxW):\(maxH):force_original_aspect_ratio=decrease:force_divisible_by=2")
                    outHeight = maxH
                }
                if let img = burnImageInput {
                    // Image subtitles are overlaid onto the picture, then scaled with it.
                    let head = pre.isEmpty ? "[0:\(v.index)]" : "[0:\(v.index)]\(pre.joined(separator: ","))[vpre];[vpre]"
                    let tail = post.isEmpty ? "" : "," + post.joined(separator: ",")
                    outputs += ["-filter_complex", "\(head)[\(img)]overlay=eof_action=pass\(tail)[vout]",
                                "-map", "[vout]"]
                } else {
                    outputs += ["-map", "0:\(v.index)"]
                    let filters = pre + post
                    if !filters.isEmpty { outputs += ["-filter:v:0", filters.joined(separator: ",")] }
                }
                let tenBit = target == .hevc && (v.isTenBit || keepHDR)
                outputs += videoEncodeArgs(target, tenBit: tenBit, height: outHeight,
                                           quality: profile.quality, hardware: settings.useHardware,
                                           hdr: keepHDR ? hdr : nil)
                let name = target == .h264 ? "H.264" : (tenBit ? "HEVC 10-bit" : "HEVC")
                let engine = settings.useHardware ? "hardware" : "software"
                let size = tooBig ? " \(maxH)p" : ""
                var line = "Video: convert \(codec.uppercased()) → \(name)\(size), \(profile.quality.rawValue) quality (\(engine) encoder)"
                if let hdr {
                    line += toneMap ? ", \(hdr.badge) tone-mapped to SDR" : ", \(hdr.format == .dolbyVision ? (hdr.transfer == "arib-std-b67" ? "HLG" : "HDR10") : hdr.badge) kept"
                }
                if deinterlace { line += ", deinterlaced" }
                if let burn { line += ", with “\(burn.title)” subtitles burned in" }
                if job.mode != .convert && burn != nil { line += ". Burning in subtitles needs a re-encode" }
                summary.append(line)
                if forcedHEVC {
                    notes.append("The source is \(hdr?.badge ?? "HDR"), and H.264 can't carry HDR, so it was encoded as HEVC 10-bit instead.")
                }
                if let hdr, hdr.format == .dolbyVision, !toneMap {
                    if hdr.isDVProfile5 {
                        notes.append("Dolby Vision profile 5 has no HDR10 base layer, so re-encoding it can shift the colours. Keep the video as-is (no resizing, burn-in or deinterlacing) to keep Dolby Vision.")
                    } else {
                        notes.append("Re-encoding drops the Dolby Vision layer; the video keeps its \(hdr.transfer == "arib-std-b67" ? "HLG" : "HDR10") picture.")
                    }
                }
            }
        }

        // MARK: Audio
        var ai = 0
        let stereoRate = "\(profile.stereoBitrate)k"
        let chosenAudio = job.audio.filter(\.include)
        for (n, a) in chosenAudio.enumerated() {
            let lang = a.language == "und" ? "" : " (\(Languages.name(a.language)))"
            let langArgs: (Int) -> [String] = { i in
                a.language == "und" ? [] : ["-metadata:s:a:\(i)", "language=\(a.language)"]
            }
            let keepAsIs = job.mode == .tagOnly && a.gain == 0 && ["aac", "ac3", "eac3", "alac", "mp3"].contains(a.codec)
            let volume: (Int) -> [String] = { i in
                a.gain == 0 ? [] : ["-filter:a:\(i)", "volume=\(String(format: "%.1f", a.gain))dB"]
            }
            let gainNote = a.gain == 0 ? "" : String(format: ", volume %+.0f dB", a.gain)
            if keepAsIs {
                outputs += ["-map", "0:\(a.streamIndex)", "-c:a:\(ai)", "copy",
                            "-disposition:a:\(ai)", n == 0 ? "default" : "0"] + langArgs(ai)
                ai += 1
                summary.append("Audio \(n + 1)\(lang): keep \(a.codec.uppercased()) \(a.channels)ch")
                continue
            }

            outputs += ["-map", "0:\(a.streamIndex)"]
            if a.codec == "aac" && a.channels <= 2 && a.gain == 0 {
                outputs += ["-c:a:\(ai)", "copy"]
            } else {
                outputs += ["-c:a:\(ai)", "aac", "-b:a:\(ai)", stereoRate, "-ac:a:\(ai)", "2"] + volume(ai)
            }
            outputs += ["-disposition:a:\(ai)", n == 0 ? "default" : "0"] + langArgs(ai)
            ai += 1

            if a.channels > 2 && a.surround {
                outputs += ["-map", "0:\(a.streamIndex)"]
                if (a.codec == "ac3" || a.codec == "eac3") && a.gain == 0 {
                    outputs += ["-c:a:\(ai)", "copy"]
                    summary.append("Audio \(n + 1)\(lang): AAC stereo + keep \(a.codec.uppercased()) \(a.channels)ch surround")
                } else {
                    outputs += ["-c:a:\(ai)", "ac3", "-b:a:\(ai)", "640k", "-ac:a:\(ai)", "6"] + volume(ai)
                    summary.append("Audio \(n + 1)\(lang): AAC stereo + \(a.codec.uppercased()) → AC3 5.1 surround\(gainNote)")
                }
                outputs += ["-disposition:a:\(ai)", "0"] + langArgs(ai)
                ai += 1
            } else {
                summary.append("Audio \(n + 1)\(lang): AAC stereo \(stereoRate)\(gainNote)")
            }
        }
        if chosenAudio.isEmpty && !job.audio.isEmpty { summary.append("Audio: none selected") }

        // MARK: Subtitles
        var si = 0
        for sub in softSubs {
            switch sub.source {
            case .embedded(let index, _): outputs += ["-map", "0:\(index)"]
            case .file: outputs += ["-map", "\(subInputs[sub.id] ?? 0):0"]
            }
            // Milliseconds: with ffmpeg's own microseconds, a gap of over 35 minutes between two
            // lines (common in forced tracks) overflows and every later line shows at the wrong time.
            outputs += ["-c:s:\(si)", "mov_text", "-time_base:s:\(si)", "1:1000"]
            if sub.language != "und" { outputs += ["-metadata:s:s:\(si)", "language=\(sub.language)"] }
            if !sub.title.isEmpty { outputs += ["-metadata:s:s:\(si)", "handler_name=\(sub.title)"] }
            var disposition: [String] = []
            if sub.isDefault { disposition.append("default") }
            if sub.isForced { disposition.append("forced") }
            outputs += ["-disposition:s:\(si)", disposition.isEmpty ? "0" : disposition.joined(separator: "+")]
            si += 1
        }
        if si > 0 {
            let names = softSubs.map { Languages.name($0.language) + ($0.isForced ? " (forced)" : "") }
            summary.append("Subtitles: \(names.joined(separator: ", "))")
        }
        let ocrTracks = job.subtitles.filter(\.willOCR)
        if !ocrTracks.isEmpty {
            let names = ocrTracks.map { Languages.name($0.language) + ($0.isForced ? " (forced)" : "") }
            summary.append("Subtitles: \(names.joined(separator: ", ")) read from the picture into text (OCR)")
        }
        let skippedImage = job.subtitles.filter { $0.include && $0.isImageBased && !$0.burnIn && !$0.willOCR }
        if !skippedImage.isEmpty {
            summary.append("Subtitles: \(skippedImage.count) picture-based track(s) skipped (choose Convert to text or Burn in)")
        }

        // MARK: Artwork
        if let art = artworkInput {
            let v = probe.video == nil ? 0 : 1
            outputs += ["-map", "\(art):0", "-c:v:\(v)", "mjpeg", "-disposition:v:\(v)", "attached_pic"]
            summary.append("Artwork: embedded")
        }

        // MARK: Chapters and metadata
        if let c = chaptersInput {
            outputs += ["-map_chapters", "\(c)"]
            summary.append("Chapters: your edited chapter list")
        } else {
            outputs += ["-map_chapters", "0"]
            if let n = probe.chapters?.count, n > 0 { summary.append("Chapters: \(n) kept") }
        }
        outputs += metadataArgs(job.metadata, height: outHeight)
        outputs += ["-max_muxing_queue_size", "4096", "-movflags", "+faststart", "-f", "mp4", output.path]

        return ConversionPlan(arguments: inputs + outputs, summary: summary, outputHeight: outHeight, notes: notes)
    }

    /// Writes chapters in ffmpeg's FFMETADATA format.
    static func writeChapters(_ chapters: [ChapterMark], duration: Double, to url: URL) throws {
        let sorted = chapters.sorted { $0.start < $1.start }
        var text = ";FFMETADATA1\n"
        for (i, c) in sorted.enumerated() {
            let start = Int(c.start * 1000)
            let end = i + 1 < sorted.count ? Int(sorted[i + 1].start * 1000) : Int(max(duration, c.start + 1) * 1000)
            let title = c.title
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "=", with: "\\=")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: "#", with: "\\#")
                .replacingOccurrences(of: "\n", with: " ")
            text += "[CHAPTER]\nTIMEBASE=1/1000\nSTART=\(start)\nEND=\(end)\ntitle=\(title)\n"
        }
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func videoEncodeArgs(_ codec: VideoCodec, tenBit: Bool, height: Int,
                                        quality: VideoQuality, hardware: Bool, hdr: HDRInfo? = nil) -> [String] {
        func rate(_ kbps: Double) -> String { "\(Int(kbps * quality.bitrateFactor))k" }
        let crfOffset: Int
        switch quality {
        case .high: crfOffset = -2
        case .balanced: crfOffset = 0
        case .small: crfOffset = 4
        }
        // HDR colour tags: BT.2020 primaries and matrix, with the source's PQ or HLG transfer.
        let color: [String] = hdr.map {
            ["-color_primaries:v:0", "bt2020", "-color_trc:v:0", $0.transfer, "-colorspace:v:0", "bt2020nc"]
        } ?? []
        switch (codec, hardware) {
        case (.h264, true):
            let br = height >= 2000 ? rate(20000) : height >= 1000 ? rate(8000) : height >= 700 ? rate(5000) : rate(2500)
            return ["-c:v:0", "h264_videotoolbox", "-b:v:0", br, "-profile:v:0", "high",
                    "-pix_fmt:v:0", "yuv420p"]
        case (.h264, false):
            return ["-c:v:0", "libx264", "-crf:v:0", "\(20 + crfOffset)", "-preset:v:0", "medium",
                    "-profile:v:0", "high", "-pix_fmt:v:0", "yuv420p"]
        case (.hevc, true):
            let br = height >= 2000 ? rate(16000) : height >= 1000 ? rate(6000) : height >= 700 ? rate(3500) : rate(1800)
            return ["-c:v:0", "hevc_videotoolbox", "-b:v:0", br,
                    "-profile:v:0", tenBit ? "main10" : "main",
                    "-pix_fmt:v:0", tenBit ? "p010le" : "yuv420p", "-tag:v:0", "hvc1"] + color
        case (.hevc, false):
            var args = ["-c:v:0", "libx265", "-crf:v:0", "\(22 + crfOffset)", "-preset:v:0", "medium",
                        "-pix_fmt:v:0", tenBit ? "yuv420p10le" : "yuv420p", "-tag:v:0", "hvc1"]
            if let hdr {
                var params = ["repeat-headers=1", "colorprim=bt2020", "transfer=\(hdr.transfer)", "colormatrix=bt2020nc"]
                if hdr.isPQ {
                    params.insert(contentsOf: ["hdr10=1", "hdr10-opt=1"], at: 0)
                    if let md = hdr.masterDisplay { params.append("master-display=\(md)") }
                    if let cll = hdr.maxCLL { params.append("max-cll=\(cll)") }
                }
                args += ["-profile:v:0", "main10", "-x265-params", params.joined(separator: ":")] + color
            }
            return args
        }
    }

    private static func metadataArgs(_ m: VideoMetadata, height: Int) -> [String] {
        var meta: [(String, String)] = [
            ("title", m.displayTitle),
            ("sort_name", m.displayTitle),
            ("media_type", String(m.kind.stik)),
            ("hd_video", m[extra: .definition].isEmpty
                ? (height >= 2000 ? "3" : height >= 1000 ? "2" : height >= 700 ? "1" : "0")
                : m[extra: .definition]),
            ("encoder", "MangoFlicks"),
        ]
        if !m[extra: .releaseDate].isEmpty { meta.append(("date", m[extra: .releaseDate])) }
        else if !m.year.isEmpty { meta.append(("date", m.year)) }
        if let created = MetadataPostProcessor.utc(m[extra: .creationDate]) { meta.append(("creation_time", created)) }
        if !m.genre.isEmpty { meta.append(("genre", m.genre)) }
        if !m.overview.isEmpty {
            meta.append(("description", String(m.overview.prefix(255))))
            meta.append(("synopsis", m.overview))
        }
        if !m.comment.isEmpty { meta.append(("comment", m.comment)) }
        switch m.kind {
        case .tvShow:
            if !m.showName.isEmpty { meta.append(("artist", m.showName)) }
            meta += [
                ("show", m.showName),
                ("sort_show", m.showName),
                // The TV app's own convention: album "Show, Season 2", album artist the show.
                ("album", "\(m.showName), Season \(m.season)"),
                ("album_artist", m.showName),
                ("season_number", String(m.season)),
                ("episode_sort", String(m.episode)),
                ("episode_id", m.episodeID),
                ("track", String(m.episode)),
            ]
            if !m.network.isEmpty { meta.append(("network", m.network)) }
        case .podcast, .education:
            // The podcast's or course's author goes in Artist, the podcast name in Album.
            meta += [("album", m.showName), ("album_artist", m.network.isEmpty ? m.showName : m.network),
                     ("track", String(m.episode))]
            if !m.network.isEmpty { meta.append(("artist", m.network)) }
            if m.genre.isEmpty { meta.append(("genre", m.kind == .education ? "Education" : "Podcast")) }
        case .movie, .homeVideo:
            if !m.director.isEmpty { meta.append(("artist", m.director)) }
        }
        return meta.flatMap { ["-metadata", "\($0.0)=\($0.1)"] }
    }

    /// Finds subtitle files that belong to a video: "Film.srt", "Film.en.srt", "Film.eng.forced.ass",
    /// also inside a "Subs" or "Subtitles" folder next to it (checked before any online search).
    static func externalSubtitles(for source: URL) -> [(URL, String?)] {
        let folder = source.deletingLastPathComponent()
        let base = source.deletingPathExtension().lastPathComponent
        let fm = FileManager.default
        var candidates: [URL] = []
        candidates += (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for sub in ["Subs", "subs", "Subtitles", "subtitles"] {
            let dir = folder.appendingPathComponent(sub, isDirectory: true)
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            candidates += files
            // Scene layout: Subs/<video name>/2_English.srt
            let named = dir.appendingPathComponent(base, isDirectory: true)
            candidates += (try? fm.contentsOfDirectory(at: named, includingPropertiesForKeys: nil)) ?? []
        }
        let exts = SubtitleTrack.fileExtensions
        var seen = Set<String>()
        return candidates
            .filter { exts.contains($0.pathExtension.lowercased()) }
            .filter { url in
                let inSubsFolder = url.deletingLastPathComponent() != folder
                return url.lastPathComponent.hasPrefix(base + ".") || namesOnlyLanguage(url, after: base) || (inSubsFolder && isOnlyVideo(source))
                    || url.deletingLastPathComponent().lastPathComponent == base
            }
            .filter { seen.insert($0.path).inserted }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { file in
                let middle = file.deletingPathExtension().lastPathComponent
                let tail = middle.hasPrefix(base) ? String(middle.dropFirst(base.count)) : middle
                let lang = tail.split { !$0.isLetter }
                    .compactMap { Languages.alpha3(String($0)) }.first
                return (file, lang)
            }
    }

    /// Subtitle files next to a video that are for the same film by title and year, or the same episode,
    /// though they're named after another release: "Film.2026.WEB-OTHER.srt" beside "Film.2026.BluRay.mkv".
    /// Also "English.srt" beside the only video in a folder.
    static func similarSubtitles(for source: URL) -> [URL] {
        func plain(_ s: String) -> String {
            var words = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
                .split { !$0.isLetter && !$0.isNumber }.map(String.init)
            while words.count > 1, let last = words.last, isLanguageWord(last) { words.removeLast() }
            return words.joined(separator: " ")
        }
        let folder = source.deletingLastPathComponent()
        let fm = FileManager.default
        let exact = Set(externalSubtitles(for: source).map(\.0.path))
        var files = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for name in ["Subs", "Subtitles"] {
            files += (try? fm.contentsOfDirectory(at: folder.appendingPathComponent(name, isDirectory: true),
                                                  includingPropertiesForKeys: nil)) ?? []
        }
        let film = FilenameParser.parse(source)
        let alone = isOnlyVideo(source)
        return files.filter { url in
            guard SubtitleTrack.fileExtensions.contains(url.pathExtension.lowercased()),
                  !url.lastPathComponent.hasPrefix("."), !exact.contains(url.path) else { return false }
            let name = url.deletingPathExtension().lastPathComponent
            let words = name.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            if alone, !words.isEmpty, words.allSatisfy(isLanguageWord) { return true }
            guard name.count >= 4 else { return false }
            let other = FilenameParser.parse(url)
            guard other.kind == film.kind else { return false }
            switch film.kind {
            case .tvShow:
                return !film.showName.isEmpty && plain(other.showName) == plain(film.showName)
                    && other.season == film.season && other.episode == film.episode
            case .movie:
                return !film.title.isEmpty && plain(other.title) == plain(film.title)
                    && (other.year == film.year || other.year.isEmpty || film.year.isEmpty)
            default:
                return false
            }
        }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    private static func isLanguageWord(_ word: String) -> Bool {
        ["forced", "sdh", "cc", "hi", "default"].contains(word)
            || Languages.alpha3(word).flatMap { Locale.LanguageCode($0).identifier(.alpha2) } != nil
    }

    /// "Film [Forced].srt" or "Film_en.srt", but not "Film 2.srt" or "Film Returns.srt".
    private static func namesOnlyLanguage(_ url: URL, after base: String) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent
        guard name.hasPrefix(base), let next = name.dropFirst(base.count).first, " [(_-".contains(next) else { return false }
        let words = name.dropFirst(base.count).lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        return !words.isEmpty && words.allSatisfy(isLanguageWord)
    }

    /// True when the video is the only one in its folder, so a "Subs" folder must belong to it.
    private static func isOnlyVideo(_ source: URL) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(at: source.deletingLastPathComponent(),
                                                                  includingPropertiesForKeys: nil)) ?? []
        return files.filter { QueueStore.videoExtensions.contains($0.pathExtension.lowercased()) }.count == 1
    }
}
