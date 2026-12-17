import SwiftUI
import AppKit

/// Launch-argument hooks used only to check the interface in a test copy:
///   -snapshotTo <folder>   saves PNGs of the main window and quits
///   -testPoster <image>    applies the image as the first video's own poster before the snapshots
enum TestHooks {
    @MainActor
    static func run(store: QueueStore) {
        let d = UserDefaults.standard
        if let path = d.string(forKey: "testConvert"), !path.isEmpty {
            convert(path, store: store)
            return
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

    /// -testConvert <video> [-testTV YES] [-testPoster <image>]: adds the video, tags it with sample
    /// details, converts it, writes the result to <video>.result and quits.
    @MainActor
    static func convert(_ path: String, store: QueueStore) {
        let d = UserDefaults.standard
        Task { @MainActor in
            store.add(urls: [URL(fileURLWithPath: path)])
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
            job.metadata = m
            if let poster = d.string(forKey: "testPoster"), let image = NSImage(contentsOfFile: poster) {
                ArtworkStore.use(image: image, file: URL(fileURLWithPath: poster), for: job)
            }
            store.enqueue([job])
            store.start(manual: false)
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
            try? result.write(toFile: path + ".result", atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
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
