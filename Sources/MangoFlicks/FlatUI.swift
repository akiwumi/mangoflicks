import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Sidebar sections

/// The sidebar: Library (by kind) and Queue (by where each video is in the workflow).
enum FlatSection: String, CaseIterable, Identifiable, Hashable {
    case all, films, shows, toConvert, converting, done
    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: return "All Videos"
        case .films: return "Films"
        case .shows: return "TV Shows"
        case .toConvert: return "To Convert"
        case .converting: return "Converting"
        case .done: return "Done"
        }
    }

    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .films: return "film"
        case .shows: return "tv"
        case .toConvert: return "tray"
        case .converting: return "arrow.triangle.2.circlepath"
        case .done: return "checkmark.circle"
        }
    }

    static let library: [FlatSection] = [.all, .films, .shows]
    static let queue: [FlatSection] = [.toConvert, .converting, .done]
}

extension QueueStore {
    func jobs(in section: FlatSection) -> [ConversionJob] {
        let all = orderedJobs
        switch section {
        case .all: return all
        case .films: return all.filter { $0.metadata.kind == .movie || $0.metadata.kind == .homeVideo }
        case .shows: return all.filter { $0.metadata.kind == .tvShow }
        case .toConvert: return all.filter { $0.status == .ready && !$0.queued || $0.status == .probing }
        case .converting: return all.filter { $0.status.isActive || ($0.queued && $0.status == .ready) }
        case .done: return all.filter { $0.isFinished }
        }
    }
}

// MARK: - Status line

extension ConversionJob {
    /// The one line under a poster: what state the video is in, and its colour.
    func flatStatus(position: Int?) -> (text: String, color: Color) {
        switch status {
        case .probing: return ("Reading…", Theme.inkMuted)
        case .ready where isLookingUp: return ("Looking up…", Theme.inkMuted)
        case .ready where needsReview: return ("Check the match", Theme.mangoText)
        case .ready:
            if let position { return ("Waiting · #\(position)", Theme.inkMuted) }
            if metadata.ownArtworkURL != nil { return ("Ready · your poster", Theme.success) }
            if metadata.posterURL == nil { return ("Needs a poster", Theme.mangoText) }
            return ("Ready", Theme.inkMuted)
        case .readingSubtitles(let p): return ("Reading subtitles · \(Int(p * 100))%", Theme.mangoText)
        case .converting(let p): return ("Converting · \(Int(p * 100))%", Theme.mangoText)
        case .tagging: return ("Tagging and checking…", Theme.mangoText)
        case .copying(let p): return ("Saving · \(Int(p * 100))%", Theme.mangoText)
        case .importing: return ("Adding to the TV app…", Theme.mangoText)
        case .done where subtitleProblem != nil: return ("Check the subtitles", Theme.mangoText)
        case .done: return ("Done", Theme.success)
        case .failed: return ("Failed", .red)
        case .cancelled: return ("Cancelled", Theme.inkMuted)
        }
    }
}

// MARK: - Poster

/// Loads poster images once and remembers them, so the frame can follow each image's own shape.
@MainActor @Observable
final class PosterCache {
    static let shared = PosterCache()
    private(set) var images: [URL: NSImage] = [:]
    private var loading: Set<URL> = []

    func image(for url: URL) -> NSImage? {
        if let image = images[url] { return image }
        load(url)
        return nil
    }

    private func load(_ url: URL) {
        guard !loading.contains(url) else { return }
        loading.insert(url)
        Task {
            let data: Data?
            if url.isFileURL {
                data = try? Data(contentsOf: url)
            } else {
                data = try? await URLSession.shared.data(from: url).0
            }
            if let data, let image = NSImage(data: data) { images[url] = image }
            loading.remove(url)
        }
    }

    /// Pixel shape of an image, from its bitmap when it has one.
    static func isLandscape(_ image: NSImage) -> Bool {
        var size = image.size
        if let rep = image.representations.first, rep.pixelsWide > 0 {
            size = CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        }
        return size.width > size.height * 1.1
    }
}

/// A poster in its own shape: 2:3 for a portrait poster, 16:9 for landscape art,
/// or a 2:3 "No poster" placeholder.
struct PosterImage: View {
    let job: ConversionJob
    var cornerRadius: CGFloat = 8

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let url = job.metadata.posterURL
        let image = url.flatMap { PosterCache.shared.image(for: $0) }
        let landscape = image.map(PosterCache.isLandscape) ?? false
        Color.clear
            .aspectRatio(landscape ? 16 / 9 : 2 / 3, contentMode: .fit)
            .overlay {
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else if url != nil {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Theme.well)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "photo").font(.system(size: 24, weight: .light))
                        Text("No poster").font(.caption)
                    }
                    .foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.well)
                    .overlay(shape.strokeBorder(Theme.separator, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
            }
            .clipShape(shape)
            .animation(.easeOut(duration: 0.2), value: landscape)
    }
}

extension ConversionJob {
    /// True once the poster in use has loaded and is wider than tall.
    @MainActor var posterIsLandscape: Bool {
        guard let url = metadata.posterURL, let image = PosterCache.shared.image(for: url) else { return false }
        return PosterCache.isLandscape(image)
    }
}

/// A poster in the grid, with its title and status. Drop an image on it to use it as the poster.
struct PosterTile: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob

    var body: some View {
        let selected = store.selectedIDs.contains(job.id)
        let status = job.flatStatus(position: store.queuePosition(of: job))
        VStack(alignment: .leading, spacing: 7) {
            PosterImage(job: job)
                .overlay(alignment: .bottom) {
                    if job.status.isActive {
                        Group {
                            if let p = job.status.progress {
                                ProgressView(value: p)
                            } else {
                                ProgressView()
                            }
                        }
                        .progressViewStyle(.linear).tint(Theme.mango).padding(8)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if store.selectMode {
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 22, weight: .medium))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(selected ? Color.white : Color.white, selected ? Theme.mango : Color.black.opacity(0.35))
                            .shadow(radius: 2)
                            .padding(8)
                    }
                }
                .padding(3)
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(selected ? Theme.mango : .clear, lineWidth: 3)
                }
                .artworkDrop(job, cornerRadius: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(job.tileTitle)
                    .font(.system(size: 13, weight: .medium))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(job.tileTitle)
                Text(status.text)
                    .font(.system(size: 12))
                    .foregroundStyle(status.color)
                    .lineLimit(1)
                if let next = job.nextStep {
                    Text(next)
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 3)
        }
        .contentShape(Rectangle())
        .onTapGesture { store.click(job, modifiers: NSEvent.modifierFlags) }
        .contextMenu { JobContextMenu(job: job) }
        .help(job.sourceURL.lastPathComponent)
    }
}

// MARK: - Grid

/// Poster sizes for the grid, smallest to largest, in points of width.
enum PosterSize {
    static let key = "posterSize"
    static let range: ClosedRange<Double> = 90...340
    static let standard: Double = 150
    static func bigger(_ v: Double) -> Double { min(range.upperBound, v * 1.2) }
    static func smaller(_ v: Double) -> Double { max(range.lowerBound, v / 1.2) }
}

struct PosterGrid: View {
    @Environment(QueueStore.self) private var store
    @AppStorage(PosterSize.key) private var size = PosterSize.standard
    let section: FlatSection
    let search: String

    private var jobs: [ConversionJob] {
        let list = store.jobs(in: section)
        let q = search.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return list }
        return list.filter {
            $0.tileTitle.localizedCaseInsensitiveContains(q)
                || $0.metadata.showName.localizedCaseInsensitiveContains(q)
                || $0.sourceURL.lastPathComponent.localizedCaseInsensitiveContains(q)
        }
    }

    var body: some View {
        let jobs = jobs
        if jobs.isEmpty {
            EmptySection(section: section, searching: !search.isEmpty)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: size, maximum: size * 1.25), spacing: size < 120 ? 12 : 18, alignment: .top)],
                          alignment: .leading, spacing: 22) {
                    ForEach(jobs) { job in
                        PosterTile(job: job)
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
            }
            .background(Theme.ground)
            .onTapGesture { store.select([]) }
            .onDeleteCommand { store.removeSelected() }
            .onExitCommand { store.selectMode = false }
            .onChange(of: jobs.map(\.id), initial: true) { _, ids in store.visibleIDs = ids }
            .safeAreaInset(edge: .bottom) {
                if store.selectMode { SelectionBar() }
            }
        }
    }
}

/// What a section shows when it has nothing in it.
struct EmptySection: View {
    @Environment(QueueStore.self) private var store
    let section: FlatSection
    let searching: Bool

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: searching ? "magnifyingglass" : "film.stack")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Theme.inkMuted)
            Text(title).font(.title3.weight(.semibold))
            Text(detail)
                .font(.callout)
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            if !searching && (section == .all || section == .toConvert || section == .films || section == .shows) {
                HStack(spacing: 10) {
                    Button("Choose Videos…") { store.showImporter = true }
                        .buttonStyle(.borderedProminent)
                    Button("Watch a Folder…") { WatchFolderPicker.choose(store) }
                }
                .controlSize(.large)
                .padding(.top, 4)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.ground)
    }

    private var title: String {
        if searching { return "No Results" }
        switch section {
        case .converting: return "Nothing Is Converting"
        case .done: return "Nothing Has Finished Yet"
        default: return "Drop Videos Here"
        }
    }

    private var detail: String {
        if searching { return "No video matches your search." }
        switch section {
        case .converting: return "Select videos and press Convert, or press Start to convert everything that's ready."
        case .done: return "Converted videos show up here, ready in the TV app."
        default: return "MKV, AVI, MP4, MOV and more. MangoFlicks reads the title, season and episode, and finds the poster."
        }
    }
}

// MARK: - Originals

/// The switch at the bottom of the sidebar: every original goes to the Trash as soon as its video is done.
struct TrashOriginalsToggle: View {
    @Environment(QueueStore.self) private var store
    @AppStorage(AppSettings.Key.afterConversion) private var afterConversion = AfterConversion.keep.rawValue

    var body: some View {
        Toggle(isOn: Binding(get: { afterConversion == AfterConversion.trash.rawValue },
                             set: { store.setAfterConversion($0 ? .trash : .keep) })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Trash originals when done").font(.system(size: 12, weight: .semibold))
                Text("Each file, once its new version is checked")
                    .font(.system(size: 11)).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .help("Applies to every video in the list and to new ones. MangoFlicks never empties the Trash, so you can put originals back.")
    }
}

// MARK: - Activity

/// The small box at the bottom of the sidebar: what's converting now and how many are waiting.
struct ActivityBox: View {
    @Environment(QueueStore.self) private var store

    var body: some View {
        if store.isRunning || !store.queuedJobs.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(store.isPaused ? "Paused" : (store.currentJob?.stepName ?? "Waiting"))
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    if let job = store.currentJob, let p = job.status.progress {
                        Text("\(Int(p * 100))%").font(.system(size: 12)).foregroundStyle(Theme.inkMuted).monospacedDigit()
                    }
                }
                if let job = store.currentJob {
                    Text(job.tileTitle).font(.system(size: 12)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                    Group {
                        if let p = job.status.progress { ProgressView(value: p) } else { ProgressView() }
                    }
                    .progressViewStyle(.linear).tint(Theme.mango)
                    if !job.speed.isEmpty, job.status.progress != nil {
                        Text(job.speed).font(.system(size: 11)).foregroundStyle(Theme.inkMuted).monospacedDigit()
                    }
                    if let next = job.nextStep {
                        Text(next).font(.system(size: 11)).foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                let waiting = store.queuedJobs.count
                Text(waiting > 0 ? "\(waiting) waiting. Drop more films any time." : "Drop more films any time. They join the queue.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if store.isRunning {
                    HStack(spacing: 8) {
                        Button(store.isPaused ? "Resume" : "Pause") { store.togglePause() }
                        Button("Stop") { store.stop() }
                    }
                    .controlSize(.small)
                }
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.raisedTop))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.separator))
            .padding(10)
        }
    }
}

// MARK: - Inspector

/// The details column on the right: the poster first, then the video's settings and Convert.
struct FlatInspector: View {
    @Environment(QueueStore.self) private var store
    @AppStorage("inspectorTab") private var tabRaw = InspectorTab.metadata.rawValue

    var body: some View {
        VStack(spacing: 0) {
            if store.isMultiSelection || store.selectedJob != nil {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        InspectorTabStrip(selection: $tabRaw)
                        if let job = store.selectedJob, !store.isMultiSelection, currentTab == .metadata {
                            PosterEditor(job: job)
                            Divider()
                        }
                        content
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 18)
                    // The column sits under the window toolbar; its own inset came out twice as tall.
                    .padding(.top, 70)
                    .id(store.selection)
                }
                .ignoresSafeArea(.container, edges: .top)
                .environment(\.flatSections, true)
                .textFieldStyle(.roundedBorder)

                if let job = store.selectedJob, !store.isMultiSelection {
                    Divider()
                    convertBar(job).padding(.horizontal, 22).padding(.vertical, 16)
                }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "sidebar.right").font(.system(size: 28, weight: .light)).foregroundStyle(Theme.inkMuted)
                    Text("Select a video to see its details and poster.")
                        .font(.callout).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                }
                .padding(30)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var currentTab: InspectorTab { InspectorTab(rawValue: tabRaw) ?? .metadata }

    @ViewBuilder private var content: some View {
        let tab = currentTab
        if store.isMultiSelection {
            let jobs = store.selectedJobs
            BatchHeader(count: jobs.count)
            switch tab {
            case .metadata: BatchMetadataInspector(jobs: jobs)
            case .people:
                Text("Select one video to edit its cast and crew.")
                    .font(.callout).foregroundStyle(.secondary)
            case .output: BatchOutputInspector(jobs: jobs)
            case .tracks: BatchTracksInspector(jobs: jobs)
            case .chapters: BatchChaptersInspector(jobs: jobs)
            }
        } else if let job = store.selectedJob {
            switch tab {
            case .metadata: MetadataInspector(job: job, showArtwork: false, part: .info)
            case .people: MetadataInspector(job: job, showArtwork: false, part: .people)
            case .output: OutputInspector(job: job)
            case .tracks: TracksInspector(job: job)
            case .chapters: ChaptersInspector(job: job)
            }
        }
    }

    @ViewBuilder private func convertBar(_ job: ConversionJob) -> some View {
        switch job.status {
        case .ready, .probing:
            Button {
                if !job.queued { store.enqueue([job]) }
                job.needsReview = false
                store.start(manual: false)
            } label: {
                Text(job.queued ? (store.isRunning ? "In the Queue" : "Start Converting") : "Convert This Video")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(job.queued && store.isRunning)
        case .done, .failed, .cancelled:
            Button {
                store.retry(job); store.enqueue([job]); store.start(manual: false)
            } label: { Text("Convert Again").frame(maxWidth: .infinity) }
                .controlSize(.large)
        default:
            Button { store.cancel(job) } label: { Text("Cancel This Video").frame(maxWidth: .infinity) }
                .controlSize(.large)
        }
    }
}

/// The five panels of the details column, as icons with a caption, like the inspector tabs in Xcode and Pages.
struct InspectorTabStrip: View {
    @Binding var selection: String

    var body: some View {
        HStack(spacing: 2) {
            ForEach(InspectorTab.allCases) { tab in
                let on = tab.rawValue == selection
                Button { selection = tab.rawValue } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.symbol).font(.system(size: 15))
                            .symbolVariant(on ? .fill : .none)
                            .frame(height: 18)
                        Text(tab.label).font(.system(size: 10)).lineLimit(1).fixedSize()
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .foregroundStyle(on ? Color.accentColor : Theme.inkMuted)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? Color.accentColor.opacity(0.12) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(tab.help)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// The poster at the top of the inspector. Drop an image on it, or choose one; it's used at once.
struct PosterEditor: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob
    @State private var targeted = false

    var body: some View {
        let wide = job.posterIsLandscape
        let layout = wide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        layout {
            PosterImage(job: job, cornerRadius: 6)
                .frame(width: wide ? nil : 110)
                .frame(maxWidth: wide ? .infinity : nil)
                .overlay {
                    if targeted {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Theme.mango, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    }
                }
                .onDrop(of: [.fileURL, .image], isTargeted: $targeted) { providers in
                    PosterDrop.load(providers) { image, file in ArtworkStore.use(image: image, file: file, for: job) }
                }
                .help("Drop a JPG or PNG here to use it as the poster")

            VStack(alignment: .leading, spacing: 8) {
                // Beside a portrait poster the column is narrow, so the buttons stack.
                (wide ? AnyLayout(HStackLayout(spacing: 8)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 8))) {
                    Button { choose() } label: { Text("Choose Image…").frame(maxWidth: .infinity) }
                    Button { store.artworkBrowserJob = job } label: { Text("Find Posters…").frame(maxWidth: .infinity) }
                        .help("Alternate posters, portrait and landscape, from TMDb and TheTVDB, or a web image search")
                }
                .controlSize(.regular)
                if job.metadata.ownArtworkURL != nil {
                    Label("Your poster is applied", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(Theme.success)
                    if job.metadata.artworkURL != nil {
                        Button("Use the Original") { job.metadata.ownArtworkURL = nil }
                            .buttonStyle(.link)
                            .font(.system(size: 12))
                    }
                } else if job.metadata.posterURL == nil {
                    Text("No poster yet. Drop an image on the left or choose one.")
                        .font(.system(size: 11))
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.jpeg, .png, .heic, .tiff, .webP]
        panel.message = "Choose a poster for \(job.tileTitle)"
        panel.prompt = "Use as Poster"
        if panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) {
            ArtworkStore.use(image: image, file: url, for: job)
        }
    }
}

/// Loads a dropped image file, or raw image data, on the main actor.
enum PosterDrop {
    static func load(_ providers: [NSItemProvider], use: @escaping @MainActor (NSImage, URL?) -> Void) -> Bool {
        guard let provider = providers.first else { return false }
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url, let image = NSImage(contentsOf: url) else { return }
                Task { @MainActor in use(image, url) }
            }
            return true
        }
        if provider.canLoadObject(ofClass: NSImage.self) {
            _ = provider.loadObject(ofClass: NSImage.self) { object, _ in
                guard let image = object as? NSImage else { return }
                Task { @MainActor in use(image, nil) }
            }
            return true
        }
        return false
    }
}


// MARK: - Steps after converting

extension ConversionJob {
    /// The folder or drive the finished file is saved to, for "Saving to …".
    var saveName: String {
        copyTarget.isEmpty ? effectiveFolder.lastPathComponent : copyTarget
    }

    /// The step the video is on, in words.
    var stepName: String? {
        switch status {
        case .readingSubtitles: return "Reading subtitles"
        case .converting: return "Converting"
        case .tagging: return "Tagging and checking"
        case .copying: return "Saving to \(saveName)"
        case .importing: return "Adding to the TV app"
        default: return nil
        }
    }

    /// What happens after the current step, so nobody wonders what's going on.
    var nextStep: String? {
        let tv = addToTV || addToRemoteTV
        switch status {
        case .readingSubtitles: return "Next: converting"
        case .converting: return "Next: tagging and checking the file"
        case .tagging: return "Next: saving to \(saveName)"
        case .copying: return tv ? "Next: adding to the TV app" : "Next: done"
        case .importing: return "Next: done"
        default: return nil
        }
    }
}

// MARK: - Select mode

/// The bar under the grid in select mode: what's picked, and what to do with it.
struct SelectionBar: View {
    @Environment(QueueStore.self) private var store
    @Environment(\.undoManager) private var undo
    @AppStorage("showInspector") private var showInspector = true

    private var picked: [ConversionJob] { store.orderedJobs.filter { store.selectedIDs.contains($0.id) } }

    var body: some View {
        let picked = picked
        let count = picked.count
        VStack(alignment: .leading, spacing: 8) {
            Text(count == 0 ? "Click films to select them" : "\(count) selected")
                .font(.system(size: 13, weight: .semibold))
            FlowRow(spacing: 8) {
                Button("Select All") { store.selectAll() }.fixedSize()
                Button("Select None") { store.select([]) }.disabled(count == 0).fixedSize()
                Button("Look Up") {
                    for job in picked where !job.status.isActive { Task { await store.lookup(job) } }
                }
                .disabled(count == 0).fixedSize()
                .help("Look up details for the selected films")
                Menu("Set Poster") {
                    Button("Choose Image…") { store.choosePoster(for: picked, undo: undo) }
                    Button("Find Posters…") { store.browsePosters(for: picked) }
                }
                .disabled(count == 0).fixedSize()
                .help("Put one poster on all the selected films. You can also drop an image on any of them.")
                Button("Edit Together") { showInspector = true }
                    .disabled(count == 0).fixedSize()
                    .help("Open the details panel to change the selected films together: preset, destination, kind, genre and more")
                Button("Convert") {
                    store.enqueue(picked)
                    store.start(manual: false)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!picked.contains { $0.status == .ready }).fixedSize()
                .help("Convert the selected films")
                Button("Done") { store.selectMode = false }
                    .keyboardShortcut(.cancelAction).fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .controlSize(.regular)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

// MARK: - ⌘A

/// ⌘A selects every film in the grid when no text field is being edited.
enum SelectAllKey {
    private static var monitor: Any?

    @MainActor static func install(_ store: QueueStore) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "a",
                  let window = NSApp.keyWindow,
                  window.identifier?.rawValue.hasPrefix("main") == true,
                  !(window.firstResponder is NSText) else { return event }
            store.selectAll()
            return nil
        }
    }
}
