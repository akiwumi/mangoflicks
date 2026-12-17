import SwiftUI
import UniformTypeIdentifiers

/// The tool drawers on the right, opened from the toolbar like the Format and Document drawers in Pages.
enum InspectorTab: String, CaseIterable, Identifiable {
    case metadata, output, tracks, chapters
    var id: String { rawValue }
    var label: String {
        switch self {
        case .output: return "Output"
        case .metadata: return "Metadata"
        case .tracks: return "Tracks"
        case .chapters: return "Chapters"
        }
    }
    var symbol: String {
        switch self {
        case .output: return "slider.horizontal.3"
        case .metadata: return "tag"
        case .tracks: return "list.bullet.rectangle"
        case .chapters: return "bookmark"
        }
    }
}

struct ContentView: View {
    @Environment(QueueStore.self) private var store
    @AppStorage(AppSettings.Key.preset) private var presetRaw = ConversionPreset.smart.rawValue
    @AppStorage(AppSettings.Key.queueLayout) private var layout = "grid"
    @AppStorage(AppSettings.Key.appearance) private var appearance = AppAppearance.system.rawValue
    @AppStorage("inspectorTab") private var tabRaw = InspectorTab.metadata.rawValue
    @AppStorage("showInspector") private var showInspector = true
    @AppStorage("showPreviewDrawer") private var showPreview = false
    @AppStorage("previewDrawerWidth") private var previewWidth = 360.0
    @AppStorage("inspectorDrawerWidth") private var inspectorWidth = 360.0
    @State private var ffmpegFound = FFmpegLocator.isAvailable
    @State private var isTargeted = false
    @AppStorage("libraryPage") private var pageRaw = LibraryPage.upNext.rawValue
    @State private var windowWidth: CGFloat = 0

    static let mainMinWidth: CGFloat = 500

    /// When the drawers and the page don't fit, widen the window as far as the screen allows,
    /// then close the preview drawer, then the inspector.
    private func fitDrawers() {
        guard windowWidth > 0 else { return }
        let needed = 220 + Self.mainMinWidth
            + (showPreview ? previewWidth + 16 : 0)
            + (showInspector ? inspectorWidth + 16 : 0)
        let short = needed - windowWidth
        guard short > 1 else { return }
        if let window = NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix("main") == true }),
           let area = window.screen?.visibleFrame, window.frame.width < area.width - 1 {
            var frame = window.frame
            frame.size.width = min(frame.width + short, area.width)
            frame.origin.x = max(area.minX, min(frame.origin.x, area.maxX - frame.size.width))
            window.setFrame(frame, display: true, animate: true)
            return   // the new width calls this again if it still doesn't fit
        }
        if showPreview { showPreview = false } else if showInspector { showInspector = false }
    }

    private var page: LibraryPage {
        get { LibraryPage(rawValue: pageRaw) ?? .upNext }
        nonmutating set { pageRaw = newValue.rawValue }
    }
    private var pageBinding: Binding<LibraryPage> {
        Binding(get: { page }, set: { page = $0 })
    }

    @ViewBuilder private var headerActions: some View {
        switch page {
        case .add:
            EmptyView()
        case .upNext:
            Button { store.showImporter = true } label: { Label("Add", systemImage: "plus") }
                .glassButton()
            Button("QUEUE ALL") { store.queueAll() }
                .glassButton(prominent: true)
                .disabled(!store.hasReadyJobs)
        case .converting:
            if store.isRunning {
                Button {
                    store.togglePause()
                } label: {
                    Label(store.isPaused ? "Resume" : "Pause", systemImage: store.isPaused ? "play.fill" : "pause.fill")
                }
                .buttonStyle(TactileButtonStyle(kind: .ink))
                Button { store.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                    .glassButton()
            }
        case .finished:
            Button("Clear Finished") { store.clearFinished() }
                .glassButton()
                .disabled(store.finishedJobs.isEmpty)
        }
    }

    static var importTypes: [UTType] {
        var types: [UTType] = [.movie, .video, .audiovisualContent, .mpeg4Movie, .quickTimeMovie, .avi]
        for ext in QueueStore.videoExtensions {
            if let t = UTType(filenameExtension: ext) { types.append(t) }
        }
        return types
    }

    private var ambientURL: URL? {
        let job = store.selectedJob ?? store.jobs.first { $0.backdropOrFrame != nil }
        return job?.backdropOrFrame ?? job?.metadata.artworkURL
    }

    /// A toolbar toggle that opens a drawer, switches to it, or closes it when it's already showing.
    private func drawerBinding(_ tab: InspectorTab) -> Binding<Bool> {
        Binding(
            get: { showInspector && tabRaw == tab.rawValue },
            set: { on in
                if on { tabRaw = tab.rawValue; showInspector = true } else { showInspector = false }
            }
        )
    }

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 0) {
            LibrarySidebar(page: pageBinding)
            if showPreview {
                PreviewDrawer()
                    .frame(width: previewWidth)
                    .drawerPanel()
                    .overlay(alignment: .trailing) { DrawerResizeHandle(width: $previewWidth, edge: .leading) }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            VStack(alignment: .leading, spacing: 18) {
                PageHeader(title: page.label) { headerActions }
                Group {
                    switch page {
                    case .add:
                        AddFilesView(isTargeted: isTargeted)
                    case .upNext:
                        if store.upNextJobs.isEmpty {
                            AddFilesView(isTargeted: isTargeted)
                        } else if layout == "grid" {
                            QueueGrid(include: \.isUpNext)
                        } else {
                            QueueList(include: \.isUpNext)
                        }
                    case .converting:
                        ConvertingView(isTargeted: isTargeted)
                    case .finished:
                        if store.finishedJobs.isEmpty {
                            EmptyPageNote(symbol: "checkmark.circle", title: "Nothing has finished yet",
                                          detail: "Converted videos show up here, ready to open in the TV app.")
                        } else if layout == "grid" {
                            QueueGrid(include: \.isFinished)
                        } else {
                            QueueList(include: \.isFinished)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .dropDestination(for: URL.self) { urls, _ in
                    store.add(urls: urls)
                    if page == .add { page = .upNext }
                    return true
                } isTargeted: { isTargeted = $0 }

                if !ffmpegFound { MissingToolsBanner(found: $ffmpegFound) }
                BottomBar(ffmpegFound: ffmpegFound)
            }
            .padding(.horizontal, 26)
            .padding(.top, 18)
            .padding(.bottom, 16)
            .frame(minWidth: Self.mainMinWidth, maxWidth: .infinity)
            if showInspector {
                InspectorDrawer(tab: InspectorTab(rawValue: tabRaw) ?? .metadata, close: { showInspector = false })
                    .frame(width: inspectorWidth)
                    .drawerPanel()
                    .overlay(alignment: .leading) { DrawerResizeHandle(width: $inspectorWidth, edge: .trailing) }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .tint(Theme.mango)
        .frame(maxWidth: .infinity, alignment: .leading)
        .clipped()
        .background {
            GeometryReader { geo in
                Color.clear
                    .onAppear { windowWidth = geo.size.width; fitDrawers() }
                    .onChange(of: geo.size.width) { _, w in windowWidth = w; fitDrawers() }
            }
        }
        .onChange(of: showPreview) { _, _ in fitDrawers() }
        .onChange(of: showInspector) { _, _ in fitDrawers() }
        .background(AmbientBackground(url: ambientURL))
        .animation(.snappy(duration: 0.3), value: showInspector)
        .animation(.snappy(duration: 0.3), value: showPreview)
        .navigationTitle("MangoFlicks")
        .navigationSubtitle(subtitle)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Toggle(isOn: $showPreview) {
                    Label("Preview", systemImage: "sidebar.left")
                }
                .help("Show or hide the preview drawer (⌥⌘1)")

                Picker("View", selection: $layout) {
                    Label("Grid", systemImage: "square.grid.2x2").tag("grid")
                    Label("List", systemImage: "list.bullet").tag("list")
                }
                .pickerStyle(.segmented)
                .help("Show the queue as a grid or a list")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                Menu {
                    Button("Add Videos…") { store.showImporter = true }
                    Button("Add Folder…") { store.showFolderImporter = true }
                } label: {
                    Label("Add", systemImage: "plus")
                } primaryAction: {
                    store.showImporter = true
                }
                .help("Add videos (⌘O) or a folder (⇧⌘O)")

                Picker(selection: $presetRaw) {
                    ForEach(ConversionPreset.allCases) { Text($0.label).tag($0.rawValue) }
                } label: {
                    Label("Preset", systemImage: "film.stack")
                }
                .pickerStyle(.menu)
                .frame(width: 190)
                .help("Default preset for videos that don't have their own")
            }
            ToolbarItemGroup(placement: .primaryAction) {
                ForEach(InspectorTab.allCases) { tab in
                    Toggle(isOn: drawerBinding(tab)) {
                        Label(tab.label, systemImage: tab.symbol)
                    }
                    .help("Show the \(tab.label) drawer")
                }
            }
        }
        .toolbarRole(.editor)
        .sheet(item: $store.matchPickerJob) { job in
            if job.metadata.kind.usesPodcastDirectory {
                PodcastPicker(job: job).environment(store)
            } else {
                MatchPicker(job: job).environment(store)
            }
        }
        .sheet(item: $store.artworkBrowserJob) { job in
            ArtworkBrowser(job: job).environment(store)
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
        .onAppear { AppAppearance.apply(appearance) }
        .onChange(of: appearance) { _, new in AppAppearance.apply(new) }
    }

    private var subtitle: String {
        let queued = store.queuedJobs.count
        if store.isRunning { return store.isPaused ? "Paused · \(queued) waiting" : "Processing · \(queued) waiting" }
        return "\(store.jobs.count) video\(store.jobs.count == 1 ? "" : "s") · \(queued) queued"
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
            if let poster = group.jobs.first?.metadata.artworkURL, group.kind?.isSeries == true {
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
            } else if let poster = job.metadata.artworkURL {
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
                Text(job.metadata.outputBaseName).font(.body.weight(.medium)).lineLimit(1)
                Text(job.sourceURL.lastPathComponent)
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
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
    let job: ConversionJob

    var body: some View {
        if case .done(let url) = job.status {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        if job.status == .ready || job.status == .probing {
            if job.queued {
                Button("Remove from Queue") { store.dequeue([job]) }
            } else {
                Button("Add to Queue") { store.enqueue([job]) }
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
        Button("Choose Match…") { store.matchPickerJob = job }
        Button("Browse Artwork…") { store.artworkBrowserJob = job }
        Button("Search Subtitles…") { store.subtitleSearchJob = job }
        Button("Create Subtitles with AI…") { store.aiSubtitlesJob = job }
        Button("Study Subtitles…") { store.studySubtitlesJob = job }
        Button("Look Up Metadata Again") { Task { await store.lookup(job) } }
        if job.needsReview && job.status == .ready {
            Button("Match Looks Right") { store.confirm(job) }
        }
        switch job.status {
        case .failed, .cancelled, .done:
            Button("Convert Again") { store.retry(job); store.enqueue([job]) }
        case .converting, .readingSubtitles, .copying:
            Button("Cancel") { store.cancel(job) }
        default:
            EmptyView()
        }
        Divider()
        Button("Show Original in Finder") { NSWorkspace.shared.activateFileViewerSelecting([job.sourceURL]) }
        Button("Remove from List") { store.remove([job.id]) }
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
