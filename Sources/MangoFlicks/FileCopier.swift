import Foundation

/// Copies a finished file to its destination (usually a network share) in 8 MB chunks, so the queue
/// can show real progress, pause between chunks, cancel, and give up if the share stops taking data.
///
/// The copy goes to a hidden name in the destination folder first and is renamed only once it is
/// complete, so the TV app and Finder never see half a file.
enum FileCopier {
    static let chunkSize = 8 * 1024 * 1024
    static let stallTimeout: TimeInterval = 120

    struct Progress: Sendable {
        let fraction: Double
        let bytesPerSecond: Double
        let secondsLeft: Double?
    }

    /// Shared between the copying thread and the watcher.
    private final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var copied: Int64 = 0
        private var lastChange = Date()
        private var abandoned = false
        private var finished = false
        private var failure: Error?

        func add(_ n: Int) {
            lock.lock(); copied += Int64(n); lastChange = Date(); lock.unlock()
        }
        func touch() { lock.lock(); lastChange = Date(); lock.unlock() }
        var bytes: Int64 { lock.lock(); defer { lock.unlock() }; return copied }
        var idle: TimeInterval { lock.lock(); defer { lock.unlock() }; return Date().timeIntervalSince(lastChange) }
        var isAbandoned: Bool { lock.lock(); defer { lock.unlock() }; return abandoned }
        func abandon() { lock.lock(); abandoned = true; lock.unlock() }
        func finish(_ error: Error?) { lock.lock(); finished = true; failure = error; lock.unlock() }
        var result: (done: Bool, error: Error?) { lock.lock(); defer { lock.unlock() }; return (finished, failure) }
    }

    static func copy(_ source: URL, to staging: URL, then final: URL, control: JobControl?,
                     progress: @escaping @Sendable (Progress) -> Void) async throws {
        let fm = FileManager.default
        let total = (try? fm.attributesOfItem(atPath: source.path)[.size] as? NSNumber)?.int64Value ?? 0
        let state = State()

        // The copying itself runs on its own thread: a write to a struggling share can block for a long time.
        Thread.detachNewThread {
            do {
                try copyChunks(source, to: staging, state: state, control: control)
                state.finish(nil)
            } catch {
                state.finish(error)
            }
            if state.isAbandoned { try? FileManager.default.removeItem(at: staging) }
        }

        // Watch it: report progress twice a second and give up if nothing moves for two minutes.
        var samples: [(Date, Int64)] = [(Date(), 0)]
        while true {
            try? await Task.sleep(for: .milliseconds(500))
            let (done, error) = state.result
            if done {
                if let error {
                    try? fm.removeItem(at: staging)
                    throw error
                }
                break
            }
            if control?.isPaused == true {
                state.touch()
                samples = [(Date(), state.bytes)]
                continue
            }
            if control?.isCancelled == true {
                state.abandon()   // the thread stops at the next chunk and tidies up
                throw FFmpegError.cancelled
            }
            if state.idle > stallTimeout {
                state.abandon()
                throw FFmpegError.stalled("The network drive stopped taking data for 2 minutes, so the copy was stopped. The converted file wasn't delivered and the original was left untouched.")
            }
            let now = Date()
            let bytes = state.bytes
            samples.append((now, bytes))
            samples.removeAll { now.timeIntervalSince($0.0) > 10 }   // speed over the last 10 seconds
            var speed = 0.0
            if let first = samples.first, now.timeIntervalSince(first.0) > 0.4 {
                speed = Double(bytes - first.1) / now.timeIntervalSince(first.0)
            }
            let fraction = total > 0 ? min(1, Double(bytes) / Double(total)) : 0
            let left: Double? = speed > 0 && total > 0 ? Double(total - bytes) / speed : nil
            progress(Progress(fraction: fraction, bytesPerSecond: speed, secondsLeft: left))
        }

        if fm.fileExists(atPath: final.path) { try fm.removeItem(at: final) }
        try fm.moveItem(at: staging, to: final)
        progress(Progress(fraction: 1, bytesPerSecond: 0, secondsLeft: 0))
    }

    private static func copyChunks(_ source: URL, to staging: URL, state: State, control: JobControl?) throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: staging.path) { try fm.removeItem(at: staging) }
        guard fm.createFile(atPath: staging.path, contents: nil) else {
            throw FFmpegError.failed("Couldn't write to \(staging.deletingLastPathComponent().path). The original was left untouched.")
        }
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        let output = try FileHandle(forWritingTo: staging)
        defer { try? output.close() }
        while true {
            if state.isAbandoned { throw FFmpegError.cancelled }
            while control?.isPaused == true && control?.isCancelled != true && !state.isAbandoned {
                Thread.sleep(forTimeInterval: 0.3)
            }
            if control?.isCancelled == true || state.isAbandoned { throw FFmpegError.cancelled }
            let chunk = try autoreleasepool { try input.read(upToCount: chunkSize) } ?? Data()
            if chunk.isEmpty { break }
            try output.write(contentsOf: chunk)
            state.add(chunk.count)
        }
        try output.synchronize()
    }

    /// "9.6 MB/s · 3 min left"
    static func describe(_ p: Progress) -> String {
        guard p.bytesPerSecond > 0 else { return "" }
        let speed = ByteCountFormatter.string(fromByteCount: Int64(p.bytesPerSecond), countStyle: .file) + "/s"
        guard let left = p.secondsLeft else { return speed }
        let time: String
        if left < 60 { time = "\(max(1, Int(left))) s left" }
        else if left < 3600 { time = "\(Int((left / 60).rounded())) min left" }
        else { time = String(format: "%d h %02d min left", Int(left) / 3600, (Int(left) % 3600) / 60) }
        return "\(speed) · \(time)"
    }
}
