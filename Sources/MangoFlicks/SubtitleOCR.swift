import Foundation
import Vision
import CoreGraphics
import ImageIO

/// Lets work that isn't a single ffmpeg process (like OCR) be paused and cancelled from the queue.
final class JobControl: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var paused = false

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelled }
    var isPaused: Bool { lock.lock(); defer { lock.unlock() }; return paused }
    func cancel() { lock.lock(); cancelled = true; lock.unlock() }
    func setPaused(_ on: Bool) { lock.lock(); paused = on; lock.unlock() }

    /// Waits while paused; throws once cancelled.
    func checkpoint() async throws {
        while isPaused && !isCancelled { try? await Task.sleep(for: .milliseconds(300)) }
        if isCancelled { throw FFmpegError.cancelled }
    }
}

/// Turns picture subtitles (PGS from Blu-ray, VobSub from DVD, DVB from TV recordings) into an .srt
/// with Apple's Vision text recognition.
///
/// ffmpeg draws the subtitle stream onto a black canvas four times a second ("sub2video"), so frame n
/// shows what's on screen at n/4 seconds. Black frames are skipped cheaply, a frame that looks exactly
/// like the one before reuses its text, and runs of the same text become one cue.
enum SubtitleOCR {
    static let framesPerSecond = 4

    struct Result {
        let file: URL
        let cueCount: Int
    }

    static func convert(track: SubtitleTrack, source: URL, probe: ProbeResult, folder: URL,
                        control: JobControl, runner: ProcessRunner,
                        progress: @escaping (Double) -> Void) async throws -> Result {
        guard let ffmpeg = FFmpegLocator.ffmpeg else { throw FFmpegError.notInstalled }
        let input: URL
        let streamSpec: String
        var width = probe.video?.width ?? 1920
        var height = probe.video?.height ?? 1080
        switch track.source {
        case .embedded(let index, _):
            input = source
            streamSpec = "0:\(index)"
            // PGS and DVB streams know their own canvas size, which can differ from the video's.
            if let s = probe.streams.first(where: { $0.index == index }), let w = s.width, let h = s.height, w > 0, h > 0 {
                width = w
                height = h
            }
        case .file(let url):
            input = url
            streamSpec = "0:0"
        }

        let frames = folder.appendingPathComponent("ocr-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: frames) }

        // 1. Render the subtitles to grey PNG frames (half the progress bar). The overlay runs at the
        // subtitle's own canvas size so positions are right, then the picture is scaled to at most
        // 1280 wide and mpdecimate keeps only frames where the subtitle changed. With -frame_pts each
        // file is named by its frame number at 4 fps, so the name says when it appears.
        let fps = framesPerSecond
        let duration = probe.duration
        // The black canvas lasts as long as the video: the subtitle stream alone doesn't end the render.
        let canvasLength = duration > 0 ? duration + 1 : 21600
        let graph = "color=c=black:s=\(width)x\(height):r=\(fps):d=\(String(format: "%.3f", canvasLength))[bg];"
            + "[bg][\(streamSpec)]overlay=shortest=1:eof_action=endall,fps=\(fps),"
            + "scale='min(1280,iw)':-2:flags=bilinear,mpdecimate,format=gray"
        try await runner.run(ffmpeg, ["-hide_banner", "-y", "-nostdin", "-loglevel", "error",
                                          "-progress", "pipe:1", "-nostats", "-i", input.path,
                                          "-filter_complex", graph, "-an", "-sn",
                                          "-fps_mode", "passthrough", "-frame_pts", "1", "-f", "image2",
                                          frames.appendingPathComponent("%08d.png").path]) { line in
                guard line.hasPrefix("out_time_us="), duration > 0,
                      let micro = Double(line.dropFirst("out_time_us=".count)), micro > 0 else { return }
                progress(min(1, micro / 1_000_000 / duration) * 0.5)
        }
        try await control.checkpoint()

        // 2. Read the frames. Each one holds until the next changed frame.
        let files: [(index: Int, url: URL)] = ((try? FileManager.default.contentsOfDirectory(at: frames, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "png" }
            .compactMap { url in Int(url.deletingPathExtension().lastPathComponent).map { ($0, url) } }
            .sorted { $0.index < $1.index }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        let alpha2 = Languages.alpha2(track.language)
        if track.language != "und", let supported = try? request.supportedRecognitionLanguages() {
            let hints = supported.filter { $0.lowercased().hasPrefix(alpha2.lowercased()) }
            if !hints.isEmpty { request.recognitionLanguages = hints }
        }

        let step = 1 / Double(fps)
        let end = duration > 0 ? duration : Double((files.last?.index ?? 0) + 1) * step
        var segments: [SubtitleCue] = []
        var previousHash: Int?
        var previousText = ""
        for (n, file) in files.enumerated() {
            if n % 10 == 0 {
                try await control.checkpoint()
                progress(0.5 + 0.5 * Double(n) / Double(max(1, files.count)))
            }
            let text: String = autoreleasepool {
                guard let frame = Frame(file.url) else { return "" }
                if frame.isBlack {
                    previousHash = nil
                    return ""
                }
                if frame.hash == previousHash { return previousText }
                previousHash = frame.hash
                previousText = recognize(frame, request: request)
                return previousText
            }
            guard !text.isEmpty else { continue }
            let start = Double(file.index) * step
            let stop = n + 1 < files.count ? Double(files[n + 1].index) * step : max(start + step, end)
            segments.append(SubtitleCue(start: start, end: stop, text: text))
        }
        progress(1)

        // 3. Touching segments with the same text become one cue.
        var cues: [SubtitleCue] = []
        for seg in segments {
            if var last = cues.last, last.text == seg.text, abs(last.end - seg.start) < step / 2 {
                last.end = seg.end
                cues[cues.count - 1] = last
            } else {
                cues.append(seg)
            }
        }
        // Drop single-frame flickers from transitions.
        cues = cues.filter { $0.end - $0.start > step * 1.5 || $0.text.count > 3 }

        let base = source.deletingPathExtension().lastPathComponent
        let out = folder.appendingPathComponent("\(base).\(track.language)\(track.isForced ? ".forced" : "").ocr-\(UUID().uuidString.prefix(4)).srt")
        try SubtitleText.srt(cues).write(to: out, atomically: true, encoding: .utf8)
        return Result(file: out, cueCount: cues.count)
    }

    /// Reads the text in one frame, line by line from the top.
    private static func recognize(_ frame: Frame, request: VNRecognizeTextRequest) -> String {
        let handler = VNImageRequestHandler(cgImage: frame.cropped, options: [:])
        guard (try? handler.perform([request])) != nil, let results = request.results else { return "" }
        let lines = results
            .sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            .compactMap { $0.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    /// A rendered frame: a small greyscale copy decides whether it's empty and whether it changed,
    /// and the full-size image is cropped to the lit area for recognition.
    private struct Frame {
        let isBlack: Bool
        let hash: Int
        let cropped: CGImage

        init?(_ url: URL) {
            guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return nil }
            let sw = 240
            let sh = max(1, image.height * sw / max(1, image.width))
            var pixels = [UInt8](repeating: 0, count: sw * sh)
            let drawn: Bool = pixels.withUnsafeMutableBytes { buf in
                guard let ctx = CGContext(data: buf.baseAddress, width: sw, height: sh, bitsPerComponent: 8,
                                          bytesPerRow: sw, space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                ctx.interpolationQuality = .low
                ctx.draw(image, in: CGRect(x: 0, y: 0, width: sw, height: sh))
                return true
            }
            guard drawn else { return nil }
            var minX = sw, minY = sh, maxX = -1, maxY = -1
            var hasher = Hasher()
            for y in 0..<sh {
                for x in 0..<sw {
                    let v = pixels[y * sw + x]
                    hasher.combine(v >> 4)
                    if v > 60 {
                        minX = min(minX, x); maxX = max(maxX, x)
                        minY = min(minY, y); maxY = max(maxY, y)
                    }
                }
            }
            isBlack = maxX < 0
            hash = hasher.finalize()
            if isBlack {
                cropped = image
                return
            }
            // The bitmap's first row in memory is the top of the picture, as with CGImage cropping.
            let scale = Double(image.width) / Double(sw)
            let pad = 12.0
            let x0 = max(0, Double(minX) * scale - pad)
            let x1 = min(Double(image.width), Double(maxX + 1) * scale + pad)
            let top = Double(minY) * scale - pad
            let bottom = Double(maxY + 1) * scale + pad
            let rect = CGRect(x: x0, y: max(0, top), width: x1 - x0,
                              height: min(Double(image.height), bottom) - max(0, top))
            cropped = image.cropping(to: rect.integral) ?? image
        }
    }
}
