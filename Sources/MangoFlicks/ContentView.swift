import SwiftUI
import UniformTypeIdentifiers

/// The tool drawers on the right, opened from the toolbar like the Format and Document drawers in Pages.
enum InspectorTab: String, CaseIterable, Identifiable {
    // The raw value "metadata" is kept for Info so the saved choice carries over.
    case output, metadata, people, tracks, chapters
    var id: String { rawValue }
    var label: String {
        switch self {
        case .output: return "Output"
        case .metadata: return "Info"
        case .people: return "People"
        case .tracks: return "Tracks"
        case .chapters: return "Chapters"
        }
    }
    var symbol: String {
        switch self {
        case .output: return "tray.and.arrow.down"
        case .metadata: return "info.circle"
        case .people: return "person.2"
        case .tracks: return "list.bullet.rectangle"
        case .chapters: return "bookmark"
        }
    }
    var help: String {
        switch self {
        case .output: return "Preset, destination, file name and what happens after converting"
        case .metadata: return "Poster, title, dates, ratings and description"
        case .people: return "Cast, crew and studio"
        case .tracks: return "Audio and subtitle tracks"
        case .chapters: return "Chapter markers"
        }
    }
}

struct ContentView: View {
    @Environment(QueueStore.self) private var store
    @Environment(\.undoManager) private var undo
    @AppStorage(AppSettings.Key.appearance) private var appearance = AppAppearance.system.rawValue
    @AppStorage("flatSection") private var sectionRaw = FlatSection.toConvert.rawValue
    @AppStorage("showInspector") private var showInspector = true
    @State private var ffmpegFound = FFmpegLocator.isAvailable
    @State private var isTargeted = false
    @State private var search = ""
    @AppStorage(PosterSize.key) private var posterSize = PosterSize.standard

    static var importTypes: [UTType] {
        var types: [UTType] = [.movie, .video, .audiovisualContent, .mpeg4Movie, .quickTimeMovie, .avi]
        for ext in QueueStore.videoExtensions {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        return types
    }

    private var section: FlatSection { FlatSection(rawValue: sectionRaw) ?? .toConvert }

    private var sectionBinding: Binding<FlatSection?> {
        Binding(get: { section }, set: { if let s = $0 { sectionRaw = s.rawValue } })
    }

    private var subtitle: String {
        let n = store.jobs(in: section).count
        var parts = ["\(n) video\(n == 1 ? "" : "s")"]
        if store.isRunning, let job = store.currentJob {
            parts.append("converting \(job.tileTitle)")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            VStack(spacing: 0) {
                List(selection: sectionBinding) {
                    Section("Library") {
                        ForEach(FlatSection.library) { row($0) }
                    }
                    Section("Queue") {
                        ForEach(FlatSection.queue) { row($0) }
                    }
                }
                .listStyle(.sidebar)
                ActivityBox()
                TrashOriginalsToggle()
            }
            // Without a zero minimum, the wrapping texts below the list push the whole window's content up.
            .frame(minHeight: 0, maxHeight: .infinity)
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 280)
        } detail: {
            VStack(spacing: 0) {
                PosterGrid(section: section, search: search)
                    .overlay {
                        if isTargeted {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .strokeBorder(Theme.mango, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                                .padding(8)
                                .allowsHitTesting(false)
                        }
                    }
                    .dropDestination(for: URL.self) { urls, _ in
                        let videos = urls.filter { QueueStore.videoExtensions.contains($0.pathExtension.lowercased()) || $0.hasDirectoryPath }
                        guard !videos.isEmpty else { return false }
                        store.add(urls: videos)
                        return true
                    } isTargeted: { isTargeted = $0 }
                if !ffmpegFound { MissingToolsBanner(found: $ffmpegFound).padding(12) }
            }
            .navigationTitle(section.label)
            .navigationSubtitle(subtitle)
            .searchable(text: $search, placement: .toolbar, prompt: "Search")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    HStack(spacing: 6) {
                        Image(systemName: "square.grid.3x3").font(.system(size: 10)).foregroundStyle(Theme.inkMuted)
                        Slider(value: $posterSize, in: PosterSize.range)
                            .frame(width: 110)
                            .controlSize(.small)
                        Image(systemName: "square.grid.2x2").font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
                    }
                    .help("Poster size (⌘+ and ⌘−)")
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { store.showImporter = true } label: { Label("Add Videos", systemImage: "plus") }
                        .help("Add videos (⌘O)")
                    Toggle(isOn: Binding(get: { store.selectMode }, set: { store.selectMode = $0 })) {
                        Label("Select", systemImage: "checkmark.circle").labelStyle(.titleAndIcon)
                    }
                    .help("Select films to convert, look up or edit together (⌘A selects all)")
                    if store.isRunning {
                        Button { store.togglePause() } label: {
                            Label(store.isPaused ? "Resume" : "Pause", systemImage: store.isPaused ? "play.fill" : "pause.fill")
                                .labelStyle(.titleAndIcon)
                        }
                        .help(store.isPaused ? "Carry on converting" : "Pause converting")
                        Button { store.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                            .help("Stop converting (⌘.)")
                    } else {
                        Button { store.start() } label: {
                            Label("Start", systemImage: "play.fill").labelStyle(.titleAndIcon)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled((!store.hasReadyJobs && store.queuedJobs.isEmpty) || !ffmpegFound)
                        .help("Start converting every video that's ready (⌘↩)")
                    }
                    SettingsLink { Label("Settings", systemImage: "gearshape") }
                        .help("Settings (⌘,)")
                    Button { showInspector.toggle() } label: { Label("Details", systemImage: "sidebar.right") }
                        .help(showInspector ? "Hide details" : "Show details")
                }
            }
            .inspector(isPresented: $showInspector) {
                FlatInspector()
                    .inspectorColumnWidth(min: 300, ideal: 330, max: 400)
            }
        }
        .tint(Theme.mango)
        .sheet(item: $store.matchPickerJob) { job in
            if job.metadata.kind.usesPodcastDirectory {
                PodcastPicker(job: job).environment(store)
            } else {
                MatchPicker(job: job).environment(store)
            }
        }
        .sheet(item: $store.artworkBrowserJob) { job in
            ArtworkBrowser(job: job, undo: undo).environment(store)
        }
        .sheet(item: $store.subtitleSearchJob) { job in
            SubtitleSearch(job: job).environment(store)
        }
        .sheet(item: $store.studySubtitlesJob) { job in
            StudySubtitlesSheet(job: job)
        }
        .sheet(item: $store.aiSubtitlesJob) { job in
            AISubtitlesSheet(job: job)
        }
        .fileImporter(isPresented: $store.showImporter, allowedContentTypes: Self.importTypes,
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { store.add(urls: urls) }
        }
        .background {
            // A second importer for folders (one importer per view).
            Color.clear.fileImporter(isPresented: $store.showFolderImporter, allowedContentTypes: [.folder],
                                     allowsMultipleSelection: true) { result in
                if case .success(let urls) = result { store.add(urls: urls) }
            }
        }
        .onAppear { AppAppearance.apply(appearance); keepSelectionVisible(); SelectAllKey.install(store) }
        .onChange(of: appearance) { _, new in AppAppearance.apply(new) }
        .onChange(of: sectionRaw) { _, _ in keepSelectionVisible() }
    }

    /// The details column always shows a video from the section on screen.
    private func keepSelectionVisible() {
        let visible = store.jobs(in: section)
        if let s = store.selection, visible.contains(where: { $0.id == s }) { return }
        if let first = visible.first {
            store.select([first.id])
            store.selection = first.id
        } else {
            store.select([])
            store.selection = nil
        }
    }

    private func row(_ s: FlatSection) -> some View {
        let n = store.jobs(in: s).count
        return Label(s.label, systemImage: s.symbol)
            .badge(n)
            .tag(s)
    }
}

/// Adds a folder to the watch list from the Add Files page.
enum WatchFolderPicker {
    @MainActor
    static func choose(_ store: QueueStore) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a folder: new videos that appear in it are added automatically"
        panel.prompt = "Watch Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        var folders = AppSettings.watchFolders
        if !folders.contains(url.path) { folders.append(url.path) }
        AppSettings.watchFolders = folders
        UserDefaults.standard.set(true, forKey: AppSettings.Key.watchEnabled)
        store.restartWatching()
    }
}

// MARK: - Queue views

struct EmptyQueueView: View {
    @Environment(QueueStore.self) private var store
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "film.stack")
                .font(.system(size: 54, weight: .ultraLight))
                .foregroundStyle(isTargeted ? Theme.mango : .secondary)
            Text("Drop films and TV episodes here")
                .font(.title2.weight(.medium))
            Text("MKV, AVI, MP4, MOV, WMV, TS and more. Folders work too.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Add Videos…") { store.showImporter = true }
                Button("Add Folder…") { store.showFolderImporter = true }
            }
            .controlSize(.large)
            .glassButton()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassPanel(cornerRadius: 24)
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                .foregroundStyle(isTargeted ? Theme.mango : .clear)
        )
    }
}

struct QueueGrid: View {
    @Environment(QueueStore.self) private var store
    var include: (ConversionJob) -> Bool = { _ in true }
    @State private var collapsed: Set<String> = []
    private let columns = [GridItem(.adaptive(minimum: 240, maximum: 330), spacing: 22)]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 22, pinnedViews: [.sectionHeaders]) {
                ForEach(store.groups(where: include)) { group in
                    Section {
                        if !collapsed.contains(group.id) {
                            ForEach(group.jobs) { job in
                                QueueCard(job: job, selected: store.selectedIDs.contains(job.id))
                                    .onTapGesture { store.click(job, modifiers: NSEvent.modifierFlags) }
                                    .contextMenu { JobContextMenu(job: job) }
                                    .draggable(QueueDrag.prefix + job.id.uuidString)
                            }
                        }
                    } header: {
                        if !group.title.isEmpty {
                            GroupHeader(group: group, collapsed: collapsed.contains(group.id)) {
                                if collapsed.contains(group.id) { collapsed.remove(group.id) } else { collapsed.insert(group.id) }
                            }
                        }
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
        }
        .scrollContentBackground(.hidden)
        .onDeleteCommand {
            if let s = store.selection { store.remove([s]) }
        }
    }
}

/// Section header for a show (or Films / Home Videos), with a disclosure chevron.
struct GroupHeader: View {
    @Environment(QueueStore.self) private var store
    let group: QueueGroup
    let collapsed: Bool
    let toggle: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: toggle) {
                Image(systemName: "chevron.right")
                    .rotationEffect(.degrees(collapsed ? 0 : 90))
                    .animation(.snappy, value: collapsed)
                    .frame(width: 14)
            }
            .buttonStyle(.plain)
            if let poster = group.jobs.first?.metadata.posterURL, group.kind?.isSeries == true {
                RemoteImage(url: poster)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 26, height: 26)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            } else {
                Image(systemName: group.kind?.symbol ?? "video")
                    .foregroundStyle(.secondary)
                    .frame(width: 26)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(group.title).font(.headline)
                Text(group.subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Queue All") { store.enqueue(group.jobs) }
                .controlSize(.small)
                .glassButton()
                .disabled(!group.jobs.contains { $0.status == .ready && !$0.queued })
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassCapsule()
        .contentShape(Rectangle())
        .onTapGesture(perform: toggle)
        .contextMenu { GroupMoveMenu(group: group) }
    }
}

/// Moves a whole show (or Films / Home Videos) up or down the queue.
struct GroupMoveMenu: View {
    @Environment(QueueStore.self) private var store
    let group: QueueGroup

    var body: some View {
        let index = store.groups.firstIndex { $0.id == group.id } ?? 0
        let last = store.groups.count - 1
        Button("Move Group to Top") { store.moveGroup(group.id, .top) }.disabled(index == 0)
        Button("Move Group Up") { store.moveGroup(group.id, .up) }.disabled(index == 0)
        Button("Move Group Down") { store.moveGroup(group.id, .down) }.disabled(index >= last)
        Button("Move Group to Bottom") { store.moveGroup(group.id, .bottom) }.disabled(index >= last)
    }
}

struct QueueCard: View {
    let job: ConversionJob
    let selected: Bool

    var body: some View {
        VStack(spacing: 10) {
            ZStack(alignment: .bottom) {
                LandscapeArt(job: job)
                    .aspectRatio(16 / 9, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
                    .artworkDrop(job, reorder: true)
                CardStatusOverlay(job: job)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            VStack(spacing: 2) {
                Text(cardTitle).font(.body.weight(.medium)).lineLimit(1)
                Text(cardSubtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .padding(.bottom, 2)
        }
        .padding(8)
        .background {
            if selected {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.mango.opacity(0.18))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.mango.opacity(0.8), lineWidth: 2))
            }
        }
        .contentShape(Rectangle())
    }

    private var cardTitle: String {
        if job.metadata.kind.isSeries {
            // The show name is already in the section header, so the card names the episode.
            return job.metadata.displayTitle
        }
        return job.metadata.title.isEmpty ? job.sourceURL.lastPathComponent : job.metadata.title
    }

    private var cardSubtitle: String {
        if job.metadata.kind.usesPodcastDirectory {
            return "\(job.metadata.kind == .education ? "Lesson" : "Episode") \(job.metadata.episode)"
                + (job.metadata.year.isEmpty ? "" : " · \(job.metadata.year)")
        }
        if job.metadata.kind == .tvShow {
            return "\(job.metadata.episodeID) · Season \(job.metadata.season), Episode \(job.metadata.episode)"
        }
        return job.metadata.year.isEmpty ? " " : job.metadata.year
    }
}

/// Landscape picture for a queue item: backdrop or still, else a frame from the video, else the poster.
struct LandscapeArt: View {
    let job: ConversionJob

    var body: some View {
        ZStack {
            Rectangle().fill(.black.opacity(0.25))
            if let url = job.backdropOrFrame {
                RemoteImage(url: url).aspectRatio(contentMode: .fill)
            } else if let poster = job.metadata.posterURL {
                RemoteImage(url: poster).aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: job.metadata.kind.symbol)
                    .font(.system(size: 34, weight: .ultraLight))
                    .foregroundStyle(.secondary)
            }
        }
        .clipped()
    }
}

extension ConversionJob {
    var backdropOrFrame: URL? { metadata.backdropURL ?? thumbnailURL }
}

/// Loads a local or remote image.
struct RemoteImage: View {
    let url: URL

    var body: some View {
        if url.isFileURL {
            if let image = NSImage(contentsOf: url) {
                Image(nsImage: image).resizable()
            }
        } else {
            AsyncImage(url: url) { phase in
                if let image = phase.image {
                    image.resizable()
                } else if phase.error != nil {
                    Image(systemName: "photo").foregroundStyle(.secondary)
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        }
    }
}

struct CardStatusOverlay: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                badge
                VideoBadges(job: job, compact: true)
                Spacer()
                if let pos = store.queuePosition(of: job) {
                    Text("#\(pos)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .glassCapsule()
                }
            }
            .padding(8)
            Spacer()
            if let phase = job.status.phase {
                PhaseProgress(job: job, phase: phase)
                    .padding(10)
                    .background(.ultraThinMaterial)
            }
        }
    }

    @ViewBuilder private var badge: some View {
        switch job.status {
        case .probing:
            Label("Reading", systemImage: "hourglass").modifier(BadgeStyle())
        case .ready where job.isLookingUp:
            Label("Matching", systemImage: "magnifyingglass").modifier(BadgeStyle())
        case .ready where job.needsReview:
            Label("Check match", systemImage: "questionmark.circle.fill").modifier(BadgeStyle(tint: .orange))
        case .done:
            Label("Done", systemImage: "checkmark.circle.fill").modifier(BadgeStyle(tint: .green))
        case .failed(let message):
            Label("Failed", systemImage: "exclamationmark.triangle.fill").modifier(BadgeStyle(tint: .red)).help(message)
        case .cancelled:
            Label("Cancelled", systemImage: "xmark.circle").modifier(BadgeStyle())
        default:
            EmptyView()
        }
    }
}

/// "HDR10", "HLG", "Dolby Vision P8" and "Interlaced" capsules for a video.
struct VideoBadges: View {
    let job: ConversionJob
    var compact = false

    var body: some View {
        if let hdr = job.hdr {
            Text(compact && hdr.format == .dolbyVision ? "DV P\(hdr.dvProfile.map(String.init) ?? "?")" : hdr.badge)
                .modifier(BadgeStyle(tint: .purple))
                .help(hdrHelp(hdr))
        }
        if job.interlaced {
            Text("Interlaced")
                .modifier(BadgeStyle(tint: .teal))
                .help(job.shouldDeinterlace ? "Interlaced video: it will be deinterlaced when re-encoded." : "Interlaced video (deinterlacing is off for this video).")
        }
    }

    private func hdrHelp(_ hdr: HDRInfo) -> String {
        switch hdr.format {
        case .hdr10: return "HDR10: kept as HEVC 10-bit when re-encoded."
        case .hlg: return "HLG: kept as HEVC 10-bit when re-encoded."
        case .dolbyVision:
            if hdr.isDVProfile7 { return "Dolby Vision profile 7 (Blu-ray): the HDR10 base layer is kept, because the TV app can't play profile 7." }
            return "Dolby Vision profile \(hdr.dvProfile.map(String.init) ?? "?"): kept when the video is copied."
        }
    }
}

struct BadgeStyle: ViewModifier {
    var tint: Color? = nil
    func body(content: Content) -> some View {
        content
            .font(.caption.weight(.semibold))
            .foregroundStyle(tint ?? .primary)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .glassCapsule(tint: tint)
    }
}

/// The four stages (Converting, Tagging, Optimizing, Importing) with live progress.
struct PhaseProgress: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob
    let phase: JobPhase

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ForEach(JobPhase.allCases, id: \.self) { p in
                    HStack(spacing: 3) {
                        Image(systemName: p.rawValue < phase.rawValue ? "checkmark.circle.fill" : p.symbol)
                        Text(p.label)
                    }
                    .font(.caption2.weight(p == phase ? .bold : .regular))
                    .foregroundStyle(p == phase ? Theme.mango : (p.rawValue < phase.rawValue ? Color.green : Color.secondary))
                    .lineLimit(1)
                }
            }
            if case .readingSubtitles(let fraction) = job.status {
                HStack {
                    ProgressView(value: fraction).controlSize(.small)
                    Text(store.isPaused ? "Paused" : "Reading subtitles… \(Int(fraction * 100))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else if case .converting(let fraction) = job.status {
                HStack {
                    ProgressView(value: fraction).controlSize(.small)
                    Text(store.isPaused ? "Paused" : "\(Int(fraction * 100))% \(job.speed)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            } else if case .copying(let fraction) = job.status {
                HStack {
                    ProgressView(value: fraction).controlSize(.small)
                    Text(store.isPaused ? "Paused" : job.copyLabel(fraction))
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            } else {
                ProgressView().progressViewStyle(.linear).controlSize(.small)
            }
        }
    }
}

struct QueueList: View {
    @Environment(QueueStore.self) private var store
    var include: (ConversionJob) -> Bool = { _ in true }

    var body: some View {
        @Bindable var store = store
        List(selection: Binding(get: { store.selectedIDs }, set: { store.select($0) })) {
            ForEach(store.groups(where: include)) { group in
                Section {
                    ForEach(group.jobs) { job in
                        QueueListRow(job: job)
                            .tag(job.id)
                            .contextMenu { JobContextMenu(job: job) }
                            .listRowBackground(Color.clear)
                    }
                    .onMove { store.move(inGroup: group.id, from: $0, to: $1) }
                } header: {
                    if !group.title.isEmpty {
                        HStack {
                            Text(group.title).font(.headline)
                            Text(group.subtitle).font(.caption).foregroundStyle(.secondary)
                        }
                        .contextMenu { GroupMoveMenu(group: group) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .glassPanel(cornerRadius: 24)
        .onDeleteCommand {
            if let s = store.selection { store.remove([s]) }
        }
    }
}

struct QueueListRow: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob

    var body: some View {
        HStack(spacing: 12) {
            LandscapeArt(job: job)
                .frame(width: 112, height: 63)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .artworkDrop(job, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 3) {
                Text(job.metadata.outputBaseName).font(.body.weight(.medium)).lineLimit(2)
                Text(job.sourceURL.lastPathComponent)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                    .help(job.sourceURL.path)
                HStack(spacing: 10) {
                    Label(job.isMatched ? (job.matchSource ?? .tmdb).label : "File name",
                          systemImage: job.isMatched ? "checkmark.seal" : "doc.text")
                    Label(job.mode == .convert ? job.effectivePreset.label : job.mode.label, systemImage: "slider.horizontal.3")
                    if let hdr = job.hdr { Label(hdr.badge, systemImage: "sun.max") }
                    if job.interlaced { Label("Interlaced", systemImage: "line.3.horizontal") }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                if let phase = job.status.phase {
                    PhaseProgress(job: job, phase: phase)
                } else {
                    statusLine
                }
            }
            Spacer()
            if let pos = store.queuePosition(of: job) {
                Text("#\(pos)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var statusLine: some View {
        switch job.status {
        case .probing: Label("Reading file…", systemImage: "hourglass").font(.caption)
        case .ready where job.isLookingUp: Label("Finding metadata…", systemImage: "magnifyingglass").font(.caption)
        case .ready where job.needsReview:
            Label("Check match", systemImage: "questionmark.circle.fill").font(.caption).foregroundStyle(.orange)
        case .ready: Label(job.queued ? "Queued" : "Ready", systemImage: "circle").font(.caption).foregroundStyle(.secondary)
        case .done: Label("Done", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
        case .failed(let m): Label(m, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.red).lineLimit(2)
        case .cancelled: Label("Cancelled", systemImage: "xmark.circle").font(.caption).foregroundStyle(.secondary)
        default: EmptyView()
        }
    }
}

// MARK: - Bottom bar

struct BottomBar: View {
    @Environment(QueueStore.self) private var store
    let ffmpegFound: Bool

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                Button { store.showImporter = true } label: { Image(systemName: "plus").frame(width: 18, height: 18) }
                    .help("Add videos")
                Button {
                    if let s = store.selection { store.remove([s]) }
                } label: { Image(systemName: "minus").frame(width: 18, height: 18) }
                    .disabled(store.selectedJob == nil || store.selectedJob?.status.isActive == true)
                    .help("Remove the selected video")
            }
            .glassButton()

            Button("Queue All") { store.queueAll() }
                .glassButton()
                .fixedSize()
                .disabled(!store.hasReadyJobs)
            if let job = store.selectedJob, job.status == .ready || job.status == .probing {
                Button(job.queued ? "Remove from Queue" : "Add to Queue") {
                    job.queued ? store.dequeue([job]) : store.enqueue([job])
                }
                .glassButton()
            }
            Spacer()
            if store.isRunning {
                Text(store.isPaused ? "Paused" : (store.stopsAfterCurrent ? "Stopping after this video" : "Processing"))
                    .font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1)
                    .layoutPriority(-1)
                Button {
                    store.togglePause()
                } label: {
                    Label(store.isPaused ? "Resume" : "Pause", systemImage: store.isPaused ? "play.fill" : "pause.fill")
                }
                .glassButton()
                Menu {
                    Button("Stop After Current Video") { store.stopAfterCurrent() }
                    Button("Stop Now") { store.stop() }
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .fixedSize()
                .glassButton()
            } else {
                Text("\(store.queuedJobs.count) queued").font(.callout).foregroundStyle(.secondary)
                    .lineLimit(1).fixedSize()
                Button {
                    store.start()
                } label: {
                    Label("Start", systemImage: "play.fill").frame(minWidth: 70)
                }
                .keyboardShortcut(.return, modifiers: .command)
                .glassButton(prominent: true)
                .disabled(!store.hasReadyJobs || !ffmpegFound)
            }
        }
        .controlSize(.large)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassPanel(cornerRadius: 20)
        .glassGroup()
    }
}

struct MissingToolsBanner: View {
    @Binding var found: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            VStack(alignment: .leading, spacing: 2) {
                Text("ffmpeg wasn't found").font(.headline)
                Text("This copy of MangoFlicks was built without its own ffmpeg. Download the full app from github.com/akiwumi/mangoflicks, or install ffmpeg with Homebrew:  brew install ffmpeg")
                    .font(.callout).textSelection(.enabled)
                Text("You can also choose a folder that holds ffmpeg and ffprobe in Settings ▸ Tools.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Check Again") { found = FFmpegLocator.isAvailable }.glassButton()
        }
        .padding(14)
        .glassPanel()
    }
}

struct JobContextMenu: View {
    @Environment(QueueStore.self) private var store
    @Environment(\.undoManager) private var undo
    let job: ConversionJob

    var body: some View {
        if case .done(let url) = job.status {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        if job.status == .ready || job.status == .probing {
            if job.queued {
                Button("Remove from Queue") { store.dequeue([job]) }
            } else {
                Button("Convert") { store.enqueue([job]); job.needsReview = false; store.start(manual: false) }
            }
            Divider()
        }
        if store.canMove(job) {
            let ids = store.movingIDs(for: job)
            Menu("Move in Queue") {
                Button("Move to Top") { store.move(ids, .top) }
                Button("Move Up") { store.move(ids, .up) }
                Button("Move Down") { store.move(ids, .down) }
                Button("Move to Bottom") { store.move(ids, .bottom) }
            }
            Divider()
        }
        VideoDetailsCommands(job: job)
        let posterTargets = store.targets(for: job)
        if posterTargets.count > 1 {
            Menu("Poster for All \(posterTargets.count)") {
                Button("Choose Image…") { store.choosePoster(for: posterTargets, undo: undo) }
                Button("Find Posters…") { store.browsePosters(for: posterTargets) }
            }
        } else {
            Button("Choose Poster Image…") { store.choosePoster(for: posterTargets, undo: undo) }
            Button("Browse Artwork…") { store.artworkBrowserJob = job }
        }
        Button("Search Subtitles…") { store.subtitleSearchJob = job }
        Button("Create Subtitles with AI…") { store.aiSubtitlesJob = job }
        Button("Study Subtitles…") { store.studySubtitlesJob = job }
        if job.needsReview && job.status == .ready {
            Button("Match Looks Right") { store.confirm(job) }
        }
        switch job.status {
        case .failed, .cancelled, .done:
            Button("Convert Again") { store.retry(job); store.enqueue([job]); store.start(manual: false) }
        case .converting, .readingSubtitles, .copying:
            Button("Cancel") { store.cancel(job) }
        default:
            EmptyView()
        }
        Divider()
        Button("Show Original in Finder") { NSWorkspace.shared.activateFileViewerSelecting([job.sourceURL]) }
        if job.isFinishedSuccessfully { Button("Show in TV App") { store.showInTV(job) } }
        Button("Remove from List") {
            if store.selectedIDs.contains(job.id) { store.removeSelected() } else { store.remove([job.id]) }
        }
        .disabled(job.status.isActive)
    }
}

/// Artwork well that shows any shape of image.
struct ArtworkView: View {
    let url: URL?
    var kind: MediaKind = .movie

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.black.opacity(0.2))
            if let url {
                RemoteImage(url: url).aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: kind.symbol)
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// A thin grab strip on a drawer's inner edge: drag it to make the drawer wider or narrower.
/// Double-click resets it.
struct DrawerResizeHandle: View {
    @Binding var width: Double
    /// Which window edge the drawer sits on.
    let edge: HorizontalEdge
    @State private var start: Double?
    @State private var hovering = false

    static let range = 280.0...620.0

    var body: some View {
        Rectangle()
            .fill(Theme.mango.opacity(hovering || start != nil ? 0.5 : 0))
            .frame(width: 3)
            .padding(.vertical, 40)
            .frame(width: 10)
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if start == nil { start = width }
                        let delta = edge == .leading ? value.translation.width : -value.translation.width
                        width = min(max((start ?? width) + delta, Self.range.lowerBound), Self.range.upperBound)
                    }
                    .onEnded { _ in start = nil }
            )
            .onTapGesture(count: 2) { width = 360 }
            .help("Drag to resize the drawer; double-click to reset")
    }
}
