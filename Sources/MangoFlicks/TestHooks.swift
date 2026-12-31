import SwiftUI
import AppKit

/// Launch-argument hooks used only to check the interface in a test copy:
///   -snapshotTo <folder>   saves PNGs of the main window and quits
///   -testPoster <image>    applies the image as the first video's own poster before the snapshots
///   -testPosterMany YES    with -testPoster: puts it on all but the last video, then undoes it, and writes
///                          what each video has at every step to <folder>/posters.txt
enum TestHooks {
    @MainActor
    static func run(store: QueueStore) {
        let d = UserDefaults.standard
        if let out = d.string(forKey: "testRatings"), !out.isEmpty {
            // Looks up a few known titles and writes their ratings to <out>.
            Task { @MainActor in
                let client = TMDbClient(key: AppSettings.tmdbKey)
                var lines: [String] = ["home \(RatingTable.homeCountry)"]
                for id in [872585, 906126, 603] {   // Oppenheimer, Society of the Snow, The Matrix
                    let m = try? await client.apply(movieID: id, to: VideoMetadata())
                    lines.append("movie \(id) \(m?.title ?? "?") \(m?.rating ?? "-") \(m?.ratingCountry ?? "-") \(m.flatMap { RatingTable.itunesValue(label: $0.rating ?? "", country: $0.ratingCountry ?? "", tv: false) } ?? "-")")
                }
                for id in [1396, 95396] {   // Breaking Bad, Severance
                    var base = VideoMetadata(); base.kind = .tvShow; base.season = 1; base.episode = 1
                    let m = try? await client.apply(showID: id, to: base)
                    lines.append("tv \(id) \(m?.showName ?? "?") \(m?.rating ?? "-") \(m?.ratingCountry ?? "-") \(m.flatMap { RatingTable.itunesValue(label: $0.rating ?? "", country: $0.ratingCountry ?? "", tv: true) } ?? "-")")
                }
                try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
                NSApp.terminate(nil)
            }
            return
        }
        if let path = d.string(forKey: "testSync"), !path.isEmpty {
            sync(path)
            return
        }
        if let path = d.string(forKey: "testConvert"), !path.isEmpty {
            convert(path, store: store)
            return
        }
        if let add = d.string(forKey: "testAddFolder"), !add.isEmpty,
           let names = try? FileManager.default.contentsOfDirectory(atPath: add) {
            store.add(urls: names.sorted().map { URL(fileURLWithPath: add).appendingPathComponent($0) })
        }
        guard let folder = d.string(forKey: "snapshotTo"), !folder.isEmpty else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            let dir = URL(fileURLWithPath: folder, isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let first = store.orderedJobs.first {
                store.select([first.id])
                store.selection = first.id
            }
            try? await Task.sleep(for: .seconds(2))
            snap(dir.appendingPathComponent("1-selected.png"))
            if let path = d.string(forKey: "testPoster"), let job = store.selectedJob,
               let image = NSImage(contentsOfFile: path) {
                ArtworkStore.use(image: image, file: URL(fileURLWithPath: path), for: job)
                try? await Task.sleep(for: .seconds(2))
                snap(dir.appendingPathComponent("2-own-poster.png"))
                // A new lookup must keep it.
                job.metadata.artworkURL = nil
                try? await Task.sleep(for: .seconds(1))
                snap(dir.appendingPathComponent("3-after-lookup.png"))
            }
            if d.bool(forKey: "testPosterMany"), let path = d.string(forKey: "testPoster") {
                await posterMany(path, store: store, dir: dir)
            }
            if d.bool(forKey: "snapshotGuide") {
                await snapshotGuide(store: store, dir: dir)
            }
            if d.bool(forKey: "snapshotSteps") {
                let list = store.orderedJobs
                if list.count >= 4 {
                    list[1].status = .tagging
                    list[2].status = .copying(0.42); list[2].speed = "38 MB/s · 1 min left"
                    list[3].status = .converting(0.7)
                }
                store.selectMode = true
                store.select(Set(list.prefix(2).map(\.id)))
                try? await Task.sleep(for: .seconds(1.5))
                snap(dir.appendingPathComponent("steps.png"))
            }
            if d.bool(forKey: "snapshotAll") {
                await snapshotAll(store: store, dir: dir)
            }
            if d.bool(forKey: "snapshotSettings") {
                let host = NSHostingController(rootView: SettingsView().environment(store))
                let w = NSWindow(contentViewController: host)
                w.setContentSize(NSSize(width: 640, height: 560))
                w.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .seconds(2))
                snap(dir.appendingPathComponent("4-settings.png"), window: w)
            }
            NSApp.terminate(nil)
        }
    }

    @MainActor
    static func posterMany(_ path: String, store: QueueStore, dir: URL) async {
        guard let image = NSImage(contentsOfFile: path) else { return }
        for job in store.jobs { job.metadata.ownArtworkURL = nil }
        let undo = UndoManager()
        undo.groupsByEvent = false
        var lines: [String] = []
        func log(_ step: String) {
            lines.append(step + ": " + store.orderedJobs.map {
                "\($0.sourceURL.lastPathComponent)=\($0.metadata.ownArtworkURL?.lastPathComponent ?? "-")/\($0.metadata.genre)"
            }.joined(separator: " "))
        }
        store.selectMode = true
        store.select(Set(store.orderedJobs.dropLast().map(\.id)))
        guard let first = store.selectedJobs.first, let last = store.orderedJobs.last else { return }
        log("before")
        // Targets of a drop on a selected video, then on one outside the selection.
        lines.append("targets: \(store.targets(for: first).count) \(store.targets(for: last).count)")
        undo.beginUndoGrouping()
        // No file given, so the image is saved once and shared, like one dragged from a browser.
        store.usePoster(image, file: nil, for: store.targets(for: first), undo: undo)
        undo.endUndoGrouping()
        log("applied")
        try? await Task.sleep(for: .seconds(2))
        snap(dir.appendingPathComponent("many-applied.png"))
        first.metadata.genre = "Edited"
        undo.undo()
        log("undone")
        try? await Task.sleep(for: .seconds(1))
        snap(dir.appendingPathComponent("many-undone.png"))
        try? lines.joined(separator: "\n").write(to: dir.appendingPathComponent("posters.txt"), atomically: true, encoding: .utf8)
    }

    /// -testSync <film or sound file> -testSubtitles <file>|<file> -testOutput <text file>: compares each
    /// subtitle file with the speech, writes what it found, puts corrected copies next to the text file and quits.
    @MainActor
    static func sync(_ path: String) {
        let d = UserDefaults.standard
        let out = URL(fileURLWithPath: d.string(forKey: "testOutput") ?? path + ".sync.txt")
        let files = (d.string(forKey: "testSubtitles") ?? "").split(separator: "|").map { URL(fileURLWithPath: String($0)) }
        Task { @MainActor in
            var lines: [String] = []
            let pcm = FileManager.default.temporaryDirectory.appendingPathComponent("mf-sync-\(UUID().uuidString).pcm")
            do {
                guard let ffmpeg = FFmpegLocator.ffmpeg else { throw FFmpegError.notInstalled }
                let source = URL(fileURLWithPath: path)
                let probe = try await ProbeResult.probe(source)
                guard let sound = probe.audio.first(where: { ($0.channels ?? 0) >= 6 }) ?? probe.audio.first else { throw FFmpegError.failed("no sound") }
                let began = Date()
                try await ProcessRunner().run(ffmpeg, SubtitleSync.arguments(source: source, stream: sound, output: pcm))
                let speech = try SpeechTrack(pcm: pcm)
                lines.append(String(format: "sound %.0f s, read in %.1f s", speech.duration, Date().timeIntervalSince(began)))
                for (n, url) in files.enumerated() {
                    guard let fit = SubtitleFiles.fit(url, to: speech) else { lines.append("unreadable \(url.lastPathComponent)"); continue }
                    lines.append("\(fit.verdict) before \(String(format: "%.1f", fit.before)) after \(String(format: "%.1f", fit.after)) jumps \(fit.jumps) lines \(fit.cues.count): \(SubtitleSync.describe(fit)) [\(url.lastPathComponent)]")
                    _ = try? SubtitleFiles.prepare(url, into: out.deletingLastPathComponent(), name: "synced-\(n)", styled: false, duration: probe.duration, fit: fit)
                }
            } catch { lines.append("failed \(error.localizedDescription)") }
            try? FileManager.default.removeItem(at: pcm)
            try? lines.joined(separator: "\n").write(to: out, atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    /// -testConvert <video> [-testTV YES] [-testPoster <image>]: adds the video, tags it with sample
    /// details, converts it, writes the result to <video>.result and quits.
    @MainActor
    static func convert(_ path: String, store: QueueStore) {
        let d = UserDefaults.standard
        Task { @MainActor in
            store.add(urls: [URL(fileURLWithPath: path)])
            // -testSubtitles <file>,<file>: added straight away, while the video is still being read.
            if let subs = d.string(forKey: "testSubtitles"), !subs.isEmpty {
                store.jobs.first?.addSubtitleFiles(subs.split(separator: ",").map { URL(fileURLWithPath: String($0)) })
            }
            // -testTrashOriginals YES: switched on after the video was added, like the switch in the sidebar.
            if d.bool(forKey: "testTrashOriginals") { store.setAfterConversion(.trash) }
            var job: ConversionJob?
            for _ in 0..<60 {
                try? await Task.sleep(for: .seconds(1))
                job = store.jobs.first
                if let job, job.status == .ready, !job.isLookingUp { break }
            }
            guard let job else { NSApp.terminate(nil); return }
            var m = job.metadata
            if d.bool(forKey: "testTV") {
                m.kind = .tvShow; m.showName = "Harbour Lights"; m.title = "Arrival"; m.season = 2; m.episode = 1
                m.network = "BBC One"
            } else {
                m.kind = .movie; m.title = "The Test Film"
            }
            m.year = "2021"; m.genre = "Drama"
            m.overview = "A short test film used to check the tags the TV app reads."
            m.cast = "Ana Example, Ben Sample"; m.director = "Cleo Director"
            if d.bool(forKey: "testExtras") {
                let values: [ExtraTag: String] = [
                    .coDirectors: "Dee Co", .producers: "Pat Producer, Sam Producer", .screenwriters: "Wren Writer",
                    .studio: "Mango Studios", .grouping: "Test Group", .composer: "Cara Composer",
                    .sortName: "Film, The Test", .discNumber: "1", .discCount: "2", .trackNumber: "3", .trackCount: "9",
                    .contentID: "1461490", .genreID: "4401", .account: "test@example.invalid", .purchaseDate: "2026-12-01",
                    .creationDate: "2026-12-17", .releaseDate: "2021-05-04", .copyright: "© 2021 Mango",
                    .encodedBy: "Eugene", .xid: "mango:isrc:TEST", .finderTags: "Films, Watched",
                    .tagline: "A test of everything.", .seasonDescription: "Season two of the test.",
                    .starRating: "4", .advisory: "clean", .definition: "3",
                    .useDVDOrder: "1", .dvdSeason: "5", .dvdEpisode: "7", .episodeID: "205", .customKind: "Documentary",
                ]
                for (k, v) in values { m[extra: k] = v }
            }
            if let r = d.string(forKey: "testRating") {
                m.ratingCountry = RatingTable.homeCountry
                m.rating = RatingTable.match(r, country: m.ratingCountry!, tv: m.kind == .tvShow)?.label
            }
            job.metadata = m
            if let poster = d.string(forKey: "testPoster"), let image = NSImage(contentsOfFile: poster) {
                ArtworkStore.use(image: image, file: URL(fileURLWithPath: poster), for: job)
            }
            store.enqueue([job])
            store.start(manual: false)
            // -testQuitWhile converting|paused: quits in the middle, like choosing Quit from the menu.
            if let moment = d.string(forKey: "testQuitWhile"), !moment.isEmpty {
                for _ in 0..<600 {
                    try? await Task.sleep(for: .milliseconds(100))
                    if case .converting(let p) = job.status, p > 0 { break }
                }
                if moment == "paused" { store.pause() }
                try? await Task.sleep(for: .seconds(2))
                NSApp.terminate(nil)
                return
            }
            for _ in 0..<600 {
                try? await Task.sleep(for: .seconds(1))
                if case .done = job.status { break }
                if case .failed = job.status { break }
            }
            let result: String
            switch job.status {
            case .done(let url): result = "done " + url.path
            case .failed(let msg): result = "failed " + msg
            default: result = "timeout"
            }
            let subtitles = job.subtitles.map { "\n\($0.sourceLabel) \($0.language) include=\($0.include) forced=\($0.isForced)" }.joined()
            try? (result + subtitles + "\n" + job.notes.joined(separator: "\n")).write(toFile: path + ".result", atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }

    /// -snapshotGuide YES: the pictures for the user guide, at a normal window size.
    @MainActor
    static func snapshotGuide(store: QueueStore, dir: URL) async {
        let d = UserDefaults.standard
        try? await Task.sleep(for: .seconds(d.double(forKey: "guideWait") > 0 ? d.double(forKey: "guideWait") : 12))
        guard let main = NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }) else { return }
        main.setContentSize(NSSize(width: 1280, height: 780))
        main.center()
        NSApp.activate(ignoringOtherApps: true)
        main.makeKeyAndOrderFront(nil)
        let list = store.orderedJobs
        guard let first = list.first else { return }
        func shot(_ name: String, tab: InspectorTab? = nil) async {
            if let tab { d.set(tab.rawValue, forKey: "inspectorTab") }
            try? await Task.sleep(for: .seconds(2.5))
            snap(dir.appendingPathComponent(name), window: main)
        }
        store.select([first.id]); store.selection = first.id
        await shot("guide-1-library.png", tab: .metadata)
        await shot("guide-2-output.png", tab: .output)
        await shot("guide-3-people.png", tab: .people)
        await shot("guide-4-tracks.png", tab: .tracks)
        if list.count >= 4 {
            list[0].status = .converting(0.63); list[0].speed = "4.2× · 6 min left"
            list[1].status = .tagging
            list[2].status = .copying(0.41); list[2].speed = "86 MB/s · 1 min left"; list[2].copyTarget = "Films"
            list[3].status = .ready
        }
        store.select([list[2].id]); store.selection = list[2].id
        await shot("guide-6-progress.png", tab: .output)
        store.selectMode = true
        store.select(Set(list.prefix(3).map(\.id)))
        await shot("guide-5-select.png", tab: .metadata)
        store.selectMode = false
        for (tab, name) in [("Output", "guide-7-settings-output.png"), ("General", "guide-8-settings-general.png")] {
            d.set(tab, forKey: "settingsTab")
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView().environment(store)))
            w.title = "Settings"
            w.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(2))
            snap(dir.appendingPathComponent(name), window: w)
            w.close()
        }
    }

    /// -snapshotAll YES: every details panel (tall window), every Settings tab, and the sheets, for checking text.
    @MainActor
    static func snapshotAll(store: QueueStore, dir: URL) async {
        let d = UserDefaults.standard
        let tall = d.double(forKey: "snapshotHeight") > 0 ? d.double(forKey: "snapshotHeight") : 2000
        let width = d.double(forKey: "snapshotWidth") > 0 ? d.double(forKey: "snapshotWidth") : 1280
        if let main = NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }) {
            main.setFrame(NSRect(x: 0, y: 0, width: width, height: tall), display: true)
            try? await Task.sleep(for: .seconds(1))
            for tab in InspectorTab.allCases {
                d.set(tab.rawValue, forKey: "inspectorTab")
                try? await Task.sleep(for: .seconds(1.5))
                snap(dir.appendingPathComponent("panel-\(tab.rawValue).png"), window: main)
            }
        }
        for tab in ["General", "Output", "Lookup", "Subtitles", "Watch Folders", "Rules", "Advanced"] {
            d.set(tab, forKey: "settingsTab")
            let host = NSHostingController(rootView: SettingsView().environment(store))
            let w = NSWindow(contentViewController: host)
            w.makeKeyAndOrderFront(nil)
            try? await Task.sleep(for: .seconds(1.5))
            snap(dir.appendingPathComponent("settings-\(tab).png"), window: w)
            w.close()
        }
        if let job = store.selectedJob {
            let sheets: [(String, AnyView)] = [
                ("sheet-alltags", AnyView(AllTagsSheet(job: job).environment(store))),
                ("sheet-preset", AnyView(PresetEditor(preset: UserPreset(name: "My preset", profile: ConversionPreset.smart.profile)) { _ in })),
                ("sheet-kind", AnyView(CustomKindEditor(metadata: .constant(job.metadata)))),
            ]
            for (name, view) in sheets {
                let w = NSWindow(contentViewController: NSHostingController(rootView: view))
                w.makeKeyAndOrderFront(nil)
                try? await Task.sleep(for: .seconds(1.5))
                snap(dir.appendingPathComponent("\(name).png"), window: w)
                w.close()
            }
        }
    }

    @MainActor
    static func snap(_ url: URL, window: NSWindow? = nil) {
        guard let window = window ?? NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }),
              let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
