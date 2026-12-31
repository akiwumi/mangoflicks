import Foundation
import Observation
import AppKit

@MainActor
@Observable
final class QueueStore {
    var jobs: [ConversionJob] = []
    /// The video shown in the drawers. Always one of `selectedIDs` when anything is selected.
    var selection: ConversionJob.ID? {
        didSet {
            guard let s = selection else { selectedIDs = []; return }
            if !selectedIDs.contains(s) { selectedIDs = [s] }
        }
    }
    /// Every selected video (⌘-click or ⇧-click selects more than one); moves act on all of them.
    var selectedIDs: Set<ConversionJob.ID> = []
    /// Shows whose episodes were put in order by hand, so they no longer sort by season and episode.
    var manualGroups: Set<String> = []
    var isRunning = false
    /// The queue is paused: the current encode is frozen and nothing new starts.
    var isPaused = false
    var showImporter = false
    /// Select mode: tiles show checkboxes and a click adds or removes a film.
    var selectMode = false
    /// The films the grid shows right now, so ⌘A selects what you can see.
    var visibleIDs: [ConversionJob.ID] = []
    /// The video open on the Details screen, if any.
    var detailJobID: ConversionJob.ID?

    var matchPickerJob: ConversionJob?
    var artworkBrowserJob: ConversionJob?
    var subtitleSearchJob: ConversionJob?
    var studySubtitlesJob: ConversionJob?
    var aiSubtitlesJob: ConversionJob?
    var showFolderImporter = false

    @ObservationIgnored private var runner: ProcessRunner?
    /// Pause and cancel for the parts of a job that aren't one ffmpeg run (OCR).
    @ObservationIgnored private var control: JobControl?
    @ObservationIgnored private var stopRequested = false
    /// Unfinished files of the video being converted, removed if the app quits halfway.
    @ObservationIgnored private var unfinishedFiles: [URL] = []
    /// Show chosen for a parsed show name (TMDb or TheTVDB), so every episode of a show uses the same match.
    @ObservationIgnored private var showMatches: [String: MatchMemory.Entry] = [:]
    /// Set while the Video menu asks for one lookup source.
    @ObservationIgnored private var forcedSource: MetadataSource?
    @ObservationIgnored private var watchTask: Task<Void, Never>?
    @ObservationIgnored private var lastSizes: [String: Int] = [:]
    @ObservationIgnored var saveTask: Task<Void, Never>?
    @ObservationIgnored var autosaveTask: Task<Void, Never>?
    @ObservationIgnored var lastSavedData: Data?

    init() {
        DockProgress.store = self
        restoreQueue()
        restartWatching()
        startAutosave()
    }

    /// The video being worked on, for the menu-bar item.
    var currentJob: ConversionJob? { jobs.first { $0.status.isActive } }

    nonisolated static let videoExtensions: Set<String> = [
        "mkv", "avi", "mp4", "m4v", "mov", "wmv", "flv", "webm", "mpg", "mpeg", "m2ts", "mts",
        "ts", "vob", "ogm", "ogv", "divx", "3gp", "asf", "rm", "rmvb", "f4v",
    ]

    /// Audio files are treated as (audio) podcast episodes and become .m4a files.
    nonisolated static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aiff", "flac", "ogg", "opus"]

    nonisolated static func isVideo(_ url: URL) -> Bool {
        (videoExtensions.contains(url.pathExtension.lowercased()) || audioExtensions.contains(url.pathExtension.lowercased()))
            && !url.lastPathComponent.lowercased().contains("sample")
    }

    var selectedJob: ConversionJob? { jobs.first { $0.id == selection } }
    var hasReadyJobs: Bool { jobs.contains { $0.status == .ready } }
    /// Jobs waiting in the encoding queue, in the order they'll run.
    var queuedJobs: [ConversionJob] { orderedJobs.filter { $0.queued && $0.status == .ready } }

    // MARK: Grouping

    /// Videos are grouped by show (or Films / Home Videos). Groups appear in the order of the queue, and so do the
    /// videos inside them, except that a show's episodes run in season and episode order until one is moved by hand.
    var groups: [QueueGroup] {
        guard UserDefaults.standard.object(forKey: AppSettings.Key.groupShows) as? Bool ?? true else {
            return [QueueGroup(id: "all", title: "", subtitle: "", kind: nil, jobs: jobs)]
        }
        var members: [String: [ConversionJob]] = [:]
        var order: [String] = []
        for job in jobs {
            let key = Self.groupID(of: job)
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(job)
        }
        return order.map { key in
            var list = members[key] ?? []
            if key.hasPrefix("show:") {
                if !manualGroups.contains(key) {
                    list.sort {
                        ($0.metadata.season, $0.metadata.episode, $0.sourceURL.lastPathComponent)
                            < ($1.metadata.season, $1.metadata.episode, $1.sourceURL.lastPathComponent)
                    }
                }
                let name = list.first?.metadata.showName ?? ""
                let kind = list.first?.metadata.kind ?? .tvShow
                let seasons = Set(list.map(\.metadata.season)).sorted()
                let seasonText = kind == .tvShow
                    ? (seasons.count == 1 ? "Season \(seasons[0])" : "Seasons \(seasons.first!)–\(seasons.last!)")
                    : kind.rawValue
                let unit = kind == .education ? "lesson" : "episode"
                return QueueGroup(id: key, title: name.isEmpty ? "Unknown \(kind.rawValue)" : name,
                                  subtitle: "\(seasonText) · \(list.count) \(unit)\(list.count == 1 ? "" : "s")",
                                  kind: kind, jobs: list)
            } else if key == "films" {
                return QueueGroup(id: key, title: "Films", subtitle: "\(list.count) film\(list.count == 1 ? "" : "s")",
                                  kind: .movie, jobs: list)
            } else {
                return QueueGroup(id: key, title: "Home Videos", subtitle: "\(list.count) video\(list.count == 1 ? "" : "s")",
                                  kind: .homeVideo, jobs: list)
            }
        }
    }

    /// The group a video belongs to: "show:<name>", "films" or "home".
    static func groupID(of job: ConversionJob) -> String {
        switch job.metadata.kind {
        case .tvShow, .podcast, .education:
            let name = job.metadata.showName.trimmingCharacters(in: .whitespaces)
            let prefix = job.metadata.kind == .tvShow ? "" : job.metadata.kind.rawValue.lowercased() + ":"
            return "show:" + prefix + (name.isEmpty ? "unknown show" : name.lowercased())
        case .movie: return "films"
        case .homeVideo: return "home"
        }
    }

    /// Every video in the order it's shown, which is also the order the queue runs in.
    var orderedJobs: [ConversionJob] { groups.flatMap(\.jobs) }
    var stopsAfterCurrent: Bool { isRunning && stopRequested }

    func queuePosition(of job: ConversionJob) -> Int? {
        queuedJobs.firstIndex { $0.id == job.id }.map { $0 + 1 }
    }

    func enqueue(_ items: [ConversionJob]) {
        for job in items where job.status == .ready || job.status == .probing { job.queued = true }
        scheduleSave()
    }

    func dequeue(_ items: [ConversionJob]) {
        for job in items where !job.status.isActive { job.queued = false }
        scheduleSave()
    }

    func queueAll() { enqueue(jobs) }
    var reviewCount: Int { jobs.filter { $0.status == .ready && $0.needsReview }.count }

    // MARK: Adding and removing

    func add(urls: [URL]) {
        for url in expand(urls) where !jobs.contains(where: { $0.sourceURL == url }) {
            let job = ConversionJob(sourceURL: url)
            job.metadata = FilenameParser.parse(url)
            job.mode = AppSettings.defaultMode
            // While the encoder is running, new videos join the end of the queue and are converted
            // after the ones already waiting.
            job.queued = AppSettings.autoStart || isRunning
            job.addedWhileRunning = isRunning
            jobs.append(job)
            Task { await prepare(job) }
        }
        if selection == nil { selection = jobs.first?.id }
        scheduleSave()
    }

    func remove(_ ids: Set<ConversionJob.ID>) {
        jobs.removeAll { ids.contains($0.id) && !$0.status.isActive }
        if let s = selection, !jobs.contains(where: { $0.id == s }) { selection = jobs.first?.id }
        scheduleSave()
    }

    /// Removes the selected videos from the list, except any that are converting.
    func removeSelected() {
        let ids = selectedIDs.isEmpty ? Set([selection].compactMap { $0 }) : selectedIDs
        remove(ids)
        selectedIDs = selection.map { [$0] } ?? []
    }

    func clearFinished() {
        remove(Set(jobs.filter {
            if case .done = $0.status { return true }
            return false
        }.map(\.id)))
    }

    func retry(_ job: ConversionJob) {
        guard job.probe != nil else {
            job.status = .probing
            Task { await prepare(job) }
            return
        }
        job.status = .ready
        autoStartIfWanted()
    }

    private func expand(_ urls: [URL]) -> [URL] {
        var found: [URL] = []
        let fm = FileManager.default
        for url in urls {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let e = fm.enumerator(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles, .skipsPackageDescendants])
                while let f = e?.nextObject() as? URL {
                    if Self.isVideo(f) { found.append(f) }
                }
            } else if Self.isVideo(url) {
                found.append(url)
            }
        }
        return found.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
    }

    // MARK: Probing and metadata

    /// Drop → read the file → match metadata → ready (→ convert automatically if enabled).
    func prepare(_ job: ConversionJob) async {
        do {
            let probe = try await ProbeResult.probe(job.sourceURL)
            job.probe = probe
            guard probe.video != nil || !probe.audio.isEmpty else {
                job.status = .failed("No video or audio found in this file.")
                return
            }
            if probe.video == nil { job.metadata.kind = .podcast }
            job.loadTracks(from: probe)
            // HDR details and interlacing (an idet pass when the field order is unknown).
            job.hdr = await VideoAnalysis.hdr(of: job.sourceURL, probe: probe)
            job.interlaced = await VideoAnalysis.isInterlaced(job.sourceURL, probe: probe)
            if job.metadata.kind == .homeVideo, job.metadata.year.isEmpty {
                job.metadata.year = Self.recordedYear(job.sourceURL, probe: probe)
            }
            RulesEngine.apply(to: job)
            if probe.video != nil {
                Task { job.thumbnailURL = await Thumbnailer.frame(of: job.sourceURL, at: probe.duration * 0.2) }
            }
        } catch {
            job.status = .failed(error.localizedDescription)
            return
        }
        if job.metadata.kind == .homeVideo {
            job.lookupMessage = "Home video: type your own title and details in the Metadata drawer."
        } else if job.metadata.kind.usesPodcastDirectory, AppSettings.autoLookup {
            await lookup(job)
        } else if AppSettings.autoLookup, hasLookupKey(for: job.metadata.kind) {
            await lookup(job)
        } else {
            // Without a lookup we only have the file-name guess.
            job.needsReview = hasLookupKey(for: job.metadata.kind)
        }
        job.status = .ready
        scheduleSave()
        autoStartIfWanted()
    }

    /// TMDb covers films and TV; TheTVDB covers TV only.
    private func hasLookupKey(for kind: MediaKind) -> Bool {
        !AppSettings.tmdbKey.isEmpty || (kind == .tvShow && !AppSettings.tvdbKey.isEmpty)
    }

    private func showKey(_ m: VideoMetadata) -> String { m.showName.lowercased() }

    /// Automatic match from the file name.
    func lookup(_ job: ConversionJob) async {
        defer { RulesEngine.apply(to: job, when: .afterLookup) }
        job.lookupMessage = nil
        switch job.metadata.kind {
        case .homeVideo:
            job.needsReview = false
            job.lookupMessage = "Home videos aren't looked up online. Type your own title and details."
            return
        case .podcast, .education:
            await lookupPodcast(job)
            return
        case .movie, .tvShow:
            break
        }
        guard hasLookupKey(for: job.metadata.kind) else {
            job.lookupMessage = TMDbError.missingKey.localizedDescription
            return
        }
        job.isLookingUp = true
        defer { job.isLookingUp = false }

        // A match you confirmed or picked before for this kind of file name.
        if forcedSource == nil, let saved = MatchMemory.lookup(job.sourceURL, kind: job.metadata.kind),
           let m = try? await applyMatch(saved, to: job.metadata) {
            job.metadata = m
            job.candidates = []
            job.needsReview = false
            job.isMatched = true
            job.matchSource = saved.source
            if saved.kind == .tvShow { showMatches[showKey(job.metadata)] = saved }
            return
        }

        if job.metadata.kind == .tvShow {
            await lookupTV(job)
            return
        }
        do {
            let match = try await TMDbClient(key: AppSettings.tmdbKey).autoMatch(job.metadata)
            job.metadata = match.metadata
            job.candidates = match.candidates
            job.needsReview = !match.certain
            job.isMatched = true
            job.matchSource = .tmdb
            if !match.certain {
                job.lookupMessage = "Best guess. Check it's the right film or choose another match."
            }
        } catch {
            job.needsReview = true
            job.lookupMessage = error.localizedDescription
        }
    }

    /// Looks a TV episode up on one source only, from the Video menu.
    func lookup(_ job: ConversionJob, on source: MetadataSource) async {
        forcedSource = source
        defer { forcedSource = nil }
        await lookup(job)
    }

    func isAvailable(_ source: MetadataSource) -> Bool {
        source == .tmdb ? !AppSettings.tmdbKey.isEmpty : !AppSettings.tvdbKey.isEmpty
    }

    /// Applies a saved or chosen match from either service.
    private func applyMatch(_ entry: MatchMemory.Entry, to m: VideoMetadata) async throws -> VideoMetadata {
        switch (entry.source, entry.kind) {
        case (.tvdb, _): return try await TVDBClient(key: AppSettings.tvdbKey).apply(seriesID: entry.id, to: m).0
        case (.tmdb, .tvShow): return try await TMDbClient(key: AppSettings.tmdbKey).apply(showID: entry.id, to: m)
        case (.tmdb, _): return try await TMDbClient(key: AppSettings.tmdbKey).apply(movieID: entry.id, to: m)
        }
    }

    /// TV: asks the first source from Settings, and the other one when the first has no match or
    /// doesn't know the episode.
    private func lookupTV(_ job: ConversionJob) async {
        let original = showKey(job.metadata)
        let known = showMatches[original]
        let order: [MetadataSource] = (forcedSource.map { [$0] }
            ?? (AppSettings.tvShowSource == .tvdbFirst ? [.tvdb, .tmdb] : [.tmdb, .tvdb]))
            .filter(isAvailable)
        var best: (match: TMDbMatch, source: MetadataSource)?
        var lastError: Error?
        for source in order {
            do {
                let knownID = known?.source == source ? known?.id : nil
                let match: TMDbMatch
                switch source {
                case .tmdb: match = try await TMDbClient(key: AppSettings.tmdbKey).autoMatch(job.metadata, knownShowID: knownID)
                case .tvdb: match = try await TVDBClient(key: AppSettings.tvdbKey).autoMatch(job.metadata, knownSeriesID: knownID)
                }
                if best == nil || (!(best?.match.episodeFound ?? false) && match.episodeFound) { best = (match, source) }
                if match.episodeFound { break }
            } catch {
                lastError = error
            }
        }
        guard let best else {
            job.needsReview = true
            job.lookupMessage = lastError?.localizedDescription ?? TMDbError.notFound(job.metadata.showName).localizedDescription
            return
        }
        let match = best.match
        job.metadata = match.metadata
        job.candidates = match.candidates
        job.needsReview = !match.certain || !match.episodeFound
        job.isMatched = true
        job.matchSource = best.source
        if let id = match.showID, match.certain {
            showMatches[original] = MatchMemory.Entry(source: best.source, id: id, kind: .tvShow)
        }
        if !match.episodeFound {
            job.lookupMessage = "Found the show on \(best.source.label), but not season \(job.metadata.season) episode \(job.metadata.episode). Check the numbers."
        } else if !match.certain {
            job.lookupMessage = "Best guess. Check it's the right show or choose another match."
        }
    }

    func lookupPodcast(_ job: ConversionJob) async {
        job.isLookingUp = true
        defer { job.isLookingUp = false }
        do {
            let match = try await PodcastClient().autoMatch(job.metadata, duration: job.probe?.duration ?? 0)
            job.metadata = match.metadata
            job.isMatched = true
            job.needsReview = !match.certain
            if !match.certain {
                job.lookupMessage = "Best guess. Check it's the right podcast and episode, or choose another."
            }
        } catch {
            job.needsReview = true
            job.lookupMessage = error.localizedDescription
        }
    }

    /// The year a home video was recorded: from the camera's creation_time tag, else the file date.
    static func recordedYear(_ url: URL, probe: ProbeResult) -> String {
        if let t = probe.format.tags?["creation_time"] ?? probe.format.tags?["com.apple.quicktime.creationdate"],
           t.count >= 4, let y = Int(t.prefix(4)), y > 1970 {
            return String(y)
        }
        if let date = (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate {
            return String(Calendar.current.component(.year, from: date))
        }
        return ""
    }

    /// A match you picked in the match picker. For TV, applies the same show to the
    /// other episodes in the queue that had the same show name.
    func choose(_ candidate: TMDbCandidate, for job: ConversionJob) async {
        let parsedShow = showKey(job.metadata)
        let entry = MatchMemory.Entry(source: candidate.source, id: candidate.id, kind: candidate.kind)
        job.isLookingUp = true
        defer { job.isLookingUp = false }
        do {
            var base = job.metadata
            base.kind = candidate.kind
            if candidate.source == .tvdb {
                job.metadata = try await TVDBClient(key: AppSettings.tvdbKey).apply(seriesID: candidate.id, to: base).0
            } else {
                job.metadata = try await TMDbClient(key: AppSettings.tmdbKey).apply(candidate, to: base)
            }
            job.needsReview = false
            job.isMatched = true
            job.matchSource = candidate.source
            job.lookupMessage = nil
        } catch {
            job.lookupMessage = error.localizedDescription
            return
        }
        // Remember it, so the next file with this name pattern gets the same match.
        MatchMemory.remember(job.sourceURL, entry: entry)
        if candidate.kind == .tvShow {
            showMatches[parsedShow] = entry
            showMatches[showKey(job.metadata)] = entry
            let siblings = jobs.filter {
                $0.id != job.id && $0.metadata.kind == .tvShow && !$0.status.isActive
                    && $0.needsReview && showKey($0.metadata) == parsedShow
            }
            for sibling in siblings {
                sibling.isLookingUp = true
                if let m = try? await applyMatch(entry, to: sibling.metadata) {
                    sibling.metadata = m
                    sibling.needsReview = false
                    sibling.isMatched = true
                    sibling.matchSource = candidate.source
                    sibling.lookupMessage = nil
                }
                sibling.isLookingUp = false
            }
        }
        scheduleSave()
        autoStartIfWanted()
    }

    /// You've checked the details yourself; let it be processed (and remember the match).
    func confirm(_ job: ConversionJob) {
        job.needsReview = false
        job.lookupMessage = nil
        if job.isMatched, job.metadata.kind == .movie || job.metadata.kind == .tvShow {
            let source = job.matchSource ?? .tmdb
            let id = source == .tvdb ? job.metadata.tvdbID : job.metadata.tmdbID
            if let id {
                MatchMemory.remember(job.sourceURL, entry: MatchMemory.Entry(source: source, id: id, kind: job.metadata.kind))
            }
        }
        scheduleSave()
        autoStartIfWanted()
    }

    func lookupAll() {
        for job in jobs where job.status == .ready {
            Task { await lookup(job) }
        }
    }

    // MARK: Converting

    private func autoStartIfWanted() {
        if AppSettings.autoStart { start(manual: false) }
    }

    /// Runs the encoding queue one job at a time, top to bottom. Automatic runs skip uncertain
    /// matches (when "wait for me" is on); pressing Start runs everything you queued.
    /// Pressing Start with an empty queue queues every ready video first.
    func start(manual: Bool = true) {
        if manual {
            if queuedJobs.isEmpty { queueAll() }
            for job in queuedJobs { job.needsReview = false }
            stopRequested = false
        }
        guard !isRunning else { return }
        isRunning = true
        stopRequested = false
        Task {
            var done = 0
            var failed = 0
            while !stopRequested {
                // Hold between jobs while paused.
                while isPaused && !stopRequested {
                    try? await Task.sleep(for: .milliseconds(300))
                }
                guard !stopRequested else { break }
                guard let job = nextJob() else {
                    // Videos added during the run may still be being read or matched: wait for them
                    // instead of finishing the run early.
                    if hasPendingAdditions {
                        try? await Task.sleep(for: .milliseconds(500))
                        continue
                    }
                    break
                }
                await convert(job)
                switch job.status {
                case .done: done += 1
                case .failed: failed += 1
                default: break
                }
            }
            let finishedByItself = !stopRequested
            isRunning = false
            isPaused = false
            updateDock()
            scheduleSave()
            if finishedByItself && done + failed > 0 {
                Notifier.queueFinished(done: done, failed: failed)
            }
        }
    }

    private func nextJob() -> ConversionJob? {
        let hold = AppSettings.holdUncertain
        return orderedJobs.first {
            // A video you added to a running queue counts as asked for, so an uncertain match doesn't hold it.
            $0.queued && $0.status == .ready && !(hold && $0.needsReview && !$0.addedWhileRunning) && !$0.isLookingUp
        }
    }

    /// Queued videos that are still being read or matched, so the run should wait for them.
    var hasPendingAdditions: Bool {
        jobs.contains { $0.queued && ($0.status == .probing || ($0.status == .ready && $0.isLookingUp)) }
    }

    /// Finishes the video being encoded, then stops the queue.
    func stopAfterCurrent() {
        stopRequested = true
    }

    /// Freezes the current encode where it is (no work is lost) and holds the queue.
    func pause() {
        guard isRunning, !isPaused else { return }
        isPaused = true
        runner?.suspend()
        control?.setPaused(true)
        updateDock()
    }

    /// Carries on from exactly where the encode was paused.
    func resume() {
        guard isPaused else { return }
        isPaused = false
        runner?.resume()
        control?.setPaused(false)
        updateDock()
    }

    func togglePause() { isPaused ? resume() : pause() }

    func stop() {
        stopRequested = true
        if isPaused { runner?.resume() }
        isPaused = false
        control?.setPaused(false)
        control?.cancel()
        runner?.cancel()
    }

    /// Quitting: stops the converter, which would otherwise carry on without the app, and removes its
    /// unfinished files. The app is gone right after this, so it waits, but only a few seconds.
    func stopForQuit() {
        control?.cancel()
        ChildProcesses.stopAll()
        let files = unfinishedFiles
        guard !files.isEmpty else { return }
        let done = DispatchSemaphore(value: 0)
        // On its own thread: a network drive that stopped answering must not keep the app from quitting.
        Thread.detachNewThread {
            // More than one try: a copy to a network drive may still be letting go of its file.
            for _ in 0..<12 {
                if Self.removeUnfinished(files) { break }
                Thread.sleep(forTimeInterval: 0.3)
            }
            done.signal()
        }
        _ = done.wait(timeout: .now() + 5)
    }

    /// Removes the files, and AtomicParsley's own temporary copies beside them (same name plus "-temp-…").
    /// True when nothing is left.
    nonisolated private static func removeUnfinished(_ files: [URL]) -> Bool {
        let fm = FileManager.default
        var clean = true
        for file in files {
            let folder = file.deletingLastPathComponent()
            let name = file.deletingPathExtension().lastPathComponent
            for found in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] where found.hasPrefix(name) {
                do { try fm.removeItem(at: folder.appendingPathComponent(found)) } catch { clean = false }
            }
        }
        return clean
    }

    func cancel(_ job: ConversionJob) {
        switch job.status {
        case .converting, .readingSubtitles, .copying: break
        default: return
        }
        if isPaused { runner?.resume() }   // a frozen process can't receive the stop signal
        control?.cancel()
        runner?.cancel()
    }

    /// "SmoothFly" for /Volumes/SmoothFly/iTunes/Movies.
    nonisolated static func volumeName(of url: URL) -> String {
        if let name = try? url.resourceValues(forKeys: [.volumeNameKey]).volumeName, !name.isEmpty { return name }
        return url.lastPathComponent
    }

    /// Local scratch folder used when the destination is a network drive.
    static var localWorkFolder: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return caches.appendingPathComponent("MangoFlicks/Work", isDirectory: true)
    }

    private func convert(_ job: ConversionJob) async {
        guard let probe = job.probe else { return }
        guard let ffmpeg = FFmpegLocator.ffmpeg else {
            job.status = .failed(FFmpegError.notInstalled.localizedDescription)
            return
        }
        var settings = ConversionSettings.current()
        settings.preset = job.effectivePreset
        settings.profile = job.effectivePreset.profile
        let destination = job.effectiveDestination
        settings.outputFolder = destination
        let fm = FileManager.default
        job.notes = []
        job.speed = ""
        let control = JobControl()
        control.setPaused(isPaused)
        self.control = control
        defer { self.control = nil }

        guard VolumeInfo.isReachable(destination) else {
            job.status = .failed("The destination folder \(destination.path) isn't connected. Connect the network drive and try again.")
            return
        }
        guard fm.fileExists(atPath: job.sourceURL.path) else {
            job.status = .failed("The original file can't be found. If it's on a network drive, connect it and try again.")
            return
        }

        // Writing a big MP4 straight to a network share is slow and fragile (fast-start rewrites the
        // whole file), so encode on this Mac and copy the finished file across.
        let useLocalWork = AppSettings.encodeLocallyForNetwork && VolumeInfo.isNetwork(destination)
        let workFolder = useLocalWork ? Self.localWorkFolder : destination
        let scratch = fm.temporaryDirectory.appendingPathComponent("mangoflicks-\(UUID().uuidString)", isDirectory: true)
        unfinishedFiles = [scratch]
        defer { unfinishedFiles = [] }

        job.status = .converting(0)
        updateDock()
        var workFile: URL?
        do {
            try fm.createDirectory(at: destination, withIntermediateDirectories: true)
            try fm.createDirectory(at: workFolder, withIntermediateDirectories: true)
            try fm.createDirectory(at: scratch, withIntermediateDirectories: true)

            var artworkFile: URL?
            if let art = try? await ArtworkFetcher.localFile(for: job.metadata.posterURL) {
                artworkFile = art.url
                if art.isTemporary {
                    let moved = scratch.appendingPathComponent(art.url.lastPathComponent)
                    try? fm.moveItem(at: art.url, to: moved)
                    artworkFile = moved
                }
            }

            // Subtitle files are compared with the film's speech, and corrected if they're early or late.
            var subtitles = job.subtitles
            // That reads the whole film once more, so a film on a network drive is copied here first if it fits.
            var film = job.sourceURL
            if Self.needsFitting(subtitles), !probe.audio.isEmpty, VolumeInfo.isNetwork(film) {
                film = try await localCopy(of: job, in: scratch, control: control)
            }
            let fits = try await fitSubtitles(job, &subtitles, film: film, probe: probe, ffmpeg: ffmpeg, scratch: scratch, control: control)

            // Text subtitles to burn in are converted to .ass first, at a path that's safe in a filter.
            var burnFile: URL?
            if let burn = subtitles.first(where: { $0.include && $0.burnIn }), !burn.isImageBased {
                let ass = scratch.appendingPathComponent("burn.ass")
                var args = ["-hide_banner", "-y", "-nostdin", "-loglevel", "error"]
                switch burn.source {
                case .embedded(let index, _): args += ["-i", film.path, "-map", "0:\(index)"]
                case .file(let url):
                    let clean = try SubtitleFiles.prepare(url, into: scratch, name: "burn-source", styled: true, duration: probe.duration, fit: fits[burn.id])
                    args += ["-sub_charenc", "UTF-8", "-i", clean.file.path]
                }
                args += ["-c:s", "ass", ass.path]
                try await ProcessRunner(timeLimit: 600).run(ffmpeg, args)
                burnFile = ass
            }

            var chaptersFile: URL?
            if job.chaptersEdited {
                let file = scratch.appendingPathComponent("chapters.txt")
                try ConversionPlanner.writeChapters(job.chapters, duration: probe.duration, to: file)
                chaptersFile = file
            }

            // Picture subtitles chosen for "Convert to text" are read with OCR first.
            let ocrTracks = subtitles.filter(\.willOCR)
            for (n, track) in ocrTracks.enumerated() {
                let count = Double(ocrTracks.count)
                job.status = .readingSubtitles(Double(n) / count)
                updateDock()
                try await control.checkpoint()
                let ocrRunner = ProcessRunner(stallTimeout: 120)
                self.runner = ocrRunner
                let result = try await SubtitleOCR.convert(
                    track: track, source: film, probe: probe, folder: scratch, control: control,
                    runner: ocrRunner
                ) { p in
                    Task { @MainActor in
                        if case .readingSubtitles = job.status { job.status = .readingSubtitles((Double(n) + p) / count) }
                        DockProgress.store?.updateDock()
                    }
                }
                self.runner = nil
                guard let i = subtitles.firstIndex(where: { $0.id == track.id }) else { continue }
                let name = Languages.name(track.language) + (track.isForced ? " (forced)" : "")
                if result.cueCount == 0 {
                    subtitles.remove(at: i)
                    job.notes.append("No text was found in the \(name) picture subtitles, so they were left out.")
                } else {
                    subtitles[i] = SubtitleTrack(source: .file(result.file), language: track.language, title: track.title,
                                                 include: true, isDefault: track.isDefault, isForced: track.isForced,
                                                 addedByUser: track.addedByUser)
                    job.notes.append("\(name) picture subtitles were read into text (\(result.cueCount) lines).")
                }
            }
            // Every subtitle file is rewritten as clean UTF-8, so none of its lines can get lost.
            var cueCounts: [UUID: Int] = [:]
            for track in subtitles where track.include && !track.burnIn && !track.isImageBased {
                guard case .file(let url) = track.source, let i = subtitles.firstIndex(where: { $0.id == track.id }) else { continue }
                do {
                    let clean = try SubtitleFiles.prepare(url, into: scratch, name: "subtitles-\(i)", styled: false, duration: probe.duration, fit: fits[track.id])
                    subtitles[i].source = .file(clean.file)
                    cueCounts[track.id] = clean.cueCount
                } catch where !track.addedByUser {
                    // Found next to the film rather than chosen by you: no reason to stop for it.
                    subtitles[i].include = false
                    job.notes.append("Subtitles: \(url.lastPathComponent) was left out. \(error.localizedDescription)")
                }
            }
            job.status = .converting(0)
            updateDock()

            if job.destinationOverride != nil { RecentDestinations.add(destination) }
            let folder = job.metadata.outputSubfolders.reduce(destination) { $0.appendingPathComponent($1, isDirectory: true) }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let output = Self.uniqueURL(in: folder, base: job.metadata.outputBaseName,
                                        ext: probe.video == nil ? "m4a" : "m4v")
            let work = workFolder.appendingPathComponent(".mangoflicks-\(UUID().uuidString).m4v")
            workFile = work
            unfinishedFiles += useLocalWork ? [work, destination.appendingPathComponent(work.lastPathComponent)] : [work]

            guard let plan = ConversionPlanner.plan(for: job, source: film, settings: settings, artworkFile: artworkFile,
                                                    burnInTextFile: burnFile, chaptersFile: chaptersFile,
                                                    subtitles: subtitles, output: work) else { return }
            job.notes += plan.notes

            // 1. Converting
            let runner = ProcessRunner(stallTimeout: 120)
            self.runner = runner
            defer { self.runner = nil }
            try await runner.run(ffmpeg, plan.arguments, onLine: Self.progressHandler(job: job, duration: probe.duration))

            // 2. Tagging: cast and crew, then make sure the result is complete.
            job.status = .tagging
            updateDock()
            let metadata = job.metadata
            await Task.detached { MetadataPostProcessor.writeCastAndCrew(metadata, to: work) }.value
            // Without this, Apple's players pick the empty "forced" side of the subtitles and show nothing.
            let wanted = ConversionPlanner.softTracks(subtitles)
            if !wanted.isEmpty {
                let flagged = try await Task.detached { try SubtitleFlags.apply(to: work, forced: wanted.map(\.isForced)) }.value
                if flagged < wanted.count { throw SubtitleFileError.lost("\(flagged) of \(wanted.count) tracks") }
            }
            let check = try await ProbeResult.probe(work)
            let tolerance = max(3, probe.duration * 0.02)
            if probe.duration > 0, abs(check.duration - probe.duration) > tolerance {
                throw FFmpegError.failed("The converted file is shorter than the original (\(Int(check.duration))s of \(Int(probe.duration))s). The original was left untouched.")
            }
            // Stricter before an original may go to the Trash: a file cut short can still pass the check above.
            let expected = probe.pictureSeconds
            let complete = expected > 0 && expected - check.pictureSeconds <= min(2, max(0.5, expected * 0.1))
            // The same for the subtitles: every track is there, with its lines in it.
            let written = check.subtitles
            if written.count < wanted.count {
                throw SubtitleFileError.lost("\(written.count) of \(wanted.count) tracks")
            }
            for (track, stream) in zip(wanted, written) {
                let samples = Int(stream.nbFrames ?? "") ?? 0
                if let cues = cueCounts[track.id], samples < cues {
                    throw SubtitleFileError.lost("\(Languages.name(track.language)): \(samples) of \(cues) lines")
                }
                if samples == 0 { job.notes.append("The \(Languages.name(track.language)) subtitle track in the original is empty.") }
            }
            if runner.standardErrorText.contains("Error decoding subtitles") {
                job.notes.append("Some subtitle lines inside the original couldn't be read and were skipped.")
            }
            // Read the tags back to make sure the metadata really went in.
            let missing = MetadataPostProcessor.missingTags(in: check, expected: metadata)
            if !missing.isEmpty {
                job.notes.append("Metadata check: \(missing.joined(separator: ", ")) didn't make it into the file.")
            }

            // 3. Optimizing: the file is already fast-start; move it into place (across the network if needed).
            job.status = .copying(0)
            job.speed = ""
            updateDock()
            if useLocalWork {
                let staging = destination.appendingPathComponent(work.lastPathComponent)
                job.copyTarget = Self.volumeName(of: destination)
                try await FileCopier.copy(work, to: staging, then: output, control: control) { p in
                    Task { @MainActor in
                        guard case .copying = job.status else { return }
                        job.status = .copying(p.fraction)
                        job.speed = FileCopier.describe(p)
                        DockProgress.store?.updateDock()
                    }
                }
                job.speed = ""
                try? fm.removeItem(at: work)
            } else {
                try fm.moveItem(at: work, to: output)
            }
            workFile = nil

            // 4. Importing
            var delivered = true
            if job.addToTV || job.addToRemoteTV { job.status = .importing; updateDock() }
            if job.addToTV {
                do {
                    try TVAppImporter.add(output)
                    job.notes.append("Added to the TV app on this Mac.")
                } catch {
                    delivered = false
                    job.notes.append(error.localizedDescription)
                }
            }
            if job.addToRemoteTV {
                do {
                    try await TVAppImporter.sendToOtherMac(output, folder: AppSettings.remoteTVFolder)
                    job.notes.append("Sent to the TV app on your other Mac.")
                } catch {
                    delivered = false
                    job.notes.append(error.localizedDescription)
                }
            }

            removeOriginalIfWanted(job, delivered: delivered, complete: complete)
            MetadataPostProcessor.applyFinderTags(job.metadata, to: output)
            job.status = .done(output)
            Notifier.jobFinished(job, output: output)
        } catch FFmpegError.cancelled {
            job.status = .cancelled
        } catch {
            job.status = .failed(error.localizedDescription)
            Notifier.jobFailed(job, reason: error.localizedDescription)
        }
        job.queued = false
        self.runner = nil
        if let workFile { try? fm.removeItem(at: workFile) }
        try? fm.removeItem(at: scratch)
        updateDock()
        scheduleSave()
    }

    /// Overall queue progress on the Dock icon.
    func updateDock() {
        let active = jobs.filter { $0.status.isActive || ($0.queued && $0.status == .ready) }
        guard isRunning, !active.isEmpty else {
            DockProgress.set(nil)
            return
        }
        let total = active.reduce(0.0) { sum, job in
            switch job.status {
            case .readingSubtitles(let p): return sum + p * 0.2
            case .converting(let p): return sum + 0.2 + p * 0.7
            case .tagging: return sum + 0.92
            case .copying(let p): return sum + 0.92 + p * 0.06
            case .importing: return sum + 0.98
            default: return sum
            }
        }
        DockProgress.set(total / Double(active.count), paused: isPaused)
    }

    /// Keep originals or move them to the Trash: remembered for new videos, and applied to every video
    /// already in the list, including the one converting now. One video can still be changed afterwards.
    func setAfterConversion(_ choice: AfterConversion) {
        UserDefaults.standard.set(choice.rawValue, forKey: AppSettings.Key.afterConversion)
        for job in jobs { job.trashOriginal = choice == .trash }
        scheduleSave()
    }

    /// Moves the original (and the subtitle files beside it) to the Trash, if this video asks for it.
    /// Only after the new file was checked complete and, when TV import is on, added. Originals are
    /// never deleted outright, and the Trash is never emptied, so they can be put back.
    private func removeOriginalIfWanted(_ job: ConversionJob, delivered: Bool, complete: Bool) {
        guard job.trashOriginal else { return }
        guard delivered else {
            job.notes.append("Original kept because adding to the TV app didn't work.")
            return
        }
        guard job.subtitleProblem == nil else {
            job.notes.append("Original kept because of the subtitles, so you can convert it again.")
            return
        }
        guard complete else {
            job.notes.append("Original kept because the new file may be missing part of the video. The original could be damaged or cut short.")
            return
        }
        let files = [job.sourceURL] + ConversionPlanner.externalSubtitles(for: job.sourceURL).map(\.0)
        let fm = FileManager.default
        var trashed = 0
        var failure: Error?
        for file in files {
            do {
                try fm.trashItem(at: file, resultingItemURL: nil)
                trashed += 1
            } catch {
                if file == job.sourceURL { failure = error; break }
            }
        }
        if let failure {
            if VolumeInfo.isNetwork(job.sourceURL) {
                job.notes.append("This network drive has no Trash, so the original was kept.")
            } else {
                job.notes.append("Couldn't move the original to the Trash, so it was kept: \(failure.localizedDescription)")
            }
        } else if trashed > 0 {
            job.notes.append(trashed > 1 ? "Original and its subtitle files moved to the Trash (the Trash isn't emptied)."
                                         : "Original moved to the Trash (the Trash isn't emptied).")
        }
    }

    private static func needsFitting(_ subtitles: [SubtitleTrack]) -> Bool { subtitles.contains(where: \.needsFitting) }

    /// Copies a film from a network drive into the scratch folder, or returns the original when there
    /// isn't room for it and the new file, or the copy fails.
    private func localCopy(of job: ConversionJob, in scratch: URL, control: JobControl) async throws -> URL {
        let source = job.sourceURL
        let size = Double(job.fileBytes)
        let free = (try? scratch.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage ?? 0
        guard size > 0, Double(free) > size * 2.2 + 5_000_000_000 else { return source }
        let copy = scratch.appendingPathComponent("film").appendingPathExtension(source.pathExtension)
        job.status = .readingSubtitles(0)
        updateDock()
        defer { job.speed = "" }
        do {
            try await FileCopier.copy(source, to: scratch.appendingPathComponent("film.partial"), then: copy, control: control) { p in
                Task { @MainActor in
                    guard case .readingSubtitles = job.status else { return }
                    job.status = .readingSubtitles(p.fraction * 0.9)
                    job.speed = FileCopier.describe(p)
                    DockProgress.store?.updateDock()
                }
            }
            return copy
        } catch FFmpegError.cancelled {
            throw FFmpegError.cancelled
        } catch {
            return source
        }
    }

    /// Compares every subtitle file with the voices in the film. Corrections are returned by track;
    /// files that don't fit are left out when another one in the same language does, and pointed out if not.
    private func fitSubtitles(_ job: ConversionJob, _ subtitles: inout [SubtitleTrack], film: URL, probe: ProbeResult,
                              ffmpeg: URL, scratch: URL, control: JobControl) async throws -> [UUID: SubtitleSync.Fit] {
        var files: [(track: SubtitleTrack, url: URL)] = []
        for t in subtitles where t.needsFitting {
            if case .file(let url) = t.source { files.append((t, url)) }
        }
        // Surround sound first: its centre channel is nearly all speech.
        guard !files.isEmpty, let sound = probe.audio.first(where: { ($0.channels ?? 0) >= 6 }) ?? probe.audio.first else { return [:] }

        job.status = .readingSubtitles(0)
        updateDock()
        try await control.checkpoint()
        let pcm = scratch.appendingPathComponent("speech.pcm")
        defer { try? FileManager.default.removeItem(at: pcm) }
        let duration = probe.duration
        let listener = ProcessRunner(stallTimeout: 120)
        self.runner = listener
        defer { self.runner = nil }
        let speech: SpeechTrack
        do {
            try await listener.run(ffmpeg, SubtitleSync.arguments(source: film, stream: sound, output: pcm)) { line in
                guard line.hasPrefix("out_time_us="), duration > 0,
                      let micro = Double(line.dropFirst("out_time_us=".count)), micro > 0 else { return }
                let p = min(1, micro / 1_000_000 / duration)
                Task { @MainActor in
                    if case .readingSubtitles = job.status { job.status = .readingSubtitles(p) }
                    DockProgress.store?.updateDock()
                }
            }
            speech = try await Task.detached { try SpeechTrack(pcm: pcm) }.value
        } catch FFmpegError.cancelled {
            throw FFmpegError.cancelled
        } catch {
            job.notes.append("The subtitle timing couldn't be checked, because the film's sound couldn't be read.")
            return [:]
        }

        var fits: [UUID: SubtitleSync.Fit] = [:]
        for (track, url) in files {
            try await control.checkpoint()
            fits[track.id] = await Task.detached { SubtitleFiles.fit(url, to: speech) }.value
        }
        let right = Set(files.filter { [.good, .moved].contains(fits[$0.track.id]?.verdict) && !$0.track.isForced }.map(\.track.language))
        for (track, url) in files {
            guard let fit = fits[track.id], let i = subtitles.firstIndex(where: { $0.id == track.id }) else { continue }
            let name = url.lastPathComponent
            switch fit.verdict {
            case .good, .unsure:
                break
            case .moved:
                job.notes.append("Subtitles: \(name) was timed for another version of the film, so its lines were \(SubtitleSync.describe(fit)).")
            case .noMatch where !track.addedByUser && right.contains(track.language):
                subtitles[i].include = false
                job.notes.append("Subtitles: \(name) was left out, because it doesn't match the speech and another \(Languages.name(track.language)) file does.")
            case .noMatch:
                subtitles[i].doubtful = true
                job.subtitleProblem("\(name) doesn't match the speech in this film, so it may be for another version. Try another subtitle file and choose Convert Again.")
            }
        }
        return fits
    }

    nonisolated static func progressHandler(job: ConversionJob, duration: Double) -> (String) -> Void {
        return { line in
            if line.hasPrefix("out_time_us=") {
                let micro = Double(line.dropFirst("out_time_us=".count)) ?? 0
                guard duration > 0, micro > 0 else { return }
                let p = min(1, micro / 1_000_000 / duration)
                Task { @MainActor in
                    if case .converting = job.status { job.status = .converting(p) }
                    DockProgress.store?.updateDock()
                }
            } else if line.hasPrefix("speed=") {
                let speed = line.dropFirst("speed=".count).trimmingCharacters(in: .whitespaces)
                Task { @MainActor in job.speed = speed == "N/A" ? "" : speed }
            }
        }
    }

    static func uniqueURL(in folder: URL, base: String, ext: String = "m4v") -> URL {
        let safe = base
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: " -")
            .trimmingCharacters(in: .whitespaces)
        var url = folder.appendingPathComponent(safe + "." + ext)
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(safe) \(n).\(ext)")
            n += 1
        }
        return url
    }

    // MARK: Watch folders

    /// Starts (or stops) polling the watch folders, based on Settings.
    func restartWatching() {
        watchTask?.cancel()
        watchTask = nil
        lastSizes = [:]
        guard AppSettings.watchEnabled, !AppSettings.watchFolders.isEmpty else { return }
        watchTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.scanWatchFolders()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    private func scanWatchFolders() {
        var seen = AppSettings.watchSeen
        var found: [URL] = []
        let fm = FileManager.default
        let output = AppSettings.outputFolder.standardizedFileURL.path
        for path in AppSettings.watchFolders {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            guard VolumeInfo.isReachable(folder),
                  let e = fm.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey],
                                        options: [.skipsHiddenFiles, .skipsPackageDescendants])
            else { continue }
            while let file = e.nextObject() as? URL {
                let p = file.standardizedFileURL.path
                guard Self.isVideo(file), !seen.contains(p), !p.hasPrefix(output + "/"),
                      !jobs.contains(where: { $0.sourceURL.standardizedFileURL.path == p })
                else { continue }
                let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                // Only pick up files that have stopped growing (finished downloading or copying).
                if size > 0, lastSizes[p] == size {
                    found.append(file)
                    seen.insert(p)
                    lastSizes[p] = nil
                } else {
                    lastSizes[p] = size
                }
            }
        }
        if !found.isEmpty {
            AppSettings.watchSeen = seen
            add(urls: found)
            // A watch folder can send its videos to its own destination with its own preset.
            for file in found {
                guard let options = WatchFolderOptions.forFile(file),
                      let job = jobs.first(where: { $0.sourceURL.standardizedFileURL == file.standardizedFileURL })
                else { continue }
                if !options.destination.isEmpty { job.destinationOverride = URL(fileURLWithPath: options.destination, isDirectory: true) }
                if let p = ConversionPreset(rawValue: options.preset) { job.presetOverride = p }
            }
        }
    }
}

/// Writes the iTunes "iTunMOVI" atom (cast, directors) that ffmpeg can't write itself.
/// Uses AtomicParsley if it's installed (`brew install atomicparsley`); skipped otherwise.
enum MetadataPostProcessor {
    /// Lists the important tags that are missing from a finished file.
    static func missingTags(in probe: ProbeResult, expected m: VideoMetadata) -> [String] {
        let tags = Dictionary((probe.format.tags ?? [:]).map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: { a, _ in a })
        var missing: [String] = []
        if (tags["title"] ?? "").isEmpty { missing.append("title") }
        if !m.year.isEmpty, (tags["date"] ?? "").isEmpty { missing.append("year") }
        if !m.genre.isEmpty, (tags["genre"] ?? "").isEmpty { missing.append("genre") }
        if !m.overview.isEmpty, (tags["description"] ?? tags["synopsis"] ?? "").isEmpty { missing.append("description") }
        if m.kind == .tvShow {
            if (tags["show"] ?? "").isEmpty { missing.append("show name") }
            if (tags["season_number"] ?? "").isEmpty { missing.append("season") }
            if (tags["episode_sort"] ?? "").isEmpty { missing.append("episode number") }
        }
        if m.posterURL != nil, !probe.streams.contains(where: \.isAttachedPicture) { missing.append("artwork") }
        return missing
    }

    /// Tags that ffmpeg can't write: sort names, the encoder name and cast and crew (iTunMOVI),
    /// which the TV app reads for sorting and for the Cast & Crew section.
    static func writeCastAndCrew(_ m: VideoMetadata, to file: URL) {
        guard let tool = FFmpegLocator.find("AtomicParsley") else { return }

        func people(_ list: String) -> [[String: String]] {
            list.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .map { ["name": $0] }
        }
        func x(_ k: ExtraTag) -> String { m[extra: k].trimmingCharacters(in: .whitespacesAndNewlines) }
        func or(_ k: ExtraTag, _ auto: String) -> String { x(k).isEmpty ? auto : x(k) }
        let tv = m.kind == .tvShow && !m.showName.isEmpty
        var args = [file.path, "--encodingTool", or(.encodingTool, "MangoFlicks"),
                    "--sortOrder", "name", or(.sortName, sortKey(m.displayTitle))]
        switch m.kind {
        case .tvShow where !m.showName.isEmpty:
            args += ["--sortOrder", "show", or(.sortShow, sortKey(m.showName)),
                     "--sortOrder", "album", or(.sortAlbum, sortKey("\(m.showName), Season \(m.season)")),
                     "--sortOrder", "albumartist", or(.sortAlbumArtist, sortKey(m.showName)),
                     "--sortOrder", "artist", or(.sortArtist, sortKey(m.showName))]
        case .podcast, .education where !m.showName.isEmpty:
            args += ["--sortOrder", "album", or(.sortAlbum, sortKey(m.showName))]
        default:
            if !x(.sortAlbum).isEmpty { args += ["--sortOrder", "album", x(.sortAlbum)] }
            if !x(.sortArtist).isEmpty { args += ["--sortOrder", "artist", x(.sortArtist)] }
            if !x(.sortAlbumArtist).isEmpty { args += ["--sortOrder", "albumartist", x(.sortAlbumArtist)] }
        }
        if !x(.sortComposer).isEmpty { args += ["--sortOrder", "composer", x(.sortComposer)] }
        // Text tags typed in Sorting and Advanced replace what was filled in automatically.
        let text: [(ExtraTag, String)] = [(.album, "--album"), (.grouping, "--grouping"), (.artist, "--artist"),
                                          (.albumArtist, "--albumArtist"), (.composer, "--composer"),
                                          (.copyright, "--copyright"), (.encodedBy, "--encodedBy"),
                                          (.account, "--apID"), (.xid, "--xID")]
        for (k, flag) in text where !x(k).isEmpty { args += [flag, x(k)] }
        for (k, flag) in [(ExtraTag.contentID, "--cnID"), (.genreID, "--geID")] {
            if let n = Int(x(k)) { args += [flag, String(n)] }
        }
        if let date = utc(x(.purchaseDate)) { args += ["--purchaseDate", date] }
        if let n = Int(x(.trackNumber)) { args += ["--tracknum", Int(x(.trackCount)).map { "\(n)/\($0)" } ?? String(n)] }
        if let n = Int(x(.discNumber)) { args += ["--disk", Int(x(.discCount)).map { "\(n)/\($0)" } ?? String(n)] }
        if tv {
            if !x(.episodeID).isEmpty { args += ["--TVEpisode", x(.episodeID)] }
            if x(.useDVDOrder) == "1" {
                if let s = Int(x(.dvdSeason)) { args += ["--TVSeasonNum", String(s)] }
                if let e = Int(x(.dvdEpisode)) { args += ["--TVEpisodeNum", String(e)] }
            }
            if !x(.seasonDescription).isEmpty { args += ["--storedesc", x(.seasonDescription)] }
        }
        if ["clean", "explicit"].contains(x(.advisory)) { args += ["--advisory", x(.advisory)] }
        if let stars = Int(x(.starRating)), (1...5).contains(stars) { args += ["--Rating", String(stars * 20)] }
        if !x(.tagline).isEmpty { args += ["--rDNSatom", x(.tagline), "name=TAGLINE", "domain=com.apple.iTunes"] }
        if !x(.customKind).isEmpty { args += ["--rDNSatom", x(.customKind), "name=KIND", "domain=app.mangoflicks"] }

        var plist: [String: Any] = [:]
        if !m.cast.isEmpty { plist["cast"] = people(m.cast) }
        if !m.director.isEmpty { plist["directors"] = people(m.director) }
        if !x(.coDirectors).isEmpty { plist["codirectors"] = people(x(.coDirectors)) }
        if !x(.producers).isEmpty { plist["producers"] = people(x(.producers)) }
        if !x(.screenwriters).isEmpty { plist["screenwriters"] = people(x(.screenwriters)) }
        if !x(.studio).isEmpty { plist["studio"] = x(.studio) }
        if !plist.isEmpty,
           let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0),
           let xml = String(data: data, encoding: .utf8) {
            args += ["--rDNSatom", xml, "name=iTunMOVI", "domain=com.apple.iTunes"]
        }
        if let label = m.rating, let country = m.ratingCountry,
           let value = RatingTable.itunesValue(label: label, country: country, tv: m.kind == .tvShow) {
            args += ["--rDNSatom", value, "name=iTunEXTC", "domain=com.apple.iTunes"]
        }
        args.append("--overWrite")

        let p = Process()
        p.executableURL = tool
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        guard (try? ChildProcesses.launch(p)) != nil else { return }
        p.waitUntilExit()
    }

    /// "2026-11-25" (or a full ISO date) as the UTC time stamp MP4 date tags use.
    static func utc(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count >= 10 else { return nil }
        let day = String(t.prefix(10))
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        guard f.date(from: day) != nil else { return nil }
        return day + "T00:00:00Z"
    }

    /// Finder tags for the finished file.
    static func applyFinderTags(_ m: VideoMetadata, to file: URL) {
        let tags = m[extra: .finderTags].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !tags.isEmpty else { return }
        try? (file as NSURL).setResourceValue(tags, forKey: .tagNamesKey)
    }

    /// "The Holdovers" sorts as "Holdovers", as in the TV app's own library.
    static func sortKey(_ name: String) -> String {
        for article in ["The ", "A ", "An "] where name.hasPrefix(article) && name.count > article.count {
            return String(name.dropFirst(article.count))
        }
        return name
    }
}

/// A section of the queue: one TV show (episodes in order), or all films, or all home videos.
struct QueueGroup: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let kind: MediaKind?
    let jobs: [ConversionJob]
}
