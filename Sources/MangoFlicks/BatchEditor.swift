import SwiftUI
import UniformTypeIdentifiers

// Editing several selected videos at once, like Get Info for many items in Finder or Music. A field that is the same
// for every selected video shows its value; one that differs shows "Mixed" and is left alone unless it is changed.
// Each change is registered with the window's undo manager, so ⌘Z takes it back for all the videos together.

extension QueueStore {
    /// The selected videos, in queue order.
    var selectedJobs: [ConversionJob] { orderedJobs.filter { selectedIDs.contains($0.id) } }
    var isMultiSelection: Bool { selectedIDs.count > 1 }
}

/// Reads and writes one property across several videos, with undo.
@MainActor
struct Batch {
    let jobs: [ConversionJob]
    let undo: UndoManager?

    /// The shared value, or nil when the videos differ.
    func value<T: Equatable>(_ kp: KeyPath<ConversionJob, T>) -> T? {
        guard let first = jobs.first?[keyPath: kp] else { return nil }
        return jobs.allSatisfy({ $0[keyPath: kp] == first }) ? first : nil
    }

    func isMixed<T: Equatable>(_ kp: KeyPath<ConversionJob, T>) -> Bool { jobs.count > 1 && value(kp) == nil }

    func set<T>(_ kp: ReferenceWritableKeyPath<ConversionJob, T>, _ new: T) {
        for job in jobs { setOne(job, kp, new) }
    }

    func setOne<T>(_ job: ConversionJob, _ kp: ReferenceWritableKeyPath<ConversionJob, T>, _ new: T) {
        let old = job[keyPath: kp]
        job[keyPath: kp] = new
        register(job, kp, old)
    }

    /// Changes a property of each video with a function of that video (arrays of tracks, chapters).
    func update<T>(_ kp: ReferenceWritableKeyPath<ConversionJob, T>, _ change: (ConversionJob, inout T) -> Void) {
        for job in jobs {
            let old = job[keyPath: kp]
            var value = old
            change(job, &value)
            job[keyPath: kp] = value
            register(job, kp, old)
        }
    }

    private func register<T>(_ job: ConversionJob, _ kp: ReferenceWritableKeyPath<ConversionJob, T>, _ old: T) {
        guard let undo else { return }
        let restore = UndoBox(job: job, kp: kp, old: old)
        undo.registerUndo(withTarget: job) { _ in MainActor.assumeIsolated { restore.apply() } }
        undo.setActionName(jobs.count > 1 ? "Edit \(jobs.count) Videos" : "Edit Video")
    }

    func text(_ kp: ReferenceWritableKeyPath<ConversionJob, String>) -> Binding<String> {
        Binding(get: { value(kp) ?? "" }, set: { set(kp, $0) })
    }

    func placeholder(_ kp: KeyPath<ConversionJob, String>, _ normal: String) -> String {
        isMixed(kp) ? "Mixed" : normal
    }
}

private final class UndoBox<T>: @unchecked Sendable {
    let job: ConversionJob
    let kp: ReferenceWritableKeyPath<ConversionJob, T>
    let old: T
    init(job: ConversionJob, kp: ReferenceWritableKeyPath<ConversionJob, T>, old: T) {
        self.job = job; self.kp = kp; self.old = old
    }
    @MainActor func apply() { job[keyPath: kp] = old }
}

/// A number typed as text (season, episode). Empty while typing is allowed; it then leaves the value alone.
struct IntField: View {
    let placeholder: String
    let value: Int?
    let set: (Int) -> Void
    @State private var text = ""

    var body: some View {
        TextField(placeholder, text: $text)
            .monospacedDigit()
            .onAppear { text = value.map(String.init) ?? "" }
            .onChange(of: value) { _, new in
                if Int(text) != new { text = new.map(String.init) ?? "" }
            }
            .onChange(of: text) { _, t in
                let digits = String(t.filter(\.isNumber).prefix(5))
                if digits != t { text = digits; return }
                if let n = Int(digits), n != value { set(n) }
            }
    }
}

/// A picker that also shows "Mixed" while the selected videos differ.
struct MixedPicker<T: Hashable>: View {
    let title: String
    let options: [(label: String, value: T)]
    let current: T??
    let set: (T) -> Void

    init(_ title: String, options: [(label: String, value: T)], current: T??, set: @escaping (T) -> Void) {
        self.title = title; self.options = options; self.current = current; self.set = set
    }

    var body: some View {
        Picker(title, selection: Binding<Int>(
            get: {
                guard case .some(let v) = current, let v, let i = options.firstIndex(where: { $0.value == v }) else { return -1 }
                return i
            },
            set: { i in if options.indices.contains(i) { set(options[i].value) } }
        )) {
            if case .some(.none) = current { Text("Mixed").tag(-1) }
            ForEach(Array(options.enumerated()), id: \.offset) { i, o in Text(o.label).tag(i) }
        }
        .labelsHidden()
    }
}

extension Batch {
    /// A checkbox or switch over a Boolean of every video; shows the mixed state when they differ.
    func toggle(_ title: String, _ kp: ReferenceWritableKeyPath<ConversionJob, Bool>) -> some View {
        Toggle(title, sources: jobs.map { job in
            Binding(get: { job[keyPath: kp] }, set: { setOne(job, kp, $0) })
        }, isOn: \.self)
    }
}

/// "Editing 5 videos" above the drawer contents.
struct BatchHeader: View {
    let count: Int
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "square.stack.3d.up.fill").foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 1) {
                Text("Editing \(count) videos").font(.headline)
                Text("Changes apply to all of them. Fields marked Mixed are left as they are.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .glassPanel(cornerRadius: 16)
    }
}

// MARK: - Metadata

struct BatchMetadataInspector: View {
    @Environment(QueueStore.self) private var store
    @Environment(\.undoManager) private var undo
    let jobs: [ConversionJob]
    @State private var firstEpisode = 1
    @State private var targeted = false

    private var batch: Batch { Batch(jobs: jobs, undo: undo) }
    private var kinds: Set<MediaKind> { Set(jobs.map(\.metadata.kind)) }

    var body: some View {
        let batch = batch
        GlassSection("Artwork") {
            Group {
                if let url = batch.value(\.metadata.posterURL) {
                    ArtworkView(url: url, kind: jobs[0].metadata.kind)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.stack").font(.largeTitle).foregroundStyle(.secondary)
                        Text("Mixed artwork. Drop an image here to use it for all \(jobs.count).")
                            .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 170)
            .frame(maxWidth: .infinity)
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
                }
            }
            .onDrop(of: [.fileURL, .image], isTargeted: $targeted) { providers in dropArtwork(providers) }
            HStack {
                Button("Choose File…") { chooseArtwork() }
                Spacer()
                Button { batch.set(\.metadata.artworkURL, nil); batch.set(\.metadata.ownArtworkURL, nil) } label: { Image(systemName: "trash") }
                    .help("Remove the artwork from all \(jobs.count)")
            }
            .controlSize(.small)
            .glassButton()
        }

        GlassSection("Match") {
            HStack {
                if !kinds.contains(.homeVideo) {
                    Button {
                        store.matchPickerJob = jobs[0]
                    } label: {
                        Label(kinds == [.tvShow] ? "Find Show…" : "Choose Match…", systemImage: "magnifyingglass")
                    }
                    .keyboardShortcut("f")
                    Button("Look Up Again") { for j in jobs { Task { await store.lookup(j) } } }
                }
            }
            .controlSize(.small)
            .glassButton()
            if kinds == [.tvShow] {
                Text("Picking a show applies it to every selected episode, each by its own season and episode number.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }

        GlassSection("Details") {
            FieldRow("Kind") {
                MixedPicker("Kind", options: MediaKind.allCases.map { ($0.rawValue, $0) },
                            current: .some(batch.value(\.metadata.kind))) { batch.set(\.metadata.kind, $0) }
            }
            if kinds == [.tvShow] || kinds == [.podcast] || kinds == [.education] {
                let label = kinds == [.tvShow] ? "Show" : kinds == [.education] ? "Course" : "Podcast"
                FieldRow(label) { TextField(batch.placeholder(\.metadata.showName, label), text: batch.text(\.metadata.showName)) }
            }
            if kinds == [.tvShow] {
                FieldRow("Season") {
                    IntField(placeholder: batch.isMixed(\.metadata.season) ? "Mixed" : "Season",
                             value: batch.value(\.metadata.season)) { batch.set(\.metadata.season, $0) }
                }
                FieldRow("Episode") {
                    TextField("Mixed", text: .constant("")).disabled(true)
                }
                FieldRow("Number") {
                    HStack {
                        Text("From").font(.callout).foregroundStyle(.secondary)
                        IntField(placeholder: "1", value: firstEpisode) { firstEpisode = $0 }
                            .frame(width: 56)
                        Button("Number Episodes") {
                            for (i, job) in jobs.enumerated() { batch.setOne(job, \.metadata.episode, firstEpisode + i) }
                        }
                        .controlSize(.small)
                        .help("Numbers the selected episodes in queue order, starting from this number")
                    }
                }
                FieldRow("Network") { TextField(batch.placeholder(\.metadata.network, "Network"), text: batch.text(\.metadata.network)) }
            }
            FieldRow("Title") {
                TextField(batch.value(\.metadata.title) ?? "Mixed", text: .constant("")).disabled(true)
            }
            FieldRow("Year") { TextField(batch.placeholder(\.metadata.year, "Year"), text: batch.text(\.metadata.year)) }
            FieldRow("Genre") { TextField(batch.placeholder(\.metadata.genre, "Genre"), text: batch.text(\.metadata.genre)) }
            FieldRow("Comments") { TextField(batch.placeholder(\.metadata.comment, "Optional"), text: batch.text(\.metadata.comment)) }
            Text("Titles, episode numbers and descriptions stay with each video. Select one video to change them.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }

        if kinds.isSubset(of: [.movie, .tvShow]) {
            GlassSection("People") {
                FieldRow("Cast") { TextField(batch.placeholder(\.metadata.cast, "Comma separated"), text: batch.text(\.metadata.cast)) }
                FieldRow("Director") { TextField(batch.placeholder(\.metadata.director, "Director"), text: batch.text(\.metadata.director)) }
            }
        }
    }

    private func useImage(_ image: NSImage, file: URL?) {
        for job in jobs {
            let old = job.metadata
            ArtworkStore.use(image: image, file: file, for: job)
            batch.register(job, old)
        }
    }

    private func dropArtwork(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let image = NSImage(contentsOf: url) else { return }
                Task { @MainActor in useImage(image, file: url) }
            }
            return true
        }
        _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
            guard let image = object as? NSImage else { return }
            Task { @MainActor in useImage(image, file: nil) }
        }
        return true
    }

    private func chooseArtwork() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.message = "Choose an image to use as the artwork for all \(jobs.count) videos"
        if panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) { useImage(image, file: url) }
    }
}

extension Batch {
    /// Registers undo for a metadata change made by other code (artwork).
    func register(_ job: ConversionJob, _ old: VideoMetadata) {
        guard let undo else { return }
        let restore = UndoBox(job: job, kp: \ConversionJob.metadata, old: old)
        undo.registerUndo(withTarget: job) { _ in MainActor.assumeIsolated { restore.apply() } }
        undo.setActionName("Edit \(jobs.count) Videos")
    }
}

// MARK: - Output

struct BatchOutputInspector: View {
    @Environment(\.undoManager) private var undo
    let jobs: [ConversionJob]
    @AppStorage(AppSettings.Key.useHardware) private var useHardware = true
    @AppStorage(AppSettings.Key.remoteTVFolder) private var remoteFolder = ""
    @AppStorage(AppSettings.Key.deinterlace) private var deinterlace = DeinterlaceMode.automatic.rawValue

    var body: some View {
        let batch = Batch(jobs: jobs, undo: undo)
        GlassSection("Processing") {
            MixedPicker("Mode", options: ProcessingMode.allCases.map { ($0.label, $0) },
                        current: .some(batch.value(\.mode))) { batch.set(\.mode, $0) }
        }
        GlassSection("Encoding") {
            FieldRow("Preset") {
                MixedPicker("Preset",
                            options: [("Default: \(AppSettings.preset.label)", ConversionPreset?.none)]
                                + ConversionPreset.allCases.map { ($0.label, Optional($0)) },
                            current: batch.isMixed(\.presetOverride) ? .some(nil) : .some(.some(jobs[0].presetOverride))) {
                    batch.set(\.presetOverride, $0)
                }
            }
            Toggle("Use hardware encoding (faster)", isOn: $useHardware)
        }
        GlassSection("Picture") {
            FieldRow("Deinterlace") {
                MixedPicker("Deinterlace",
                            options: [("Default: \((DeinterlaceMode(rawValue: deinterlace) ?? .automatic).label)", DeinterlaceMode?.none)]
                                + DeinterlaceMode.allCases.map { ($0.label, Optional($0)) },
                            current: batch.isMixed(\.deinterlaceOverride) ? .some(nil) : .some(.some(jobs[0].deinterlaceOverride))) {
                    batch.set(\.deinterlaceOverride, $0)
                }
            }
        }
        GlassSection("Destination") {
            FieldRow("Folder") {
                VStack(alignment: .leading, spacing: 6) {
                    Text(batch.value(\.effectiveDestination)?.path ?? "Mixed")
                        .font(.callout).fixedSize(horizontal: false, vertical: true)
                        .foregroundStyle(batch.value(\.effectiveDestination) == nil ? .secondary : .primary)
                    HStack {
                        Button("Choose…") { chooseFolder(batch) }
                        Button("Use Default") { batch.set(\.destinationOverride, nil) }
                    }
                    .controlSize(.small)
                    .glassButton()
                }
            }
            batch.toggle("Add to the TV app on this Mac", \.addToTV)
            batch.toggle("Add to the TV app on another Mac", \.addToRemoteTV)
                .disabled(remoteFolder.isEmpty)
            batch.toggle("Move original to Trash when done", \.trashOriginal)
        }
    }

    private func chooseFolder(_ batch: Batch) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.message = "Choose where to save all \(jobs.count) videos"
        if panel.runModal() == .OK, let url = panel.url { batch.set(\.destinationOverride, url) }
    }
}

// MARK: - Tracks

struct BatchTracksInspector: View {
    @Environment(\.undoManager) private var undo
    let jobs: [ConversionJob]

    private var audioLanguages: [String] { Array(Set(jobs.flatMap { $0.audio.map(\.language) })).sorted() }
    private var subtitleLanguages: [String] { Array(Set(jobs.flatMap { $0.subtitles.map(\.language) })).sorted() }

    var body: some View {
        let batch = Batch(jobs: jobs, undo: undo)
        GlassSection("Audio") {
            let surroundJobs = jobs.filter { $0.audio.contains { $0.channels > 2 } }
            if surroundJobs.isEmpty {
                Text("None of the selected videos has surround sound.").font(.callout).foregroundStyle(.secondary)
            } else {
                Toggle("Keep 5.1 surround as well as stereo", sources: surroundJobs.map { job in
                    Binding(get: { job.audio.filter { $0.channels > 2 && $0.include }.allSatisfy(\.surround) },
                            set: { on in
                                Batch(jobs: [job], undo: undo).update(\.audio) { _, tracks in
                                    for i in tracks.indices where tracks[i].channels > 2 { tracks[i].surround = on }
                                }
                            })
                }, isOn: \.self)
                Text("\(surroundJobs.count) of \(jobs.count) videos have surround sound.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Menu("Audio Languages") {
                Button("Keep All Languages") {
                    batch.update(\.audio) { _, t in for i in t.indices { t[i].include = true } }
                }
                Divider()
                ForEach(audioLanguages, id: \.self) { lang in
                    Button("Keep Only \(Languages.name(lang))") {
                        batch.update(\.audio) { _, t in
                            guard t.contains(where: { $0.language == lang }) else { return }
                            for i in t.indices { t[i].include = t[i].language == lang }
                        }
                    }
                }
            }
            .fixedSize()
            Text("A video without the chosen language keeps its audio as it is.")
                .font(.caption).foregroundStyle(.secondary)
        }

        GlassSection("Subtitles") {
            Menu("Keep Subtitles") {
                Button("Keep All") { batch.update(\.subtitles) { _, t in for i in t.indices { t[i].include = true } } }
                Button("Leave All Out") {
                    batch.update(\.subtitles) { _, t in for i in t.indices { t[i].include = false; t[i].burnIn = false } }
                }
                Divider()
                ForEach(subtitleLanguages, id: \.self) { lang in
                    Button("Keep Only \(Languages.name(lang))") {
                        batch.update(\.subtitles) { _, t in
                            guard t.contains(where: { $0.language == lang }) else { return }
                            for i in t.indices { t[i].include = t[i].language == lang; if !t[i].include { t[i].burnIn = false } }
                        }
                    }
                }
            }
            .fixedSize()
            Menu("Default Subtitle") {
                Button("No Default") { batch.update(\.subtitles) { _, t in for i in t.indices { t[i].isDefault = false } } }
                ForEach(subtitleLanguages, id: \.self) { lang in
                    Button(Languages.name(lang)) {
                        batch.update(\.subtitles) { _, t in
                            guard let first = t.firstIndex(where: { $0.language == lang && $0.include }) else { return }
                            for i in t.indices { t[i].isDefault = i == first }
                        }
                    }
                }
            }
            .fixedSize()
            Menu("Burn In") {
                Button("Don't Burn In") { batch.update(\.subtitles) { _, t in for i in t.indices { t[i].burnIn = false } } }
                ForEach(subtitleLanguages, id: \.self) { lang in
                    Button(Languages.name(lang)) {
                        batch.update(\.subtitles) { _, t in
                            guard let first = t.firstIndex(where: { $0.language == lang }) else { return }
                            for i in t.indices { t[i].burnIn = i == first }
                            t[first].include = true
                            t[first].ocr = false
                        }
                    }
                }
            }
            .fixedSize()
            let pictureJobs = jobs.filter { $0.subtitles.contains { $0.isImageBased } }
            if !pictureJobs.isEmpty {
                FieldRow("Picture subtitles") {
                    let modes = Set(pictureJobs.flatMap { $0.subtitles.filter(\.isImageBased).map { $0.ocr && $0.canOCR } })
                    MixedPicker("Picture subtitles", options: [("Convert to text (OCR)", true), ("Leave out", false)],
                                current: modes.count == 1 ? .some(modes.first!) : .some(nil)) { ocr in
                        Batch(jobs: pictureJobs, undo: undo).update(\.subtitles) { _, t in
                            for i in t.indices where t[i].isImageBased && !t[i].burnIn { t[i].ocr = ocr && t[i].canOCR }
                        }
                    }
                }
            }
            Text("To add a subtitle file, select just the video it belongs to.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Chapters

struct BatchChaptersInspector: View {
    @Environment(\.undoManager) private var undo
    let jobs: [ConversionJob]

    var body: some View {
        let batch = Batch(jobs: jobs, undo: undo)
        GlassSection("Chapters") {
            let with = jobs.filter { !$0.chapters.isEmpty }.count
            Text("\(with) of \(jobs.count) videos have chapters.").font(.callout)
            ForEach([5, 10, 15], id: \.self) { mins in
                Button("Make a Chapter Every \(mins) Minutes") {
                    batch.update(\.chapters) { job, chapters in
                        let duration = job.probe?.duration ?? 0
                        guard duration > 0 else { return }
                        chapters = stride(from: 0.0, to: duration, by: Double(mins) * 60).enumerated().map {
                            ChapterMark(start: $0.element, title: "Chapter \($0.offset + 1)")
                        }
                    }
                    batch.set(\.chaptersEdited, true)
                }
            }
            Button("Remove All Chapters", role: .destructive) {
                batch.set(\.chapters, [])
                batch.set(\.chaptersEdited, true)
            }
        }
        .controlSize(.small)
    }
}
