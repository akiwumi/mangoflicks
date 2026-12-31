import Foundation

enum FFmpegError: LocalizedError {
    case notInstalled
    case failed(String)
    case cancelled
    /// Nothing happened for too long: the process was stopped so the queue can't hang.
    case stalled(String)

    var errorDescription: String? {
        switch self {
        case .notInstalled:
            return "ffmpeg was not found. Install it with Homebrew (brew install ffmpeg), or choose a tools folder in Settings ▸ Tools."
        case .failed(let message):
            return message.isEmpty ? "ffmpeg failed." : message
        case .cancelled:
            return "Cancelled."
        case .stalled(let message):
            return message
        }
    }
}

/// Finds ffmpeg, ffprobe and AtomicParsley: first a copy built into the app
/// (Contents/Resources/bin), then Homebrew, then the folder chosen in Settings ▸ Tools.
enum FFmpegLocator {
    static let searchPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin"]

    enum Origin: String {
        case bundled = "Built into MangoFlicks"
        case homebrew = "Homebrew"
        case custom = "Your tools folder"
    }

    static var bundledFolder: String? {
        Bundle.main.resourceURL?.appendingPathComponent("bin", isDirectory: true).path
    }

    /// Set MANGOFLICKS_BUNDLED_TOOLS_ONLY=1 to ignore Homebrew and the tools folder (used to test a release build).
    static var bundledOnly: Bool { ProcessInfo.processInfo.environment["MANGOFLICKS_BUNDLED_TOOLS_ONLY"] == "1" }

    private static func folders() -> [(String, Origin)] {
        var dirs: [(String, Origin)] = []
        if let bin = bundledFolder { dirs.append((bin, .bundled)) }
        if bundledOnly { return dirs }
        dirs += searchPaths.map { ($0, .homebrew) }
        let custom = AppSettings.ffmpegFolder
        if !custom.isEmpty { dirs.append(((custom as NSString).expandingTildeInPath, .custom)) }
        return dirs
    }

    static func locate(_ tool: String) -> (url: URL, origin: Origin)? {
        let fm = FileManager.default
        for (dir, origin) in folders() {
            let path = (dir as NSString).appendingPathComponent(tool)
            if fm.isExecutableFile(atPath: path) { return (URL(fileURLWithPath: path), origin) }
        }
        return nil
    }

    static func find(_ tool: String) -> URL? { locate(tool)?.url }

    static var ffmpeg: URL? { find("ffmpeg") }
    static var ffprobe: URL? { find("ffprobe") }
    static var isAvailable: Bool { ffmpeg != nil && ffprobe != nil }
}

/// What the installed ffmpeg can do (filters and bitstream filters), asked once and remembered.
enum FFmpegCapabilities {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var cache: [String: Set<String>] = [:]

    private static func list(_ flag: String) -> Set<String> {
        lock.lock()
        if let hit = cache[flag] { lock.unlock(); return hit }
        lock.unlock()
        var names = Set<String>()
        if let ffmpeg = FFmpegLocator.ffmpeg {
            let p = Process()
            p.executableURL = ffmpeg
            p.arguments = ["-hide_banner", flag]
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            if (try? ChildProcesses.launch(p)) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
                    let words = line.split(separator: " ")
                    // "-filters" lines: " TS bwdif  V->V  …"; "-bsfs" lines: just the name.
                    if flag == "-filters", words.count >= 2 { names.insert(String(words[1])) }
                    if flag == "-bsfs", words.count == 1 { names.insert(String(words[0])) }
                }
            }
        }
        lock.lock(); cache[flag] = names; lock.unlock()
        return names
    }

    static func hasFilter(_ name: String) -> Bool { list("-filters").contains(name) }
    static func hasBSF(_ name: String) -> Bool { list("-bsfs").contains(name) }
}

/// Thread-safe collector for a pipe's output that can also split it into lines.
final class OutputCollector {
    private let lock = NSLock()
    private var buffer = Data()
    private var lineBuffer = Data()
    private let onLine: ((String) -> Void)?

    init(onLine: ((String) -> Void)?) {
        self.onLine = onLine
    }

    func append(_ chunk: Data) {
        guard !chunk.isEmpty else { return }
        var lines: [String] = []
        lock.lock()
        buffer.append(chunk)
        if onLine != nil {
            lineBuffer.append(chunk)
            while let newline = lineBuffer.firstIndex(of: 0x0A) {
                let lineData = lineBuffer[lineBuffer.startIndex..<newline]
                lines.append(String(decoding: lineData, as: UTF8.self))
                lineBuffer.removeSubrange(lineBuffer.startIndex...newline)
            }
            // Keep memory flat for long ffmpeg runs: progress output isn't needed afterwards.
            if buffer.count > 1_000_000 { buffer.removeAll(keepingCapacity: true) }
        }
        lock.unlock()
        if let onLine { lines.forEach(onLine) }
    }

    var data: Data {
        lock.lock(); defer { lock.unlock() }
        return buffer
    }

    var text: String { String(decoding: data, as: UTF8.self) }
}

/// Every tool the app has started. macOS keeps them running when the app quits, so quitting has to stop them.
/// Start tools with `launch`, never with `Process.run()`.
enum ChildProcesses {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var running: [Process] = []
    nonisolated(unsafe) private static var closed = false

    static func launch(_ process: Process) throws {
        lock.lock(); defer { lock.unlock() }
        guard !closed else { throw FFmpegError.cancelled }
        running.removeAll { !$0.isRunning }
        try process.run()
        running.append(process)
    }

    /// Stops every tool and lets no new one start. SIGKILL, because their output is thrown away anyway:
    /// asked politely, ffmpeg first finishes the file (minutes for a long film), and a paused one wouldn't react.
    static func stopAll(timeout: TimeInterval = 3) {
        lock.lock()
        closed = true
        let processes = running
        lock.unlock()
        for p in processes where p.isRunning { kill(p.processIdentifier, SIGKILL) }
        let deadline = Date().addingTimeInterval(timeout)
        while processes.contains(where: \.isRunning), Date() < deadline { usleep(20_000) }
    }
}

/// Moves a pipe's output into a collector. Reading and storing happen under one lock, so the last
/// piece can't still be on its way when the process has ended and the output is used.
private final class PipeReader: @unchecked Sendable {
    private let handle: FileHandle
    private let collector: OutputCollector
    private let lock = NSLock()
    private var finished = false

    init(_ pipe: Pipe, _ collector: OutputCollector, activity: @escaping () -> Void) {
        handle = pipe.fileHandleForReading
        self.collector = collector
        handle.readabilityHandler = { [weak self] _ in
            if self?.read() == true { activity() }
        }
    }

    private func read() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return false }
        let data = handle.availableData
        collector.append(data)
        return !data.isEmpty
    }

    /// Reads what's left, once the process has ended.
    func finish() {
        handle.readabilityHandler = nil
        lock.lock(); defer { lock.unlock() }
        guard !finished else { return }
        finished = true
        collector.append(handle.readDataToEndOfFile())
    }
}

/// Runs one external process and reports its output.
final class ProcessRunner {
    private let process = Process()
    private let lock = NSLock()
    private var cancelled = false
    private var stderrText = ""
    private var suspended = false
    private var stalledReason: String?
    private var lastActivity = Date()
    private var watchdog: DispatchSourceTimer?

    /// Stop the process if it writes nothing (no progress) for this long. Time spent paused doesn't count.
    var stallTimeout: TimeInterval?
    /// Stop the process if it runs longer than this in all (not counting pauses).
    var timeLimit: TimeInterval?
    /// What the error says when the watchdog steps in.
    var stallMessage = "ffmpeg made no progress for 2 minutes, so it was stopped. The original was left untouched."

    init(stallTimeout: TimeInterval? = nil, timeLimit: TimeInterval? = nil) {
        self.stallTimeout = stallTimeout
        self.timeLimit = timeLimit
    }

    private func touch() {
        lock.lock(); lastActivity = Date(); lock.unlock()
    }

    /// Everything the process wrote to stderr (set when it has finished).
    var standardErrorText: String {
        lock.lock(); defer { lock.unlock() }
        return stderrText
    }

    var wasCancelled: Bool {
        lock.lock(); defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock(); cancelled = true; lock.unlock()
        if process.isRunning { process.terminate() }
    }

    /// Pauses the process in place (SIGSTOP); `resume()` continues it.
    func suspend() {
        lock.lock(); suspended = true; lock.unlock()
        if process.isRunning { _ = process.suspend() }
    }

    func resume() {
        lock.lock(); suspended = false; lastActivity = Date(); lock.unlock()
        if process.isRunning { _ = process.resume() }
    }

    private func startWatchdog() {
        guard stallTimeout != nil || timeLimit != nil else { return }
        let stall = stallTimeout
        let limit = timeLimit
        var running: TimeInterval = 0
        var lastTick = Date()
        let timer = DispatchSource.makeTimerSource(queue: .global(qos: .utility))
        timer.schedule(deadline: .now() + 2, repeating: 2)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let now = Date()
            self.lock.lock()
            if self.suspended {
                self.lastActivity = now
                self.lock.unlock()
                lastTick = now
                return
            }
            running += now.timeIntervalSince(lastTick)
            lastTick = now
            var reason: String?
            if let stall, now.timeIntervalSince(self.lastActivity) > stall { reason = self.stallMessage }
            if let limit, running > limit { reason = "ffmpeg took longer than \(Int(limit)) seconds, so it was stopped." }
            if let reason, self.stalledReason == nil { self.stalledReason = reason }
            let stop = reason != nil
            self.lock.unlock()
            if stop, self.process.isRunning { self.process.terminate() }
        }
        watchdog = timer
        timer.resume()
    }

    /// Runs `executable` and returns its stdout. Each stdout line is passed to `onLine`.
    @discardableResult
    func run(_ executable: URL, _ arguments: [String], onLine: ((String) -> Void)? = nil) async throws -> Data {
        process.executableURL = executable
        process.arguments = arguments
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        let outCollector = OutputCollector(onLine: onLine)
        let errCollector = OutputCollector(onLine: nil)
        let outReader = PipeReader(out, outCollector) { [weak self] in self?.touch() }
        let errReader = PipeReader(err, errCollector) { [weak self] in self?.touch() }

        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { [weak self] p in
                outReader.finish()
                errReader.finish()
                var stalled: String?
                if let self {
                    self.watchdog?.cancel()
                    self.watchdog = nil
                    self.lock.lock(); self.stderrText = errCollector.text; stalled = self.stalledReason; self.lock.unlock()
                }
                if self?.wasCancelled == true {
                    continuation.resume(throwing: FFmpegError.cancelled)
                } else if let stalled {
                    continuation.resume(throwing: FFmpegError.stalled(stalled))
                } else if p.terminationStatus == 0 {
                    continuation.resume(returning: outCollector.data)
                } else {
                    continuation.resume(throwing: FFmpegError.failed(errCollector.text.lastLines(6)))
                }
            }
            do {
                touch()
                try ChildProcesses.launch(process)
                startWatchdog()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}

extension String {
    func lastLines(_ n: Int) -> String {
        split(whereSeparator: \.isNewline).suffix(n).joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
