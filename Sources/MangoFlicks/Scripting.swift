import AppKit

// AppleScript support (see Resources/MangoFlicks.sdef) and the mangoflicks:// URL scheme.
//
//   tell application "MangoFlicks" to add files {"/Users/me/Movies/Film.mkv"}
//   tell application "MangoFlicks" to start queue
//   tell application "MangoFlicks" to queue status
//
//   open "mangoflicks://add?path=/Users/me/Movies/Film.mkv&start=1"

/// What scripts and URLs can ask the queue to do.
@MainActor
enum ScriptBridge {
    static var store: QueueStore? { AppDelegate.store }

    /// Adds files and folders; returns how many videos joined the list.
    @discardableResult
    static func add(_ urls: [URL]) -> Int {
        guard let store else {
            AppDelegate.pending += urls
            return urls.count
        }
        let before = store.jobs.count
        store.add(urls: urls)
        return store.jobs.count - before
    }

    static func start() { store?.start() }
    static func pause() { store?.pause() }
    static func resume() { store?.resume() }
    static func stop() { store?.stop() }

    static func status() -> String {
        guard let store else { return "MangoFlicks is starting." }
        var lines: [String] = []
        let state = store.isRunning ? (store.isPaused ? "Paused" : "Running") : "Stopped"
        lines.append("Queue: \(state), \(store.queuedJobs.count) waiting, \(store.jobs.count) in the list")
        if let job = store.currentJob {
            var line = "Now: \(job.metadata.outputBaseName)"
            switch job.status {
            case .readingSubtitles(let p): line += " (reading subtitles \(Int(p * 100))%)"
            case .converting(let p): line += " (converting \(Int(p * 100))%\(job.speed.isEmpty ? "" : ", \(job.speed)"))"
            case .tagging: line += " (tagging)"
            case .copying(let p): line += " (\(job.copyLabel(p).lowercased()))"
            case .importing: line += " (adding to the TV app)"
            default: break
            }
            lines.append(line)
        }
        let done = store.jobs.filter { if case .done = $0.status { return true } else { return false } }.count
        let failed = store.jobs.filter { if case .failed = $0.status { return true } else { return false } }.count
        lines.append("Done: \(done), failed: \(failed)")
        return lines.joined(separator: "\n")
    }

    /// mangoflicks://add?path=…[&path=…][&start=1], mangoflicks://start, pause, resume, stop.
    static func handle(_ url: URL) {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        switch (url.host ?? "").lowercased() {
        case "add":
            let paths = items.filter { $0.name == "path" }.compactMap(\.value)
            add(paths.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) })
            if items.contains(where: { $0.name == "start" && ($0.value == "1" || $0.value == "true") }) { start() }
        case "start": start()
        case "pause": pause()
        case "resume": resume()
        case "stop": stop()
        default: break
        }
    }
}

/// Collects files from a script's direct parameter: aliases, file references or POSIX path text.
private func scriptURLs(_ value: Any?) -> [URL] {
    if let list = value as? [Any] { return list.flatMap(scriptURLs) }
    if let url = value as? URL { return [url] }
    if let text = value as? String, !text.isEmpty {
        return [URL(fileURLWithPath: (text as NSString).expandingTildeInPath)]
    }
    if let descriptor = value as? NSAppleEventDescriptor {
        if let url = descriptor.fileURLValue { return [url] }
        if let text = descriptor.stringValue { return scriptURLs(text) }
    }
    return []
}

@objc(MFAddFilesCommand)
final class MFAddFilesCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        let urls = scriptURLs(directParameter)
        let added = MainActor.assumeIsolated { ScriptBridge.add(urls) }
        return NSNumber(value: added)
    }
}

@objc(MFStartQueueCommand)
final class MFStartQueueCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { ScriptBridge.start() }
        return nil
    }
}

@objc(MFPauseQueueCommand)
final class MFPauseQueueCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { ScriptBridge.pause() }
        return nil
    }
}

@objc(MFResumeQueueCommand)
final class MFResumeQueueCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { ScriptBridge.resume() }
        return nil
    }
}

@objc(MFStopQueueCommand)
final class MFStopQueueCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { ScriptBridge.stop() }
        return nil
    }
}

@objc(MFQueueStatusCommand)
final class MFQueueStatusCommand: NSScriptCommand {
    override func performDefaultImplementation() -> Any? {
        MainActor.assumeIsolated { ScriptBridge.status() } as NSString
    }
}
