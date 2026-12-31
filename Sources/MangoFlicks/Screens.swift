import SwiftUI
import UniformTypeIdentifiers

// The Up Next, Finished and Details screens of the tactile design.

// MARK: - Small controls

/// A recessed track with a domed knob on the chosen option.
struct TactileSegmented<T: Hashable>: View {
    let options: [(T, String)]
    @Binding var selection: T
    var fill = false

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                let on = option.0 == selection
                Button { selection = option.0 } label: {
                    Text(option.1)
                        .font(.system(size: 13, weight: on ? .bold : .semibold))
                        .foregroundStyle(on ? Theme.ink : Theme.inkMuted)
                        .lineLimit(1)
                        .padding(.horizontal, fill ? 6 : 15)
                        .frame(maxWidth: fill ? .infinity : nil)
                        .frame(height: 30)
                        .background {
                            if on { Color.clear.knob(RoundedRectangle(cornerRadius: 8, style: .continuous)) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .recessed(cornerRadius: 10)
        .animation(.snappy(duration: 0.2), value: selection)
    }
}

/// Text fields pressed into the surface.
struct TactileFieldStyle: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .textFieldStyle(.plain)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 11)
            .frame(minHeight: 34)
            .recessed(cornerRadius: 10, fill: Theme.field)
    }
}

struct TactileSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkMuted)
            TextField("Search titles", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13.5, weight: .medium))
            if !text.isEmpty {
                Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.inkMuted) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .frame(width: 240, height: 34)
        .recessed(cornerRadius: 10, fill: Theme.field)
    }
}

/// The status of a video as a chip: Ready, Queued, Needs a look, Done…
struct StatusChip: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob

    var body: some View {
        switch job.status {
        case .probing: Chip("Reading")
        case .ready where job.isLookingUp: Chip("Matching")
        case .ready where job.needsReview: Chip("Needs a look", attention: true)
        case .ready:
            if let n = store.queuePosition(of: job) { Chip("Queued #\(n)") } else { Chip("Ready") }
        case .readingSubtitles(let p), .converting(let p), .copying(let p): Chip("\(Int(p * 100))%", attention: true)
        case .tagging, .importing: Chip("Finishing", attention: true)
        case .done:
            if let problem = job.subtitleProblem { Chip("Check subtitles", attention: true).help(problem) } else { Chip("Done") }
        case .failed(let m): Chip("Failed", attention: true).help(m)
        case .cancelled: Chip("Cancelled")
        }
    }
}

extension ConversionJob {
    /// "4K · HDR10", "1080p", "720p · Interlaced".
    var qualityBadge: String {
        var parts: [String] = []
        if let h = probe?.video?.height, let w = probe?.video?.width {
            parts.append(w >= 3200 || h >= 2000 ? "4K" : h >= 1000 ? "1080p" : h >= 700 ? "720p" : "SD")
        }
        if let hdr { parts.append(hdr.format == .dolbyVision ? "DV" : hdr.badge) }
        return parts.joined(separator: " · ")
    }

    var fileBytes: Int64 {
        Int64((try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    var runtimeText: String {
        let s = Int(probe?.duration ?? 0)
        guard s > 0 else { return "" }
        let h = s / 3600, m = (s % 3600) / 60
        return h > 0 ? "\(h)h \(String(format: "%02d", m))m" : "\(m)m"
    }

    /// "2024 · 1h 58m · 14.2 GB"
    var metaLine: String {
        var parts: [String] = []
        if !metadata.year.isEmpty { parts.append(metadata.year) }
        if !runtimeText.isEmpty { parts.append(runtimeText) }
        let bytes = fileBytes
        if bytes > 0 { parts.append(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)) }
        return parts.joined(separator: " · ")
    }

    var tileTitle: String {
        if metadata.kind.isSeries { return metadata.displayTitle }
        return metadata.title.isEmpty ? sourceURL.deletingPathExtension().lastPathComponent : metadata.title
    }
}

// MARK: - Tiles

/// A film as a big artwork tile, with its title, details and status underneath.
struct FilmTile: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob
    let open: () -> Void

    var body: some View {
        let selected = store.selectedIDs.contains(job.id)
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                Color.clear
                    .aspectRatio(4 / 3, contentMode: .fit)
                    .frame(maxWidth: .infinity)
                    .overlay { LandscapeArt(job: job) }
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(LinearGradient(colors: [.white.opacity(0.3), .clear], startPoint: .top, endPoint: .center), lineWidth: 1)
                    )
                    .shadow(color: Theme.shadowNear, radius: 2, y: 2)
                    .shadow(color: Theme.shadowFar, radius: 16, y: 14)
                    .artworkDrop(job, cornerRadius: 14, reorder: true)
                if !job.qualityBadge.isEmpty {
                    Text(job.qualityBadge)
                        .font(.system(size: 11, weight: .bold)).tracking(0.4)
                        .foregroundStyle(Color(white: 0.96))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .padding(14)
                }
                if let phase = job.status.phase {
                    VStack { Spacer(); PhaseProgress(job: job, phase: phase).padding(10).background(.ultraThinMaterial) }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 17, style: .continuous)
                        .strokeBorder(Theme.mango, lineWidth: 3)
                        .padding(-5)
                }
            }
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.tileTitle).font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(job.metaLine.isEmpty ? " " : job.metaLine)
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                Spacer(minLength: 0)
                StatusChip(job: job)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: open)
        .onTapGesture { store.click(job, modifiers: NSEvent.modifierFlags) }
        .contextMenu { JobContextMenu(job: job) }
        .draggable(QueueDrag.prefix + job.id.uuidString)
    }
}

/// A TV episode (or podcast or lesson) as a compact raised card.
struct EpisodeCard: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob
    let open: () -> Void

    var body: some View {
        let selected = store.selectedIDs.contains(job.id)
        HStack(spacing: 12) {
            ZStack(alignment: .topLeading) {
                LandscapeArt(job: job)
                    .frame(width: 96, height: 58)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .shadow(color: Theme.shadowNear, radius: 2, y: 2)
                    .artworkDrop(job, cornerRadius: 9, reorder: true)
                Text(episodeLabel)
                    .font(.system(size: 10, weight: .black).width(.expanded))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .padding(7)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(job.metadata.showName.isEmpty ? job.tileTitle : job.metadata.showName)
                    .font(.system(size: 14, weight: .bold)).lineLimit(1)
                Text([job.metadata.showName.isEmpty ? "" : job.metadata.displayTitle, job.runtimeText]
                        .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            Spacer(minLength: 0)
            StatusChip(job: job)
        }
        .foregroundStyle(Theme.ink)
        .padding(10)
        .raised(cornerRadius: 16, depth: 0.55)
        .overlay {
            if selected {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.mango, lineWidth: 2.5)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: open)
        .onTapGesture { store.click(job, modifiers: NSEvent.modifierFlags) }
        .contextMenu { JobContextMenu(job: job) }
        .draggable(QueueDrag.prefix + job.id.uuidString)
    }

    private var episodeLabel: String {
        let m = job.metadata
        if m.kind == .tvShow { return "S\(m.season) · E\(m.episode)" }
        return "E\(m.episode)"
    }
}

// MARK: - Up Next and Finished

enum KindFilter: String { case all, films, shows }

/// The library grid: films as big tiles, each show's episodes as cards, then a recessed footer.
struct LibraryGrid: View {
    @Environment(QueueStore.self) private var store
    let finished: Bool
    let search: String
    let kind: KindFilter
    let open: (ConversionJob) -> Void

    private func include(_ job: ConversionJob) -> Bool {
        guard finished ? job.isFinished : job.isUpNext else { return false }
        switch kind {
        case .all: break
        case .films: if job.metadata.kind.isSeries { return false }
        case .shows: if !job.metadata.kind.isSeries { return false }
        }
        let q = search.trimmingCharacters(in: .whitespaces)
        if q.isEmpty { return true }
        return [job.metadata.title, job.metadata.showName, job.sourceURL.lastPathComponent]
            .contains { $0.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        let groups = store.groups(where: include)
        VStack(spacing: 16) {
            if groups.isEmpty {
                EmptyPageNote(symbol: "magnifyingglass", title: "Nothing matches",
                              detail: "Try another search, or show All.")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) {
                        ForEach(groups) { group in
                            let series = group.kind?.isSeries == true
                            VStack(alignment: .leading, spacing: 12) {
                                Text(label(group))
                                    .font(.system(size: 11, weight: .bold)).tracking(0.8)
                                    .foregroundStyle(Theme.inkMuted)
                                    .contextMenu { GroupMoveMenu(group: group) }
                                if series {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 22)], spacing: 14) {
                                        ForEach(group.jobs) { job in EpisodeCard(job: job) { open(job) } }
                                    }
                                } else {
                                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 22, alignment: .top)], spacing: 26) {
                                        ForEach(group.jobs) { job in FilmTile(job: job) { open(job) } }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 8)
                }
                .scrollContentBackground(.hidden)
                .onDeleteCommand { if let s = store.selection { store.remove([s]) } }
            }
            footer
        }
    }

    private func label(_ group: QueueGroup) -> String {
        let title = group.title.isEmpty ? "Videos" : group.title
        if group.kind == .tvShow {
            let seasons = Set(group.jobs.map(\.metadata.season))
            if seasons.count == 1, let s = seasons.first { return "\(title) · Season \(s)".uppercased() }
        }
        return title.uppercased()
    }

    private var footer: some View {
        let jobs = store.jobs.filter { finished ? $0.isFinished : $0.isUpNext }
        return HStack(spacing: 14) {
            Image(systemName: "arrow.down.to.line").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.inkMuted)
            Text(finished ? "Finished videos are in the TV app and your output folder"
                          : store.isRunning ? "Drop more files anywhere: they join the end of the queue"
                                            : "Drop more files anywhere to add them")
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).lineLimit(1)
            Spacer(minLength: 8)
            summary(jobs).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .recessed(cornerRadius: 18)
    }

    private func summary(_ jobs: [ConversionJob]) -> Text {
        if finished {
            let done = jobs.filter { if case .done = $0.status { return true }; return false }.count
            let failed = jobs.count - done
            return Text("\(done) converted").foregroundColor(Theme.mangoText).bold()
                + Text(failed > 0 ? " · \(failed) didn't finish" : "").foregroundColor(Theme.ink)
        }
        let ready = jobs.filter { $0.status == .ready && !$0.needsReview && !$0.isLookingUp }.count
        let look = jobs.filter { $0.status == .ready && $0.needsReview }.count
        let reading = jobs.filter { $0.status == .probing || $0.isLookingUp }.count
        var rest: [String] = []
        if look > 0 { rest.append("\(look) need\(look == 1 ? "s" : "") a look") }
        if reading > 0 { rest.append("\(reading) reading") }
        return Text("\(ready) ready").foregroundColor(Theme.mangoText).bold()
            + Text(rest.isEmpty ? "" : " · " + rest.joined(separator: " · ")).foregroundColor(Theme.ink)
    }
}

// MARK: - Details

/// One video on its own: big artwork and its choices on the left, the inspector on the right.
struct DetailsView: View {
    @Environment(QueueStore.self) private var store
    @Bindable var job: ConversionJob
    @AppStorage("detailsArtShape") private var shape = "poster"
    @State private var tab = InspectorTab.metadata

    var body: some View {
        HStack(alignment: .top, spacing: 28) {
            ScrollView {
                HStack(alignment: .top, spacing: 28) {
                    hero
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Text("Artwork").font(.system(size: 15, weight: .bold))
                            Spacer()
                            TactileSegmented(options: [("poster", "Poster"), ("wide", "Wide")], selection: $shape)
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: shape == "poster" ? 110 : 170), spacing: 16)],
                                  alignment: .leading, spacing: 16) {
                            ForEach(options, id: \.url) { option in optionTile(option) }
                            moreTile
                        }
                        HStack(spacing: 14) {
                            Button { chooseFile() } label: { Label("Use your own", systemImage: "arrow.up") }
                                .glassButton()
                            Text("or drop a JPG or PNG here").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                            Spacer(minLength: 0)
                        }
                        .padding(20)
                        .recessed(cornerRadius: 16)
                        .artworkDrop(job, cornerRadius: 16)
                    }
                    .foregroundStyle(Theme.ink)
                    .frame(minWidth: 260)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 4)
            }
            .scrollContentBackground(.hidden)
        }
    }

    // The big picture in the chosen shape.
    private var hero: some View {
        let poster = shape == "poster"
        return ZStack(alignment: .topLeading) {
            Group {
                if poster, let url = job.metadata.artworkURL {
                    Color.clear.overlay { RemoteImage(url: url).aspectRatio(contentMode: .fill) }
                        .background(Theme.well)
                } else {
                    LandscapeArt(job: job)
                }
            }
            .frame(width: poster ? 300 : 420, height: poster ? 450 : 236)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: Theme.shadowNear, radius: 2, y: 2)
            .shadow(color: Theme.shadowFar, radius: 20, y: 16)
            if !job.qualityBadge.isEmpty {
                Text(job.qualityBadge)
                    .font(.system(size: 11, weight: .bold)).tracking(0.4)
                    .foregroundStyle(Color(white: 0.96))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Color(white: 0.07), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(16)
            }
        }
        .artworkDrop(job, cornerRadius: 14)
    }

    private struct Option { let url: URL; let label: String }

    /// The pictures this video already has to choose from: its poster, backdrop and a frame from the video.
    private var options: [Option] {
        var list: [Option] = []
        func add(_ url: URL?, _ label: String) {
            if let url, !list.contains(where: { $0.url == url }) { list.append(Option(url: url, label: label)) }
        }
        add(job.metadata.artworkURL, "In use")
        add(job.metadata.backdropURL, "Backdrop")
        add(job.thumbnailURL, "From the video")
        return list
    }

    private func optionTile(_ option: Option) -> some View {
        let inUse = option.url == job.metadata.artworkURL
        return Button { job.metadata.artworkURL = option.url } label: {
            ZStack(alignment: .topLeading) {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: shape == "poster" ? 165 : 100)
                    .overlay { RemoteImage(url: option.url).aspectRatio(contentMode: .fill) }
                    .clipped()
                    .background(Theme.well)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: Theme.shadowNear, radius: 2, y: 2)
                    .shadow(color: Theme.shadowFar, radius: 10, y: 8)
                Text(inUse ? "IN USE" : option.label.uppercased())
                    .font(.system(size: 10, weight: .bold)).tracking(0.5)
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.6), radius: 2)
                    .padding(9)
            }
            .overlay {
                if inUse {
                    RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Theme.mango, lineWidth: 3).padding(-4)
                }
            }
        }
        .buttonStyle(.plain)
        .help(inUse ? "The artwork in use" : "Use this picture")
    }

    private var moreTile: some View {
        Button { store.artworkBrowserJob = job } label: {
            VStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 20, weight: .medium))
                Text("More from\nTMDb and TheTVDB").font(.system(size: 11.5, weight: .semibold)).multilineTextAlignment(.center)
            }
            .foregroundStyle(Theme.inkMuted)
            .frame(maxWidth: .infinity)
            .frame(height: shape == "poster" ? 165 : 100)
            .recessed(cornerRadius: 12)
        }
        .buttonStyle(.plain)
        .disabled(job.metadata.tmdbID == nil && job.metadata.tvdbID == nil)
        .help("Browse every poster and backdrop")
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an image to use as the artwork"
        if panel.runModal() == .OK, let url = panel.url { job.metadata.artworkURL = url }
    }
}

/// The right-hand inspector column on the Details screen: tabs, the editors, and Convert.
struct DetailsInspector: View {
    @Environment(QueueStore.self) private var store
    @AppStorage("inspectorTab") private var tabRaw = InspectorTab.metadata.rawValue

    var body: some View {
        let tab = InspectorTab(rawValue: tabRaw) ?? .metadata
        VStack(spacing: 14) {
            TactileSegmented(options: InspectorTab.allCases.map { ($0.rawValue, $0.shortLabel) }, selection: $tabRaw, fill: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if store.isMultiSelection {
                        let jobs = store.selectedJobs
                        BatchHeader(count: jobs.count)
                        switch tab {
                        case .metadata, .people: BatchMetadataInspector(jobs: jobs)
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
                .padding(.bottom, 8)
                .id(store.selection)
            }
            .scrollContentBackground(.hidden)
            .environment(\.flatSections, true)
            .textFieldStyle(TactileFieldStyle())

            if let job = store.selectedJob, !store.isMultiSelection {
                convertButton(job)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
        .padding(.bottom, 18)
        .frame(width: 350)
        .frame(maxHeight: .infinity)
        .background {
            Rectangle().fill(Theme.raised)
                .shadow(color: Theme.shadowNear, radius: 1, x: -1)
                .shadow(color: Theme.shadowFar.opacity(0.5), radius: 24, x: -10)
                .ignoresSafeArea()
        }
    }

    @ViewBuilder private func convertButton(_ job: ConversionJob) -> some View {
        switch job.status {
        case .ready, .probing:
            Button(job.queued ? (store.isRunning ? "IN THE QUEUE" : "START QUEUE") : "CONVERT THIS") {
                if !job.queued { store.enqueue([job]) }
                job.needsReview = false
                store.start(manual: false)
            }
            .buttonStyle(TactileButtonStyle(kind: .mango))
            .controlSize(.large)
            .frame(maxWidth: .infinity)
            .disabled(job.queued && store.isRunning)
        case .done, .failed, .cancelled:
            Button("CONVERT AGAIN") { store.retry(job); store.enqueue([job]); store.start(manual: false) }
                .buttonStyle(TactileButtonStyle(kind: .mango))
                .controlSize(.large)
        default:
            Button("Cancel This Video") { store.cancel(job) }
                .glassButton()
                .controlSize(.large)
        }
    }
}

extension InspectorTab {
    var shortLabel: String {
        switch self {
        case .metadata: return "Info"
        case .output: return "Output"
        case .people: return "People"
        case .tracks: return "Tracks"
        case .chapters: return "Chapters"
        }
    }
}

// MARK: - Flat sections inside the Details inspector

private struct FlatSectionsKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Inside the Details inspector, sections drop their raised panel and labels sit above fields.
    var flatSections: Bool {
        get { self[FlatSectionsKey.self] }
        set { self[FlatSectionsKey.self] = newValue }
    }
}
