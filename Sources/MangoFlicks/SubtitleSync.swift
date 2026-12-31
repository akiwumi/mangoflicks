import Foundation

/// How loud the voices are through a film, in steps of 0.05 s, with the slow changes taken out.
struct SpeechTrack: Sendable {
    static let step = 0.05
    static let sampleRate = 8000

    /// Running total of the levels, so the sum over any stretch is one subtraction.
    let total: [Double]
    let spread: Double

    init(levels: [Double]) {
        let n = levels.count
        var sum = [0.0]
        sum.reserveCapacity(n + 1)
        for v in levels { sum.append(sum[sum.count - 1] + v) }
        // Speech stands out from the 40 seconds around it, whatever the music or the volume does.
        let reach = Int(20 / Self.step)
        var flat = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let a = max(0, i - reach), b = min(n, i + reach)
            flat[i] = min(15, max(-15, levels[i] - (sum[b] - sum[a]) / Double(b - a)))
        }
        let mean = flat.reduce(0, +) / Double(max(1, n))
        var running = [0.0]
        running.reserveCapacity(n + 1)
        var squares = 0.0
        for v in flat {
            running.append(running[running.count - 1] + v - mean)
            squares += (v - mean) * (v - mean)
        }
        total = running
        spread = (squares / Double(max(1, n))).squareRoot()
    }

    /// From raw 16-bit mono sound at `sampleRate`.
    init(pcm file: URL) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        let samples = Int(Double(Self.sampleRate) * Self.step)
        var levels: [Double] = []
        while let data = try handle.read(upToCount: samples * 2 * 4096), !data.isEmpty {
            data.withUnsafeBytes { raw in
                var at = 0
                while at + samples * 2 <= raw.count {
                    var energy = 0.0
                    for i in 0..<samples {
                        let s = Double(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: at + i * 2, as: Int16.self)))
                        energy += s * s
                    }
                    levels.append(10 * log10(energy / Double(samples) + 100))
                    at += samples * 2
                }
            }
        }
        self.init(levels: levels)
    }

    var duration: Double { Double(total.count - 1) * Self.step }

    func sum(_ start: Double, _ end: Double) -> Double {
        let last = total.count - 1
        let a = min(last, max(0, Int((start / Self.step).rounded())))
        let b = min(last, max(a, Int((end / Self.step).rounded())))
        return total[b] - total[a]
    }
}

/// Fits subtitle times to the speech in a film.
///
/// Subtitles made for another release run at another speed (23.976, 24 and 25 pictures a second),
/// start at another moment, or jump where scenes were cut. Each is tried against the sound, and a
/// change is only made when it fits clearly better than chance and than leaving the times alone.
enum SubtitleSync {
    enum Verdict: Equatable {
        /// Already right.
        case good
        /// Corrected.
        case moved
        /// The lines don't fit the speech at any speed or start: probably another cut or film.
        case noMatch
        /// Too few lines to tell.
        case unsure
    }

    struct Fit {
        var verdict: Verdict
        var cues: [SubtitleCue]
        /// How far the first and last lines moved, in seconds.
        var firstShift = 0.0
        var lastShift = 0.0
        /// How clearly the lines match the speech: standard deviations above chance.
        var before = 0.0
        var after = 0.0
        var jumps = 0
        fileprivate var speed = 1.0
        /// From this time in the file on, lines move by this many seconds (after the speed change).
        fileprivate var shifts: [(from: Double, by: Double)] = []

        /// Where a time in the subtitle file belongs in the film.
        func time(_ t: Double) -> Double {
            guard verdict == .moved else { return t }
            return t * speed + ((shifts.last { $0.from <= t } ?? shifts.first)?.by ?? 0)
        }
    }

    static let minimumCues = 30
    static let farthest = 180.0
    /// Matches by chance stay below about 5 over all the speeds and starts tried.
    static let clear = 8.0

    private static let speeds: [Double] = {
        let film = 24000.0 / 1001, rates = [film, 24, 25.0]
        var out = [1.0]
        for a in rates { for b in rates where a != b { out.append(a / b) } }
        return out
    }()

    /// When the words of a cue are spoken: from its start, for as long as the text takes to say.
    private struct Line { var start: Double; var length: Double }

    static func fit(_ cues: [SubtitleCue], to speech: SpeechTrack) -> Fit {
        let lines: [Line] = cues.compactMap { c in
            guard isSpoken(c.text) else { return nil }
            let letters = SubtitleText.stripTags(c.text).filter { !$0.isWhitespace }.count
            return Line(start: c.start, length: min(c.end - c.start, 0.4 + Double(letters) * 0.065))
        }
        guard lines.count >= minimumCues, speech.duration > 120, speech.spread > 0 else {
            return Fit(verdict: .unsure, cues: cues)
        }

        // Every speed and start, in steps of 0.1 s.
        let before = score(lines, speed: 1, shift: 0, speech)
        var best = (score: -Double.infinity, speed: 1.0, shift: 0.0)
        for speed in speeds {
            var top = (score: -Double.infinity, shift: 0.0)
            var shift = -farthest
            while shift <= farthest {
                let s = score(lines, speed: speed, shift: shift, speech)
                if s > top.score { top = (s, shift) }
                shift += 0.1
            }
            // Another speed has to be clearly better than the film's own.
            if top.score > best.score * (best.speed == 1 && best.score > 0 ? 1.05 : 1) { best = (top.score, speed, top.shift) }
        }
        var fine = best
        for i in -4...4 {
            let shift = best.shift + Double(i) * 0.05
            let s = score(lines, speed: best.speed, shift: shift, speech)
            if s > fine.score { fine = (s, best.speed, shift) }
        }
        best = fine

        // Then steps along the way, where the two versions were cut differently.
        let base = lines.map { Line(start: $0.start * best.speed + best.shift, length: $0.length) }
        let steps = best.score > clear * 0.6 ? jumps(base, speech) : [Double](repeating: 0, count: base.count)
        let stepped = zip(base, steps).map { Line(start: $0.start + $1, length: $0.length) }
        let after = score(stepped, speed: 1, shift: 0, speech)
        let useSteps = after > best.score * 1.05
        let final = useSteps ? after : best.score

        var fit = Fit(verdict: .noMatch, cues: cues, before: before, after: final)
        guard final >= clear else { return fit }

        func moved(_ t: Double, _ step: Double) -> Double { t * best.speed + best.shift + step }
        var out: [SubtitleCue] = []
        var at = 0
        var largest = 0.0
        for c in cues {
            // Lines that aren't speech move with the spoken line before them.
            while at + 1 < lines.count, lines[at + 1].start <= c.start { at += 1 }
            let step = useSteps ? steps[at] : 0
            let start = moved(c.start, step)
            largest = max(largest, abs(start - c.start))
            out.append(SubtitleCue(start: start, end: start + (c.end - c.start) * best.speed, text: c.text))
        }
        // People don't notice less than half a second, and the sound can't place lines better than that.
        if largest < 0.5 || before > final * 0.97 {
            fit.verdict = .good
            return fit
        }
        fit.verdict = .moved
        fit.speed = best.speed
        for (line, step) in zip(lines, useSteps ? steps : [0]) where fit.shifts.last?.by != best.shift + step {
            fit.shifts.append((line.start, best.shift + step))
        }
        fit.firstShift = out[0].start - cues[0].start
        fit.lastShift = out[out.count - 1].start - cues[cues.count - 1].start
        fit.jumps = useSteps ? zip(steps, steps.dropFirst()).filter { $0 != $1 }.count : 0
        fit.cues = SubtitleText.flatten(out.filter { $0.end > 0 }.map { SubtitleCue(start: max(0, $0.start), end: $0.end, text: $0.text) })
        return fit
    }

    /// Standard deviations above what lines placed at random would score.
    private static func score(_ lines: [Line], speed: Double, shift: Double, _ speech: SpeechTrack) -> Double {
        var sum = 0.0, length = 0.0
        for l in lines {
            let start = l.start * speed + shift
            sum += speech.sum(start, start + l.length)
            length += l.length
        }
        // Levels stay alike for about half a second, so that counts as one observation.
        return sum / (speech.spread * (length / SpeechTrack.step * 10).squareRoot())
    }

    /// The best step for every line, up to a minute either way, where every change of step has a cost.
    /// A real change of cut is followed, noise isn't.
    private static func jumps(_ lines: [Line], _ speech: SpeechTrack) -> [Double] {
        let reach = 300, size = reach * 2 + 1, unit = 0.2
        // The chance variation of one line's sum. A short run of lines can fit somewhere by luck about
        // this well, so a step has to earn more than that.
        let length = lines.reduce(0) { $0 + $1.length } / Double(lines.count)
        let cost = 20 * speech.spread * (length / SpeechTrack.step * 10).squareRoot()
        var value = [Double](repeating: 0, count: size)
        var from = [Int16](repeating: 0, count: size * lines.count)
        for (n, l) in lines.enumerated() {
            var top = 0
            for i in 1..<size where value[i] > value[top] { top = i }
            let change = value[top] - cost
            for i in 0..<size {
                if change > value[i] { value[i] = change; from[n * size + i] = Int16(top) } else { from[n * size + i] = Int16(i) }
                let start = l.start + Double(i - reach) * unit
                value[i] += speech.sum(start, start + l.length)
            }
        }
        var state = 0
        for i in 1..<size where value[i] > value[state] { state = i }
        var out = [Double](repeating: 0, count: lines.count)
        for n in stride(from: lines.count - 1, through: 0, by: -1) {
            out[n] = Double(state - reach) * unit
            state = Int(from[n * size + state])
        }
        return out
    }

    /// Not sound effects, music or adverts.
    static func isSpoken(_ text: String) -> Bool {
        if text.contains("♪") || text.contains("♫") || isAdvert(text) { return false }
        let words = SubtitleText.stripTags(text)
            .replacingOccurrences(of: #"\[[^\]]*\]|\([^)]*\)"#, with: "", options: .regularExpression)
        return words.contains(where: \.isLetter)
    }

    static func isAdvert(_ text: String) -> Bool {
        text.range(of: #"https?://|www\.|\b[a-z0-9-]+\.(com|org|net|mx|io|tv|ag|lt|co|info|me|club|xyz|se|id)\b|blogspot|opensubtitles|\byts\b|\byify\b|subtitles? by|(sync|corrected|translated|ripped|downloaded) (by|from)"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// "moved 16.2 s earlier at the start and 22.0 s earlier at the end"
    static func describe(_ fit: Fit) -> String {
        func way(_ s: Double) -> String { String(format: "%.1f s %@", abs(s), s < 0 ? "earlier" : "later") }
        return abs(fit.firstShift - fit.lastShift) < 0.5
            ? "moved \(way(fit.lastShift))"
            : "moved \(way(fit.firstShift)) at the start and \(way(fit.lastShift)) at the end"
    }

    /// The film's voices, read with ffmpeg. In surround sound they are in the centre channel.
    static func arguments(source: URL, stream: ProbeResult.Stream, output: URL) -> [String] {
        let surround = (stream.channels ?? 2) >= 6
        let filter = (surround ? "pan=mono|c0=FC," : "") + "highpass=f=250,lowpass=f=3400,aresample=async=1:first_pts=0"
        return ["-hide_banner", "-y", "-nostdin", "-loglevel", "error", "-progress", "pipe:1", "-nostats",
                "-i", source.path, "-map", "0:\(stream.index)", "-vn", "-sn", "-dn",
                "-af", filter, "-ac", "1", "-ar", "\(SpeechTrack.sampleRate)", "-f", "s16le", output.path]
    }
}
