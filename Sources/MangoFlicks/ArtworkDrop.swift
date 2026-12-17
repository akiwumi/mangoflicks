import SwiftUI
import UniformTypeIdentifiers
import AppKit

/// Drops onto a video (queue card, list thumbnail or the artwork well):
/// - an image (Finder, a web browser, Photos, Preview) replaces the poster
/// - a subtitle file (.srt, .ass, .ssa, .vtt, .sup) is attached to that video
/// - a video file is added to the queue
struct ArtworkDropModifier: ViewModifier {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob
    var cornerRadius: CGFloat = 12
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                        .background(Color.accentColor.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .overlay(Label("Poster, subtitles or video", systemImage: "square.and.arrow.down")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .glassCapsule())
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .url, .image], isTargeted: $targeted) { providers in
                handle(providers)
            }
    }

    private func handle(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let job = job
        let store = store
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        let ext = url.pathExtension.lowercased()
                        if SubtitleTrack.fileExtensions.contains(ext) {
                            // A subtitle file dropped on a film is attached to it.
                            job.addSubtitleFiles([url])
                            job.notes.removeAll { $0.hasPrefix("Subtitles:") }
                            job.notes.append("Subtitles: added \(url.lastPathComponent).")
                        } else if QueueStore.isVideo(url) {
                            store.add(urls: [url])
                        } else if let image = NSImage(contentsOf: url) {
                            ArtworkStore.use(image: image, file: url, for: job)
                        }
                    }
                }
            } else if provider.canLoadObject(ofClass: NSImage.self) {
                // Image data (Photos, Preview, most browsers).
                handled = true
                _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                    guard let image = object as? NSImage else { return }
                    Task { @MainActor in ArtworkStore.use(image: image, file: nil, for: job) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                // A link to an image on the web: download it now so it can't expire later.
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, !url.isFileURL else { return }
                    Task {
                        guard let (data, _) = try? await URLSession.shared.data(from: url),
                              let image = NSImage(data: data) else { return }
                        await MainActor.run { ArtworkStore.use(image: image, file: nil, for: job) }
                    }
                }
            }
        }
        return handled
    }
}

extension View {
    func artworkDrop(_ job: ConversionJob, cornerRadius: CGFloat = 12) -> some View {
        modifier(ArtworkDropModifier(job: job, cornerRadius: cornerRadius))
    }
}

/// Keeps dropped artwork as JPEG files in Application Support so it survives until the video is converted.
@MainActor
enum ArtworkStore {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangoFlicks/Artwork", isDirectory: true)
    }

    static func use(image: NSImage, file: URL?, for job: ConversionJob) {
        let url: URL
        if let file, ["jpg", "jpeg", "png"].contains(file.pathExtension.lowercased()) {
            url = file
        } else {
            guard let saved = save(image) else { return }
            url = saved
        }
        job.metadata.artworkURL = url
        // Landscape images also become the card picture, so the queue shows the change at once.
        let size = pixelSize(image)
        if size.width > size.height * 1.2 {
            job.metadata.backdropURL = url
        } else if job.metadata.backdropURL != nil, job.metadata.backdropURL?.isFileURL == false {
            // Keep TMDb backdrops for the card; the poster is what gets embedded.
        }
        job.notes.removeAll { $0.hasPrefix("Artwork:") }
        job.notes.append("Artwork: your own image (\(Int(size.width))×\(Int(size.height))).")
    }

    private static func pixelSize(_ image: NSImage) -> CGSize {
        if let rep = image.representations.first, rep.pixelsWide > 0 {
            return CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return image.size
    }

    private static func save(_ image: NSImage) -> URL? {
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9]) else { return nil }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(UUID().uuidString + ".jpg")
        do {
            try jpeg.write(to: url)
            return url
        } catch {
            return nil
        }
    }
}
