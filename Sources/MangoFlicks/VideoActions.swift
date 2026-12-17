import SwiftUI

// The Video menu's commands: reload a video's details from its file name or its own tags, run the
// rules again, and step through the videos.

extension QueueStore {
    /// Details read from the file name. Load replaces the main details; Merge only fills empty ones.
    func loadFromFileName(_ job: ConversionJob, merge: Bool) {
        apply(FilenameParser.parse(job.sourceURL), to: job, merge: merge, from: "the file name")
    }

    /// Details from the tags already in the file, such as one tagged before by another app.
    func loadFromFile(_ job: ConversionJob, merge: Bool) {
        guard let tags = job.probe?.format.tags, !tags.isEmpty else {
            job.lookupMessage = "This file has no tags to read."
            return
        }
        var t: [String: String] = [:]
        for (k, v) in tags { t[k.lowercased()] = v.trimmingCharacters(in: .whitespacesAndNewlines) }
        var m = VideoMetadata()
        m.kind = job.metadata.kind
        if let show = t["show"], !show.isEmpty {
            m.kind = .tvShow
            m.showName = show
            m.season = Int(t["season_number"] ?? "") ?? 0
            m.episode = Int(t["episode_sort"] ?? "") ?? 0
            m.network = t["network"] ?? ""
        }
        m.title = t["title"] ?? ""
        if let date = t["date"] ?? t["year"] ?? t["creation_time"], date.count >= 4 { m.year = String(date.prefix(4)) }
        m.genre = t["genre"] ?? ""
        m.overview = t["synopsis"] ?? t["description"] ?? t["comment"] ?? ""
        m.comment = t["comment"] ?? ""
        apply(m, to: job, merge: merge, from: "the file's own tags")
    }

    private func apply(_ found: VideoMetadata, to job: ConversionJob, merge: Bool, from source: String) {
        var m = job.metadata
        func take(_ path: WritableKeyPath<VideoMetadata, String>) {
            let value = found[keyPath: path]
            guard !value.isEmpty else { return }
            if !merge || m[keyPath: path].isEmpty { m[keyPath: path] = value }
        }
        func takeInt(_ path: WritableKeyPath<VideoMetadata, Int>) {
            let value = found[keyPath: path]
            guard value > 0 else { return }
            if !merge || m[keyPath: path] == 0 { m[keyPath: path] = value }
        }
        if !merge { m.kind = found.kind }
        take(\.title); take(\.showName); take(\.year); take(\.genre); take(\.overview); take(\.network); take(\.comment)
        takeInt(\.season); takeInt(\.episode)
        job.metadata = m
        if !merge {
            job.isMatched = false
            job.matchSource = nil
            job.needsReview = true
        }
        job.lookupMessage = (merge ? "Empty details filled in from " : "Details loaded from ") + source + "."
        scheduleSave()
    }

    /// Runs the rules from Settings on the video again, for after rules were changed.
    func runRulesAgain(_ job: ConversionJob) {
        job.appliedRules = []
        RulesEngine.apply(to: job)
        RulesEngine.apply(to: job, when: .afterLookup)
        job.lookupMessage = job.appliedRules.isEmpty ? "No rules matched this video." : nil
        scheduleSave()
    }

    /// Selects the next or the previous video in the list as it's shown.
    func selectAdjacent(_ step: Int, in order: [ConversionJob]) {
        guard !order.isEmpty else { return }
        let current = order.firstIndex { selectedIDs.contains($0.id) }
        let next = current.map { min(max($0 + step, 0), order.count - 1) } ?? (step > 0 ? 0 : order.count - 1)
        selectedIDs = [order[next].id]
    }

    /// Opens the finished file in the TV app.
    func showInTV(_ job: ConversionJob) {
        guard case .done(let url) = job.status else { return }
        if let tv = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.TV") {
            NSWorkspace.shared.open([url], withApplicationAt: tv, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}

/// The Video menu, also used for the right-click menu's details commands.
struct VideoDetailsCommands: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob?

    var body: some View {
        let job = job
        let none = job == nil
        Button("Look Up Details Again") { if let job { Task { await store.lookup(job) } } }
            .keyboardShortcut("r", modifiers: [.command])
            .disabled(none || job?.isLookingUp == true)
        if job?.metadata.kind == .tvShow {
            Menu("Look Up On") {
                ForEach([MetadataSource.tmdb, .tvdb], id: \.self) { source in
                    Button(source.label) { if let job { Task { await store.lookup(job, on: source) } } }
                        .disabled(!store.isAvailable(source))
                }
            }
            .disabled(none)
        }
        Button("Choose Match…") { store.matchPickerJob = job }
            .disabled(none)
        Divider()
        Menu("Load Details") {
            Button("From the File Name") { if let job { store.loadFromFileName(job, merge: false) } }
            Button("From the File's Tags") { if let job { store.loadFromFile(job, merge: false) } }
        }
        .disabled(none)
        Menu("Merge Details") {
            Button("From the File Name") { if let job { store.loadFromFileName(job, merge: true) } }
            Button("From the File's Tags") { if let job { store.loadFromFile(job, merge: true) } }
        }
        .disabled(none)
        Button("Run Rules Again") { if let job { store.runRulesAgain(job) } }
            .disabled(none)
    }
}

extension ConversionJob {
    var isFinishedSuccessfully: Bool { if case .done = status { return true } else { return false } }
}
