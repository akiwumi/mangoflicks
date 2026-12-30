import SwiftUI
import AppKit

// One poster for several videos. Wherever a poster is set (dropped on the grid, chosen from a file or picked in the
// artwork browser), a video that is part of a multiple selection passes it on to the whole selection. ⌘Z takes it back
// for all of them together.

extension QueueStore {
    /// The videos a change made on `job` applies to: the whole selection when it's one of several selected, or just it.
    func targets(for job: ConversionJob) -> [ConversionJob] {
        isMultiSelection && selectedIDs.contains(job.id) ? selectedJobs : [job]
    }

    /// Uses your own image as the poster of every video given.
    func usePoster(_ image: NSImage, file: URL?, for jobs: [ConversionJob], undo: UndoManager?) {
        Batch(jobs: jobs, undo: undo).changePoster { ArtworkStore.use(image: image, file: file, for: jobs) }
        scheduleSave()
    }

    /// Uses a picture from the artwork browser as the poster of every video given.
    func usePoster(_ option: ArtworkOption, for jobs: [ConversionJob], undo: UndoManager?) {
        let url = option.url(size: option.kind.isLandscape ? "w1280" : "w780")
        Batch(jobs: jobs, undo: undo).changePoster {
            for job in jobs {
                if jobs.count > 1 {
                    // Picked by hand for the group, so looking one of them up later must not replace it.
                    job.metadata.ownArtworkURL = url
                } else {
                    job.metadata.artworkURL = url
                    job.metadata.ownArtworkURL = nil
                }
                if option.kind.isLandscape { job.metadata.backdropURL = option.url(size: "w780") }
            }
        }
        scheduleSave()
    }

    /// Asks for an image file and uses it as the poster of every video given.
    func choosePoster(for jobs: [ConversionJob], undo: UndoManager?) {
        guard let first = jobs.first else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = jobs.count > 1 ? "Choose one poster for all \(jobs.count) selected videos" : "Choose a poster for \(first.tileTitle)"
        panel.prompt = jobs.count > 1 ? "Use for All \(jobs.count)" : "Use as Poster"
        if panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) {
            usePoster(image, file: url, for: jobs, undo: undo)
        }
    }

    /// Opens the artwork browser for the selected videos, showing the posters of the first one that has a match.
    func browsePosters(for jobs: [ConversionJob]) {
        artworkBrowserJob = jobs.first { $0.metadata.tmdbID != nil || $0.metadata.tvdbID != nil } ?? jobs.first
    }
}
