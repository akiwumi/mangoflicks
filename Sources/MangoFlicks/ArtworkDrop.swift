import SwiftUI
import UniformTypeIdentifiers
import AppKit

/// Drops onto a video (queue card, list thumbnail or the artwork well):
/// - an image (Finder, a web browser, Photos, Preview) replaces the poster, on every selected video when it's
///   dropped on one of several selected
/// - a subtitle file (.srt, .ass, .ssa, .vtt, .sup) is attached to that video
/// - a video file is added to the queue
struct ArtworkDropModifier: ViewModifier {
    @Environment(QueueStore.self) private var store
    @Environment(\.undoManager) private var undo
    let job: ConversionJob
    var cornerRadius: CGFloat = 12
    /// Queue cards also take other cards dropped on them, to reorder the queue.
    var reorder = false
    @State private var targeted = false
    @State private var reorderTargeted = false

    private var targetCount: Int { store.targets(for: job).count }

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                        .background(Color.accentColor.opacity(0.12),
                                    in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                        .overlay(Label(targetCount > 1 ? "Poster for all \(targetCount) selected" : "Poster, subtitles or video", systemImage: "square.and.arrow.down")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .glassCapsule())
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .leading) {
                if reorderTargeted {
                    // The dragged card goes in front of this one.
                    Capsule().fill(Color.accentColor)
                        .frame(width: 5)
                        .padding(.vertical, 4)
                        .offset(x: -14)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: reorder ? [.fileURL, .url, .image, .plainText] : [.fileURL, .url, .image],
                    delegate: CardDropDelegate(fileTargeted: $targeted, reorderTargeted: $reorderTargeted, reorder: reorder,
                                               files: handle, card: handleCard))
    }

    private func handleCard(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        let job = job
        let store = store
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let text = object as? String, text.hasPrefix(QueueDrag.prefix),
                  let id = UUID(uuidString: String(text.dropFirst(QueueDrag.prefix.count))) else { return }
            Task { @MainActor in store.drop(id, onto: job) }
        }
        return true
    }

    private func handle(_ providers: [NSItemProvider]) -> Bool {
        guard !providers.isEmpty else { return false }
        let job = job
        let store = store
        let undo = undo
        // Decided now, so a slow web download still goes to the videos that were selected at the drop.
        let targets = store.targets(for: job)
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
                            store.usePoster(image, file: url, for: targets, undo: undo)
                        }
                    }
                }
            } else if provider.canLoadObject(ofClass: NSImage.self) {
                // Image data (Photos, Preview, most browsers).
                handled = true
                _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                    guard let image = object as? NSImage else { return }
                    Task { @MainActor in store.usePoster(image, file: nil, for: targets, undo: undo) }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                // A link to an image on the web: download it now so it can't expire later.
                handled = true
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, !url.isFileURL else { return }
                    Task {
                        guard let (data, _) = try? await URLSession.shared.data(from: url),
                              let image = NSImage(data: data) else { return }
                        await MainActor.run { store.usePoster(image, file: nil, for: targets, undo: undo) }
                    }
                }
            }
        }
        return handled
    }
}

extension View {
    func artworkDrop(_ job: ConversionJob, cornerRadius: CGFloat = 12, reorder: Bool = false) -> some View {
        modifier(ArtworkDropModifier(job: job, cornerRadius: cornerRadius, reorder: reorder))
    }
}

/// What a dragged queue card carries: its id behind a prefix, so stray text drops are ignored.
enum QueueDrag {
    static let prefix = "mangoflicks-job:"
}

/// Tells file drops (poster, subtitles, video) apart from a queue card being dragged onto another card.
struct CardDropDelegate: DropDelegate {
    @Binding var fileTargeted: Bool
    @Binding var reorderTargeted: Bool
    let reorder: Bool
    let files: ([NSItemProvider]) -> Bool
    let card: ([NSItemProvider]) -> Bool

    private static let fileTypes: [UTType] = [.fileURL, .url, .image]
    private func isFile(_ info: DropInfo) -> Bool { info.hasItemsConforming(to: Self.fileTypes) }

    func validateDrop(info: DropInfo) -> Bool {
        isFile(info) || (reorder && info.hasItemsConforming(to: [.plainText]))
    }
    func dropEntered(info: DropInfo) {
        if isFile(info) { fileTargeted = true } else if reorder { reorderTargeted = true }
    }
    func dropExited(info: DropInfo) { fileTargeted = false; reorderTargeted = false }
    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: isFile(info) ? .copy : .move)
    }
    func performDrop(info: DropInfo) -> Bool {
        fileTargeted = false; reorderTargeted = false
        if isFile(info) { return files(info.itemProviders(for: Self.fileTypes)) }
        return reorder && card(info.itemProviders(for: [.plainText]))
    }
}

/// Keeps dropped artwork as JPEG files in Application Support so it survives until the video is converted.
@MainActor
enum ArtworkStore {
    static var folder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangoFlicks/Artwork", isDirectory: true)
    }

    static func use(image: NSImage, file: URL?, for job: ConversionJob) { use(image: image, file: file, for: [job]) }

    /// Several videos share one saved copy of the image.
    static func use(image: NSImage, file: URL?, for jobs: [ConversionJob]) {
        let url: URL
        if let file, ["jpg", "jpeg", "png"].contains(file.pathExtension.lowercased()) {
            url = file
        } else {
            guard let saved = save(image) else { return }
            url = saved
        }
        for job in jobs { apply(url, size: pixelSize(image), to: job) }
    }

    private static func apply(_ url: URL, size: CGSize, to job: ConversionJob) {
        job.metadata.ownArtworkURL = url
        // Landscape images also become the card picture, so the queue shows the change at once.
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
