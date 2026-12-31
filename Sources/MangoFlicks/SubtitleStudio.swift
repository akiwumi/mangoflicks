import Foundation
import SwiftUI
#if canImport(Translation)
import Translation
#endif

// Study subtitles: stack two or more languages in one track, add reading aids (romaji, pinyin,
// Korean romanization), clean up captions, and translate a missing language with Apple Translation.
// Ideas modelled on GetSubtitle (https://github.com/fpenguin/getsubtitle, MIT License, © 2026 David Hahn).

struct SubtitleCue: Equatable {
    var start: Double
    var end: Double
    var text: String
}

enum SubtitleText {
    // MARK: Reading files

    static func load(_ url: URL) throws -> [SubtitleCue] {
        let text = try SubtitleFiles.decode(Data(contentsOf: url))
        return SubtitleFiles.cues(in: text, format: SubtitleFiles.format(of: text, fallback: url.pathExtension.lowercased()))
    }

    /// SRT and WebVTT. Goes by the timing lines, so a missing or extra blank line loses nothing.
    /// With `keepStyle`, bold, italic and underline tags stay in the text.
    static func parseSRT(_ text: String, keepStyle: Bool = false) -> [SubtitleCue] {
        let normal = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let isVTT = normal.trimmingCharacters(in: .whitespacesAndNewlines.union(["\u{FEFF}"])).hasPrefix("WEBVTT")
        var cues: [SubtitleCue] = []
        var current: (start: Double, end: Double)?
        var body: [String] = []

        func finish(beforeNextCue: Bool) {
            defer { current = nil; body = [] }
            guard let c = current else { return }
            // The next cue's number (and blank lines) were collected along with this cue's text.
            while body.last?.isEmpty == true { body.removeLast() }
            if beforeNextCue, !isVTT, let last = body.last, Int(last) != nil { body.removeLast() }
            var t = body.filter { !$0.isEmpty }.joined(separator: "\n")
            t = stripTags(t, keepStyle: keepStyle)
            if isVTT {
                for (entity, character) in [("&lt;", "<"), ("&gt;", ">"), ("&nbsp;", " "), ("&lrm;", ""), ("&rlm;", ""), ("&amp;", "&")] {
                    t = t.replacingOccurrences(of: entity, with: character)
                }
            }
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { cues.append(SubtitleCue(start: c.start, end: c.end, text: t)) }
        }
        for raw in normal.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.contains("-->") {
                let parts = line.components(separatedBy: "-->")
                if parts.count == 2, let s = time(parts[0]), let e = time(parts[1].split(whereSeparator: \.isWhitespace).first.map(String.init) ?? "") {
                    finish(beforeNextCue: true)
                    current = (s, e)
                    continue
                }
            }
            guard current != nil else { continue }
            // In WebVTT a blank line always ends the cue; notes and styles can follow.
            if line.isEmpty, isVTT { finish(beforeNextCue: false); continue }
            body.append(line)
        }
        finish(beforeNextCue: false)
        return cues.sorted { $0.start < $1.start }
    }

    static func parseASS(_ text: String, keepStyle: Bool = false) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var format: [String] = []
        var inEvents = false
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let lower = line.lowercased()
            if line.hasPrefix("[") {
                inEvents = lower.hasPrefix("[events]")
            } else if inEvents, lower.hasPrefix("format:") {
                format = line.dropFirst(7).split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
            } else if lower.hasPrefix("dialogue:") {
                let n = format.isEmpty ? 10 : format.count
                let fields = line.dropFirst(9).split(separator: ",", maxSplits: n - 1, omittingEmptySubsequences: false)
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                let idx = { (name: String, fallback: Int) in format.firstIndex(of: name) ?? fallback }
                let si = idx("start", 1), ei = idx("end", 2), ti = idx("text", n - 1)
                guard fields.count > max(ti, si, ei), let s = time(fields[si]), let e = time(fields[ei]) else { continue }
                var body = fields[ti]
                // Shapes drawn with \p1 aren't text.
                if body.range(of: #"\{[^}]*\\p[1-9]"#, options: .regularExpression) != nil { continue }
                body = body.replacingOccurrences(of: "\\N", with: "\n").replacingOccurrences(of: "\\n", with: "\n")
                    .replacingOccurrences(of: "\\h", with: " ")
                if keepStyle {
                    body = body.replacingOccurrences(of: #"\{[^}]*\\i1[^}]*\}"#, with: "<i>", options: .regularExpression)
                        .replacingOccurrences(of: #"\{[^}]*\\i0[^}]*\}"#, with: "</i>", options: .regularExpression)
                    let open = body.components(separatedBy: "<i>").count, closed = body.components(separatedBy: "</i>").count
                    if open == 1 { body = body.replacingOccurrences(of: "</i>", with: "") }
                    else if open > closed { body += "</i>" }
                }
                body = body.replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !body.isEmpty { cues.append(SubtitleCue(start: s, end: e, text: body)) }
            }
        }
        return cues.sorted { $0.start < $1.start }
    }

    static func time(_ raw: String) -> Double? {
        let t = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        let parts = t.split(separator: ":").map(String.init)
        guard parts.count >= 2 else { return nil }
        let nums = parts.compactMap(Double.init)
        guard nums.count == parts.count else { return nil }
        return nums.reduce(0) { $0 * 60 + $1 }
    }

    static func stripTags(_ s: String, keepStyle: Bool = false) -> String {
        s.replacingOccurrences(of: keepStyle ? #"<(?!/?[ibuIBU]>)[^>]+>"# : #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
    }

    // MARK: Writing

    static func srt(_ cues: [SubtitleCue]) -> String {
        func ts(_ t: Double) -> String {
            let ms = Int((t * 1000).rounded())
            return String(format: "%02d:%02d:%02d,%03d", ms / 3_600_000, (ms / 60_000) % 60, (ms / 1000) % 60, ms % 1000)
        }
        return cues.enumerated().map { "\($0.offset + 1)\n\(ts($0.element.start)) --> \(ts($0.element.end))\n\($0.element.text)\n" }
            .joined(separator: "\n")
    }

    /// ASS with one style per language: the first language at the bottom, the others stacked above it.
    static func ass(layers: [[SubtitleCue]], names: [String]) -> String {
        func ts(_ t: Double) -> String {
            let cs = Int((t * 100).rounded())
            return String(format: "%d:%02d:%02d.%02d", cs / 360_000, (cs / 6000) % 60, (cs / 100) % 60, cs % 100)
        }
        var out = """
        [Script Info]
        ScriptType: v4.00+
        PlayResX: 1920
        PlayResY: 1080
        WrapStyle: 0

        [V4+ Styles]
        Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding

        """
        let colours = ["&H00FFFFFF", "&H0000E5FF", "&H00B0FFB0", "&H00FFC8A0"]
        for (i, name) in names.enumerated() {
            let size = i == 0 ? 64 : 50
            let margin = 40 + i * 70
            out += "Style: \(name),Helvetica Neue,\(size),\(colours[i % colours.count]),&H000000FF,&H00000000,&H80000000,0,0,0,0,100,100,0,0,1,3,1,2,60,60,\(margin),1\n"
        }
        out += "\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\n"
        for (i, cues) in layers.enumerated() {
            for c in cues {
                let text = c.text.replacingOccurrences(of: "\n", with: "\\N")
                out += "Dialogue: \(i),\(ts(c.start)),\(ts(c.end)),\(names[i]),,0,0,0,,\(text)\n"
            }
        }
        return out
    }

    // MARK: Transforms

    /// Removes hearing-impaired noise ([music], (laughs), SPEAKER:), music notes and optionally joins lines.
    static func clean(_ cues: [SubtitleCue], oneLine: Bool) -> [SubtitleCue] {
        cues.compactMap { c in
            var t = c.text
            t = t.replacingOccurrences(of: #"\[[^\]]*\]|\([^)]*\)|（[^）]*）"#, with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: #"(?m)^[\-–]?\s*[A-Z][A-Z .'\-]{1,30}:\s*"#, with: "", options: .regularExpression)
            t = t.replacingOccurrences(of: #"[♪♫]+"#, with: "", options: .regularExpression)
            let lines = t.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            guard !lines.isEmpty else { return nil }
            return SubtitleCue(start: c.start, end: c.end, text: oneLine ? lines.joined(separator: " ") : lines.joined(separator: "\n"))
        }
    }

    /// The same .ass file with every line's times changed, keeping its styles.
    static func retimeASS(_ text: String, _ time: (Double) -> Double) -> String {
        func stamp(_ t: Double) -> String {
            let cs = Int((max(0, t) * 100).rounded())
            return String(format: "%d:%02d:%02d.%02d", cs / 360_000, (cs / 6000) % 60, (cs / 100) % 60, cs % 100)
        }
        return text.components(separatedBy: "\n").compactMap { line -> String? in
            guard line.lowercased().hasPrefix("dialogue:") else { return line }
            // Start and end are always the second and third fields.
            var fields = line.split(separator: ",", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard fields.count == 4, let start = Self.time(fields[1]), let end = Self.time(fields[2]) else { return line }
            guard time(end) > 0 else { return nil }
            fields[1] = stamp(time(start))
            fields[2] = stamp(time(end))
            return fields.joined(separator: ",")
        }.joined(separator: "\n")
    }

    /// One caption at a time: where cues overlap, their lines are shown together. Text tracks in an
    /// .m4v can't hold overlapping captions.
    static func flatten(_ cues: [SubtitleCue]) -> [SubtitleCue] {
        let sorted = cues.filter { $0.end > $0.start }.sorted { $0.start < $1.start }
        let times = Set(sorted.flatMap { [$0.start, $0.end] }).sorted()
        var out: [SubtitleCue] = []
        var active: [SubtitleCue] = []
        var next = 0
        for (start, end) in zip(times, times.dropFirst()) {
            active.removeAll { $0.end <= start }
            while next < sorted.count, sorted[next].start <= start { active.append(sorted[next]); next += 1 }
            guard !active.isEmpty else { continue }
            var lines: [String] = []
            for c in active where !lines.contains(c.text) { lines.append(c.text) }
            let text = lines.joined(separator: "\n")
            if let last = out.last, last.text == text, last.end == start { out[out.count - 1].end = end }
            else { out.append(SubtitleCue(start: start, end: end, text: text)) }
        }
        return out.filter { $0.end - $0.start >= 0.04 }
    }

    /// Lines from `other` that overlap each cue of `base`, so stacked tracks share the base timing.
    static func align(_ other: [SubtitleCue], to base: [SubtitleCue]) -> [SubtitleCue] {
        base.map { b in
            let text = other.filter { $0.end > b.start + 0.1 && $0.start < b.end - 0.1 }.map(\.text).joined(separator: " ")
            return SubtitleCue(start: b.start, end: b.end, text: text)
        }.filter { !$0.text.isEmpty }
    }
}

/// Pronunciation guides using macOS's own transliteration (no downloads or keys).
enum ReadingAid: String, CaseIterable, Identifiable {
    case none, romaji, kana, pinyin, korean
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "None"
        case .romaji: return "Japanese → romaji"
        case .kana: return "Japanese → hiragana readings"
        case .pinyin: return "Chinese → pinyin"
        case .korean: return "Korean → romanization"
        }
    }

    func apply(_ text: String) -> String {
        switch self {
        case .none: return text
        case .romaji: return Self.japanese(text, kana: false)
        case .kana: return Self.japanese(text, kana: true)
        case .pinyin: return text.applyingTransform(.mandarinToLatin, reverse: false) ?? text
        case .korean: return text.applyingTransform(.toLatin, reverse: false)?
            .applyingTransform(.stripDiacritics, reverse: false) ?? text
        }
    }

    /// Japanese with kanji readings, via the system tokenizer's Latin transcription.
    private static func japanese(_ text: String, kana: Bool) -> String {
        let cf = text as CFString
        let range = CFRangeMake(0, CFStringGetLength(cf))
        let locale = Locale(identifier: "ja") as CFLocale
        guard let tok = CFStringTokenizerCreate(nil, cf, range, kCFStringTokenizerUnitWord, locale) else { return text }
        var out: [String] = []
        while CFStringTokenizerAdvanceToNextToken(tok) != [] {
            let r = CFStringTokenizerGetCurrentTokenRange(tok)
            let piece = (text as NSString).substring(with: NSRange(location: r.location, length: r.length))
            if let latin = CFStringTokenizerCopyCurrentTokenAttribute(tok, kCFStringTokenizerAttributeLatinTranscription) as? String {
                out.append(kana ? (latin.applyingTransform(.latinToHiragana, reverse: false) ?? latin) : latin)
            } else {
                out.append(piece)
            }
        }
        return out.joined(separator: kana ? "" : " ").replacingOccurrences(of: #"\s+([,.!?、。！？])"#, with: "$1", options: .regularExpression)
    }
}

// MARK: - The Study Subtitles window

struct StudySubtitlesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var job: ConversionJob

    @State private var layerIDs: [UUID?] = [nil, nil]
    @State private var aid: ReadingAid = .none
    @State private var aidOnLayer = 0
    @State private var clean = true
    @State private var oneLine = false
    @State private var translateTo = "none"
    @State private var working = false
    @State private var message: String?
    @State private var translationRequest: TranslationRequest?

    private var textTracks: [SubtitleTrack] { job.subtitles.filter { !$0.isImageBased } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Study Subtitles").font(.title3.weight(.semibold))
            Text("Stack languages in one track, add reading aids, clean up captions or translate a missing language. The result is added as a new subtitle track.")
                .font(.caption).foregroundStyle(.secondary)

            GlassSection("Languages to stack") {
                ForEach(layerIDs.indices, id: \.self) { i in
                    FieldRow(i == 0 ? "Main line" : "Line \(i + 1)") {
                        Picker("", selection: $layerIDs[i]) {
                            Text(i == 0 ? "Choose a track" : "None").tag(UUID?.none)
                            ForEach(textTracks) { t in
                                Text("\(Languages.name(t.language)) · \(t.sourceLabel)").tag(Optional(t.id))
                            }
                        }
                        .labelsHidden()
                    }
                }
                HStack {
                    Button("Add a Line") { if layerIDs.count < 4 { layerIDs.append(nil) } }
                        .disabled(layerIDs.count >= 4)
                    if layerIDs.count > 2 {
                        Button("Remove Last") { layerIDs.removeLast() }
                    }
                }
                .controlSize(.small).glassButton()
            }

            GlassSection("Reading aid and clean-up") {
                FieldRow("Reading aid") {
                    Picker("", selection: $aid) { ForEach(ReadingAid.allCases) { Text($0.label).tag($0) } }.labelsHidden()
                }
                if aid != .none {
                    FieldRow("For") {
                        Picker("", selection: $aidOnLayer) {
                            ForEach(layerIDs.indices, id: \.self) { Text($0 == 0 ? "Main line" : "Line \($0 + 1)").tag($0) }
                        }
                        .labelsHidden()
                    }
                }
                Toggle("Remove hearing-impaired notes ([music], (laughs), SPEAKER:)", isOn: $clean)
                Toggle("Join each caption into one line", isOn: $oneLine)
            }

            GlassSection("Translate") {
                FieldRow("Add") {
                    Picker("", selection: $translateTo) {
                        Text("No translation").tag("none")
                        ForEach(["en", "fr", "de", "es", "it", "pt", "nl", "sv", "ja", "ko", "zh", "ar", "ru", "pl", "tr"], id: \.self) {
                            Text("\(Languages.name(Languages.alpha3($0) ?? $0)) translation of the main line").tag($0)
                        }
                    }
                    .labelsHidden()
                }
                Text("Uses Apple Translation on this Mac (macOS 15 or later). Language packs download once, then work offline.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack {
                if let message { Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).glassButton()
                Button {
                    Task { await make() }
                } label: {
                    if working { ProgressView().controlSize(.small) } else { Text("Make Subtitle Track") }
                }
                .keyboardShortcut(.defaultAction)
                .glassButton(prominent: true)
                .disabled(layerIDs.first.flatMap { $0 } == nil || working)
            }
        }
        .controlSize(.large)
        .padding(18)
        .frame(width: 620)
        .background(AmbientBackground(url: job.backdropOrFrame))
        .modifier(TranslationRunner(request: $translationRequest))
        .onAppear {
            if layerIDs[0] == nil { layerIDs[0] = textTracks.first?.id }
        }
    }

    private func cues(for track: SubtitleTrack) async throws -> [SubtitleCue] {
        switch track.source {
        case .file(let url):
            return try SubtitleText.load(url)
        case .embedded(let index, _):
            guard let ffmpeg = FFmpegLocator.ffmpeg else { throw FFmpegError.notInstalled }
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("mf-sub-\(UUID().uuidString).srt")
            try await ProcessRunner().run(ffmpeg, ["-hide_banner", "-y", "-nostdin", "-loglevel", "error",
                                                   "-i", job.sourceURL.path, "-map", "0:\(index)", "-f", "srt", out.path])
            defer { try? FileManager.default.removeItem(at: out) }
            return try SubtitleText.load(out)
        }
    }

    private func make() async {
        working = true
        message = nil
        defer { working = false }
        do {
            let chosen = layerIDs.compactMap { id in id.flatMap { i in job.subtitles.first { $0.id == i } } }
            guard let main = chosen.first else { return }
            var layers: [[SubtitleCue]] = []
            var langs: [String] = []
            for t in chosen {
                var c = try await cues(for: t)
                if clean || oneLine { c = SubtitleText.clean(c, oneLine: oneLine) }
                layers.append(c)
                langs.append(t.language)
            }
            // Translation of the main line.
            if translateTo != "none" {
                message = "Translating…"
                let translated = try await translate(layers[0].map(\.text), from: Languages.alpha2(main.language), to: translateTo)
                layers.append(zip(layers[0], translated).map { SubtitleCue(start: $0.start, end: $0.end, text: $1) })
                langs.append(Languages.alpha3(translateTo) ?? translateTo)
            }
            // Reading aid goes on its own line right above the chosen layer.
            if aid != .none, layers.indices.contains(aidOnLayer) {
                let aided = layers[aidOnLayer].map { SubtitleCue(start: $0.start, end: $0.end, text: aid.apply($0.text)) }
                layers.insert(aided, at: aidOnLayer + 1)
                langs.insert(langs[aidOnLayer], at: aidOnLayer + 1)
            }
            // Align everything to the main line's timing so the lines appear together.
            let base = layers[0]
            let aligned = [base] + layers.dropFirst().map { SubtitleText.align($0, to: base) }

            let names = aligned.indices.map { "L\($0)" }
            let folder = OpenSubtitlesClient.downloadFolder
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let baseName = job.sourceURL.deletingPathExtension().lastPathComponent
            let tag = langs.map { Languages.alpha2($0) }.joined(separator: "+")
            // ASS keeps the stacked layout when burned in; soft tracks get the lines joined in one cue.
            let assURL = folder.appendingPathComponent("\(baseName).\(langs[0]).study-\(tag)-\(UUID().uuidString.prefix(4)).ass")
            try SubtitleText.ass(layers: aligned, names: names).write(to: assURL, atomically: true, encoding: .utf8)

            job.addSubtitleFiles([assURL])
            if let i = job.subtitles.firstIndex(where: { $0.source == .file(assURL) }) {
                job.subtitles[i].language = main.language
                job.subtitles[i].title = "Study: " + langs.map { Languages.name($0) }.joined(separator: " + ")
                    + (aid == .none ? "" : " · \(aid.label.components(separatedBy: "→ ").last ?? "")")
            }
            message = "Added a new study track. Tick Burn in to keep the stacked layout on screen."
            try? await Task.sleep(for: .seconds(1))
            dismiss()
        } catch {
            message = error.localizedDescription
        }
    }

    private func translate(_ lines: [String], from: String, to: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { cont in
            translationRequest = TranslationRequest(lines: lines, from: from, to: to) { result in
                cont.resume(with: result)
            }
        }
    }
}

/// One batch of lines to translate.
struct TranslationRequest: Equatable {
    let id = UUID()
    let lines: [String]
    let from: String
    let to: String
    let completion: (Result<[String], Error>) -> Void
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

enum StudyError: LocalizedError {
    case translationUnavailable
    var errorDescription: String? { "Apple Translation needs macOS 15 or later." }
}

/// Runs Apple Translation through SwiftUI's translationTask (macOS 15+).
struct TranslationRunner: ViewModifier {
    @Binding var request: TranslationRequest?

    func body(content: Content) -> some View {
        #if canImport(Translation)
        if #available(macOS 15, *) {
            content.modifier(TranslationRunner15(request: $request))
        } else {
            content.onChange(of: request) { _, r in
                r?.completion(.failure(StudyError.translationUnavailable))
                request = nil
            }
        }
        #else
        content.onChange(of: request) { _, r in
            r?.completion(.failure(StudyError.translationUnavailable))
            request = nil
        }
        #endif
    }
}

#if canImport(Translation)
@available(macOS 15, *)
struct TranslationRunner15: ViewModifier {
    @Binding var request: TranslationRequest?
    @State private var config: TranslationSession.Configuration?

    func body(content: Content) -> some View {
        content
            .onChange(of: request) { _, r in
                guard let r else { return }
                config = TranslationSession.Configuration(source: Locale.Language(identifier: r.from),
                                                          target: Locale.Language(identifier: r.to))
            }
            .translationTask(config) { session in
                guard let r = request else { return }
                do {
                    let reqs = r.lines.enumerated().map { TranslationSession.Request(sourceText: $0.element, clientIdentifier: String($0.offset)) }
                    let responses = try await session.translations(from: reqs)
                    var out = r.lines
                    for resp in responses {
                        if let i = resp.clientIdentifier.flatMap(Int.init), out.indices.contains(i) { out[i] = resp.targetText }
                    }
                    r.completion(.success(out))
                } catch {
                    r.completion(.failure(error))
                }
                await MainActor.run { request = nil; config = nil }
            }
    }
}
#endif
