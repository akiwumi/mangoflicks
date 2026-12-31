import Foundation
import AVFoundation
import Speech
import SwiftUI

/// Makes timed subtitles from a video's speech, entirely on this Mac.
/// macOS 26: Apple's SpeechAnalyzer (long-form, word timings). Earlier macOS: on-device SFSpeechRecognizer.
enum AITranscriber {
    struct Word { var text: String; var start: Double; var end: Double }

    enum TranscribeError: LocalizedError {
        case noAudio, unsupportedLanguage(String), notAllowed, failed(String)
        var errorDescription: String? {
            switch self {
            case .noAudio: return "This video has no audio to transcribe."
            case .unsupportedLanguage(let l): return "On-device transcription doesn't support \(l) on this Mac."
            case .notAllowed: return "Allow Speech Recognition for MangoFlicks in System Settings › Privacy & Security."
            case .failed(let m): return m
            }
        }
    }

    /// Extracts the chosen audio track as 16 kHz mono WAV, which every speech engine reads.
    static func extractAudio(from video: URL, stream: Int?) async throws -> URL {
        guard let ffmpeg = FFmpegLocator.ffmpeg else { throw FFmpegError.notInstalled }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("mf-speech-\(UUID().uuidString).wav")
        var args = ["-hide_banner", "-y", "-nostdin", "-loglevel", "error", "-i", video.path]
        args += stream.map { ["-map", "0:\($0)"] } ?? ["-map", "0:a:0"]
        args += ["-vn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", out.path]
        try await ProcessRunner().run(ffmpeg, args)
        guard FileManager.default.fileExists(atPath: out.path) else { throw TranscribeError.noAudio }
        return out
    }

    /// Transcribes the audio file into words with timings. `progress` gets seconds transcribed so far.
    static func words(audio: URL, locale: Locale, progress: @escaping @Sendable (Double) -> Void) async throws -> [Word] {
        if #available(macOS 26, *) {
            return try await modernWords(audio: audio, locale: locale, progress: progress)
        }
        return try await legacyWords(audio: audio, locale: locale)
    }

    @available(macOS 26, *)
    private static func modernWords(audio: URL, locale: Locale, progress: @escaping @Sendable (Double) -> Void) async throws -> [Word] {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw TranscribeError.unsupportedLanguage(locale.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
        }
        let transcriber = SpeechTranscriber(locale: supported, transcriptionOptions: [], reportingOptions: [],
                                            attributeOptions: [.audioTimeRange])
        // Downloads the language model the first time (managed by macOS, shared with other apps).
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await install.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let file = try AVAudioFile(forReading: audio)

        let collector = Task { () -> [Word] in
            var words: [Word] = []
            for try await result in transcriber.results {
                var lastEnd = 0.0
                for run in result.text.runs {
                    let piece = String(result.text[run.range].characters)
                    guard let range = run.audioTimeRange else {
                        if !piece.trimmingCharacters(in: .whitespaces).isEmpty, var last = words.popLast() {
                            last.text += piece
                            words.append(last)
                        }
                        continue
                    }
                    let start = range.start.seconds, end = range.end.seconds
                    let trimmed = piece.trimmingCharacters(in: .whitespaces)
                    guard !trimmed.isEmpty else { continue }
                    words.append(Word(text: trimmed, start: start, end: end))
                    lastEnd = end
                }
                if lastEnd > 0 { progress(lastEnd) }
            }
            return words
        }
        if let last = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: last)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await collector.value
    }

    private static func legacyWords(audio: URL, locale: Locale) async throws -> [Word] {
        let status = await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0) } }
        guard status == .authorized else { throw TranscribeError.notAllowed }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.supportsOnDeviceRecognition else {
            throw TranscribeError.unsupportedLanguage(locale.identifier)
        }
        let request = SFSpeechURLRecognitionRequest(url: audio)
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = false
        request.addsPunctuation = true
        return try await withCheckedThrowingContinuation { cont in
            var finished = false
            recognizer.recognitionTask(with: request) { result, error in
                guard !finished else { return }
                if let error { finished = true; cont.resume(throwing: TranscribeError.failed(error.localizedDescription)); return }
                guard let result, result.isFinal else { return }
                finished = true
                cont.resume(returning: result.bestTranscription.segments.map {
                    Word(text: $0.substring, start: $0.timestamp, end: $0.timestamp + $0.duration)
                })
            }
        }
    }

    /// Groups words into readable captions: up to 2 lines of about 42 characters and 6 seconds,
    /// breaking at pauses and sentence ends.
    static func cues(from words: [Word], maxChars: Int = 84, maxDuration: Double = 6) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var current: [Word] = []
        func flush() {
            guard let first = current.first, let last = current.last else { return }
            let text = wrap(current.map(\.text).joined(separator: " "), width: maxChars / 2)
            cues.append(SubtitleCue(start: first.start, end: max(last.end, first.start + 0.8), text: text))
            current = []
        }
        for w in words {
            if let last = current.last {
                let length = current.map(\.text).joined(separator: " ").count + w.text.count + 1
                let pause = w.start - last.end
                let sentenceEnd = last.text.last.map { ".!?。！？".contains($0) } ?? false
                if pause > 0.8 || length > maxChars || w.end - (current.first?.start ?? w.start) > maxDuration
                    || (sentenceEnd && length > maxChars / 3) {
                    flush()
                }
            }
            current.append(w)
        }
        flush()
        // Don't let a caption run into the next one.
        for i in cues.indices.dropLast() where cues[i].end > cues[i + 1].start {
            cues[i].end = max(cues[i].start + 0.3, cues[i + 1].start - 0.05)
        }
        return cues
    }

    private static func wrap(_ text: String, width: Int) -> String {
        guard text.count > width else { return text }
        let words = text.split(separator: " ")
        var best = text, bestDiff = Int.max
        for i in 1..<words.count {
            let a = words[..<i].joined(separator: " "), b = words[i...].joined(separator: " ")
            let diff = abs(a.count - b.count)
            if diff < bestDiff { bestDiff = diff; best = a + "\n" + b }
        }
        return best
    }
}

// MARK: - Create Subtitles with AI window

struct AISubtitlesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var job: ConversionJob
    @State private var language = "en-US"
    @State private var audioStream: Int?
    @State private var translateTo = "none"
    @State private var working = false
    @State private var done = 0.0
    @State private var stage = ""
    @State private var message: String?
    @State private var task: Task<Void, Never>?
    @State private var translationRequest: TranslationRequest?

    private var duration: Double { job.probe?.duration ?? 0 }
    static let spoken: [(String, String)] = [
        ("en-US", "English (US)"), ("en-GB", "English (UK)"), ("fr-FR", "French"), ("de-DE", "German"),
        ("es-ES", "Spanish (Spain)"), ("es-MX", "Spanish (Mexico)"), ("it-IT", "Italian"), ("pt-BR", "Portuguese (Brazil)"),
        ("pt-PT", "Portuguese (Portugal)"), ("nl-NL", "Dutch"), ("sv-SE", "Swedish"), ("da-DK", "Danish"),
        ("nb-NO", "Norwegian"), ("fi-FI", "Finnish"), ("ja-JP", "Japanese"), ("ko-KR", "Korean"),
        ("zh-CN", "Chinese (Mandarin)"), ("yue-CN", "Cantonese"), ("ru-RU", "Russian"), ("pl-PL", "Polish"),
        ("tr-TR", "Turkish"), ("ar-SA", "Arabic"), ("hi-IN", "Hindi"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "waveform.badge.mic").font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Create Subtitles with AI").font(.title3.weight(.semibold))
                    Text("Listens to the dialogue and writes timed subtitles. Everything runs on this Mac; nothing is uploaded.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }

            GlassSection("Speech") {
                FieldRow("Language") {
                    Picker("", selection: $language) {
                        ForEach(Self.spoken, id: \.0) { Text($0.1).tag($0.0) }
                    }
                    .labelsHidden()
                }
                if job.audio.count > 1 {
                    FieldRow("Audio track") {
                        Picker("", selection: $audioStream) {
                            ForEach(job.audio) { a in
                                Text("\(Languages.name(a.language)) · \(a.codec.uppercased()) \(a.channels)ch").tag(Optional(a.streamIndex))
                            }
                        }
                        .labelsHidden()
                    }
                }
                FieldRow("Also add") {
                    Picker("", selection: $translateTo) {
                        Text("No translation").tag("none")
                        ForEach(["en", "fr", "de", "es", "it", "pt", "nl", "sv", "ja", "ko", "zh"], id: \.self) {
                            Text("\(Languages.name(Languages.alpha3($0) ?? $0)) translation").tag($0)
                        }
                    }
                    .labelsHidden()
                }
            }

            if working || done > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    if duration > 0 && done > 0 {
                        ProgressView(value: min(done / duration, 1))
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    Text(stage).font(.caption).foregroundStyle(.secondary)
                }
            }

            Text("The first run for a language downloads Apple's speech model. Expect roughly a few minutes per hour of video on Apple silicon. Check the result: AI subtitles can mishear names.")
                .font(.caption2).foregroundStyle(.secondary)

            HStack {
                if let message { Text(message).font(.caption).foregroundStyle(.orange).lineLimit(3) }
                Spacer()
                Button(working ? "Stop" : "Cancel") {
                    task?.cancel()
                    if !working { dismiss() }
                }
                .keyboardShortcut(.cancelAction).glassButton()
                Button("Create Subtitles") { start() }
                    .keyboardShortcut(.defaultAction)
                    .glassButton(prominent: true)
                    .disabled(working || job.audio.isEmpty)
            }
        }
        .controlSize(.large)
        .padding(18)
        .frame(width: 560)
        .background(AmbientBackground(url: job.backdropOrFrame))
        .modifier(TranslationRunner(request: $translationRequest))
        .onAppear {
            audioStream = job.audio.first(where: \.include)?.streamIndex ?? job.audio.first?.streamIndex
            if let lang = job.audio.first?.language, lang != "und" {
                let two = Languages.alpha2(lang)
                if let match = Self.spoken.first(where: { $0.0.hasPrefix(two + "-") }) { language = match.0 }
            }
        }
    }

    private func start() {
        working = true
        message = nil
        done = 0
        task = Task {
            defer { working = false }
            var audioFile: URL?
            do {
                stage = "Extracting audio…"
                let audio = try await AITranscriber.extractAudio(from: job.sourceURL, stream: audioStream)
                audioFile = audio
                stage = "Transcribing…"
                let words = try await AITranscriber.words(audio: audio, locale: Locale(identifier: language)) { seconds in
                    Task { @MainActor in
                        done = seconds
                        stage = "Transcribing… \(Int(seconds / 60)) of \(Int(duration / 60)) minutes"
                    }
                }
                try Task.checkCancellation()
                let cues = AITranscriber.cues(from: words)
                guard !cues.isEmpty else { throw AITranscriber.TranscribeError.failed("No speech was recognised. Try another language or audio track.") }
                let lang3 = Languages.alpha3(String(language.prefix(while: { $0 != "-" }))) ?? "und"
                try add(cues, language: lang3, title: "\(Languages.name(lang3)) (AI)")

                if translateTo != "none" {
                    stage = "Translating…"
                    let lines = try await translate(cues.map(\.text), from: String(language.prefix(while: { $0 != "-" })), to: translateTo)
                    let translated = zip(cues, lines).map { SubtitleCue(start: $0.start, end: $0.end, text: $1) }
                    let t3 = Languages.alpha3(translateTo) ?? translateTo
                    try add(translated, language: t3, title: "\(Languages.name(t3)) (AI translation)")
                }
                stage = "Done: \(cues.count) subtitles added to Tracks."
                try? await Task.sleep(for: .seconds(1.2))
                dismiss()
            } catch is CancellationError {
                stage = "Stopped."
            } catch {
                message = error.localizedDescription
                stage = ""
            }
            if let audioFile { try? FileManager.default.removeItem(at: audioFile) }
        }
    }

    private func add(_ cues: [SubtitleCue], language: String, title: String) throws {
        let folder = OpenSubtitlesClient.downloadFolder
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = job.sourceURL.deletingPathExtension().lastPathComponent
        let url = folder.appendingPathComponent("\(base).\(language).ai-\(UUID().uuidString.prefix(4)).srt")
        try SubtitleText.srt(cues).write(to: url, atomically: true, encoding: .utf8)
        job.addSubtitleFiles([url])
        if let i = job.subtitles.firstIndex(where: { $0.source == .file(url) }) {
            job.subtitles[i].language = language
            job.subtitles[i].title = title
            job.subtitles[i].fitTiming = false   // made from this film's own sound
        }
    }

    private func translate(_ lines: [String], from: String, to: String) async throws -> [String] {
        try await withCheckedThrowingContinuation { cont in
            translationRequest = TranslationRequest(lines: lines, from: from, to: to) { cont.resume(with: $0) }
        }
    }
}
