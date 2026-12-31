import Foundation

/// The queue saved as JSON in ~/Library/Application Support/MangoFlicks/queue.json, so it survives a
/// restart: unfinished videos come back ready (still queued, but the queue only starts by itself when
/// auto-start is on), finished and failed ones come back with their notes.
struct PersistedQueue: Codable {
    var version = 1
    var jobs: [PersistedJob]
    /// Shows whose episodes were reordered by hand.
    var manualGroups: [String]? = nil
}

struct PersistedSubtitle: Codable {
    var embeddedIndex: Int?
    var embeddedCodec: String?
    var filePath: String?
    var language: String
    var title: String
    var include: Bool
    var isDefault: Bool
    var isForced: Bool
    var burnIn: Bool
    var ocr: Bool
    var addedByUser: Bool?
    var fitTiming: Bool?

    init(_ t: SubtitleTrack) {
        switch t.source {
        case .embedded(let index, let codec): embeddedIndex = index; embeddedCodec = codec
        case .file(let url): filePath = url.path
        }
        language = t.language; title = t.title; include = t.include
        isDefault = t.isDefault; isForced = t.isForced; burnIn = t.burnIn; ocr = t.ocr
        addedByUser = t.addedByUser
        fitTiming = t.fitTiming
    }

    /// A file that has gone missing is kept: converting then says so instead of leaving it out quietly.
    var track: SubtitleTrack? {
        let source: SubtitleTrack.Source
        if let i = embeddedIndex { source = .embedded(streamIndex: i, codec: embeddedCodec ?? "unknown") }
        else if let p = filePath { source = .file(URL(fileURLWithPath: p)) }
        else { return nil }
        var t = SubtitleTrack(source: source, language: language, title: title, include: include,
                              isDefault: isDefault, isForced: isForced, burnIn: burnIn)
        t.ocr = ocr
        t.addedByUser = addedByUser ?? false
        t.fitTiming = fitTiming ?? true
        return t
    }
}

struct PersistedJob: Codable {
    var sourcePath: String
    var metadata: VideoMetadata
    var probe: ProbeResult?
    /// probing, ready, done, failed or cancelled. Videos that were converting are saved as ready.
    var status: String
    var statusDetail: String?
    var queued: Bool
    var needsReview: Bool
    var isMatched: Bool
    var matchSource: MetadataSource?
    var lookupMessage: String?
    var notes: [String]
    var mode: String
    var presetOverride: String?
    var destinationOverride: String?
    var addToTV: Bool
    var addToRemoteTV: Bool
    var trashOriginal: Bool
    var deinterlaceOverride: DeinterlaceMode?
    var hdr: HDRInfo?
    var interlaced: Bool
    var audio: [AudioChoice]
    var subtitles: [PersistedSubtitle]
    var chapterStarts: [Double]
    var chapterTitles: [String]
    var chaptersEdited: Bool
    var thumbnailPath: String?
    var appliedRules: [String]
}

extension QueueStore {
    static var queueFile: URL {
        // A separate queue file can be given at launch (-queueFile <path>), for testing next to a running copy.
        if let path = UserDefaults.standard.string(forKey: "queueFile"), !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangoFlicks/queue.json")
    }

    private func persisted(_ job: ConversionJob) -> PersistedJob {
        var status = "ready"
        var detail: String?
        var queued = job.queued
        switch job.status {
        case .probing: status = "probing"
        case .ready: status = "ready"
        case .readingSubtitles, .converting, .tagging, .copying, .importing:
            status = "ready"   // comes back waiting in the queue
            queued = true
        case .done(let url): status = "done"; detail = url.path; queued = false
        case .failed(let m): status = "failed"; detail = m; queued = false
        case .cancelled: status = "cancelled"; queued = false
        }
        return PersistedJob(
            sourcePath: job.sourceURL.path, metadata: job.metadata, probe: job.probe, status: status,
            statusDetail: detail, queued: queued, needsReview: job.needsReview, isMatched: job.isMatched,
            matchSource: job.matchSource, lookupMessage: job.lookupMessage, notes: job.notes,
            mode: job.mode.rawValue, presetOverride: job.presetOverride?.rawValue,
            destinationOverride: job.destinationOverride?.path, addToTV: job.addToTV,
            addToRemoteTV: job.addToRemoteTV, trashOriginal: job.trashOriginal,
            deinterlaceOverride: job.deinterlaceOverride, hdr: job.hdr, interlaced: job.interlaced,
            audio: job.audio, subtitles: job.subtitles.map(PersistedSubtitle.init),
            chapterStarts: job.chapters.map(\.start), chapterTitles: job.chapters.map(\.title),
            chaptersEdited: job.chaptersEdited, thumbnailPath: job.thumbnailURL?.path,
            appliedRules: job.appliedRules)
    }

    private func snapshot() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try? encoder.encode(PersistedQueue(jobs: jobs.map(persisted), manualGroups: manualGroups.sorted()))
    }

    /// Writes the queue now, if anything changed since the last save.
    func saveNow() {
        guard let data = snapshot(), data != lastSavedData else { return }
        let file = Self.queueFile
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if (try? data.write(to: file, options: .atomic)) != nil { lastSavedData = data }
    }

    /// Saves a second after the last change.
    func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Catches edits made in the drawers (metadata, tracks, chapters) that don't call scheduleSave.
    func startAutosave() {
        autosaveTask?.cancel()
        autosaveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                self?.saveNow()
            }
        }
    }

    func restoreQueue() {
        guard let data = try? Data(contentsOf: Self.queueFile),
              let saved = try? JSONDecoder().decode(PersistedQueue.self, from: data) else { return }
        manualGroups.formUnion(saved.manualGroups ?? [])
        let fm = FileManager.default
        for p in saved.jobs {
            let url = URL(fileURLWithPath: p.sourcePath)
            guard !jobs.contains(where: { $0.sourceURL == url }) else { continue }
            let job = ConversionJob(sourceURL: url)
            job.metadata = p.metadata
            job.probe = p.probe
            job.needsReview = p.needsReview
            job.isMatched = p.isMatched
            job.matchSource = p.matchSource
            job.lookupMessage = p.lookupMessage
            job.notes = p.notes
            job.mode = ProcessingMode(rawValue: p.mode) ?? .convert
            job.presetOverride = p.presetOverride.flatMap(ConversionPreset.init(rawValue:))
            job.destinationOverride = p.destinationOverride.map { URL(fileURLWithPath: $0, isDirectory: true) }
            job.addToTV = p.addToTV
            job.addToRemoteTV = p.addToRemoteTV
            job.trashOriginal = p.trashOriginal
            job.deinterlaceOverride = p.deinterlaceOverride
            job.hdr = p.hdr
            job.interlaced = p.interlaced
            job.audio = p.audio
            job.subtitles = p.subtitles.compactMap(\.track)
            job.chapters = zip(p.chapterStarts, p.chapterTitles).map { ChapterMark(start: $0, title: $1) }
            job.chaptersEdited = p.chaptersEdited
            if let t = p.thumbnailPath, fm.fileExists(atPath: t) { job.thumbnailURL = URL(fileURLWithPath: t) }
            job.appliedRules = p.appliedRules

            switch p.status {
            case "done":
                job.status = .done(URL(fileURLWithPath: p.statusDetail ?? ""))
            case "failed":
                job.status = .failed(p.statusDetail ?? "Failed.")
            case "cancelled":
                job.status = .cancelled
            default:
                if !fm.fileExists(atPath: url.path) {
                    // Skipped, with a note saying why; "Convert Again" works once the file is back.
                    job.queued = false
                    job.status = .failed(VolumeInfo.isReachable(url)
                        ? "The original file is no longer at \(url.path), so it was skipped."
                        : "The drive holding this file isn't connected, so it was skipped. Connect it and choose Convert Again.")
                } else if job.probe == nil || p.status == "probing" {
                    job.queued = p.queued
                    job.status = .probing
                    Task { await prepare(job) }
                } else {
                    job.queued = p.queued
                    job.status = .ready
                }
            }
            jobs.append(job)
        }
        lastSavedData = snapshot()
        if selection == nil { selection = jobs.first?.id }
        if AppSettings.autoStart, !queuedJobs.isEmpty {
            Task { @MainActor [weak self] in self?.start(manual: false) }
        }
    }
}
