import SwiftUI
import AVKit
import UniformTypeIdentifiers

// The tool drawers: the right-hand inspector (Metadata, Output, Tracks, Chapters) and the left-hand Preview.

struct InspectorDrawer: View {
    @Environment(QueueStore.self) private var store
    let tab: InspectorTab
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label(tab.label, systemImage: tab.symbol).font(.title3.weight(.semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.caption.weight(.bold)) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Close the drawer")
            }
            .padding(.horizontal, 18)
            .padding(.top, 16)
            .padding(.bottom, 10)

            if store.isMultiSelection {
                let jobs = store.selectedJobs
                ScrollView {
                    VStack(spacing: 12) {
                        BatchHeader(count: jobs.count)
                        switch tab {
                        case .metadata, .people: BatchMetadataInspector(jobs: jobs)
                        case .output: BatchOutputInspector(jobs: jobs)
                        case .tracks: BatchTracksInspector(jobs: jobs)
                        case .chapters: BatchChaptersInspector(jobs: jobs)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
                }
                .scrollContentBackground(.hidden)
            } else if let job = store.selectedJob {
                ScrollView {
                    VStack(spacing: 12) {
                        switch tab {
                        case .metadata: MetadataInspector(job: job, part: .info)
                        case .people: MetadataInspector(job: job, part: .people)
                        case .output: OutputInspector(job: job)
                        case .tracks: TracksInspector(job: job)
                        case .chapters: ChaptersInspector(job: job)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 14)
                }
                .scrollContentBackground(.hidden)
                .id(job.id)
            } else {
                ContentUnavailableView("No Video Selected", systemImage: tab.symbol,
                                       description: Text("Select a video in the queue to see its \(tab.label.lowercased())."))
                    .frame(maxHeight: .infinity)
            }
        }
        .textFieldStyle(.roundedBorder)
    }
}

// MARK: - Metadata

struct MetadataInspector: View {
    @Environment(QueueStore.self) private var store
    @Environment(\.flatSections) private var flat
    @Bindable var job: ConversionJob
    var showArtwork = true
    /// Which panel this is: Info (the main details), People (cast and crew), or everything for the old drawers.
    var part: MetadataPart = .all
    @State private var showAllTags = false

    private func extra(_ key: ExtraTag) -> Binding<String> {
        Binding(get: { job.metadata[extra: key] }, set: { job.metadata[extra: key] = $0 })
    }

    private var hasPeople: Bool { job.metadata.kind == .movie || job.metadata.kind == .tvShow }

    var body: some View {
        if part != .people { infoSections }
        if part != .info { peopleSections }
        if part == .all { ExtraTagsSections(job: job) }
        if part == .info {
            Button { showAllTags = true } label: {
                Label("All Tags…", systemImage: "tag").frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .help("Sorting, disc and track numbers, IDs, copyright and Finder tags")
            .sheet(isPresented: $showAllTags) { AllTagsSheet(job: job) }
        }
    }

    @ViewBuilder private var peopleSections: some View {
        if hasPeople {
            GlassSection("Cast & Crew") {
                FieldRow("Actors") { PeopleField(text: $job.metadata.cast, placeholder: "Add actors") }
                FieldRow("Directors") { PeopleField(text: $job.metadata.director, placeholder: "Add directors") }
                FieldRow("Co-Directors") { PeopleField(text: extra(.coDirectors), placeholder: "Add co-directors") }
                FieldRow("Producers") { PeopleField(text: extra(.producers), placeholder: "Add producers") }
                FieldRow("Screenwriters") { PeopleField(text: extra(.screenwriters), placeholder: "Add screenwriters") }
            }
            GlassSection("Studio") {
                FieldRow("Studio") { TextField("Production company", text: extra(.studio)) }
                FieldRow(job.metadata.kind == .tvShow ? "Network" : "TV Network") { TextField("", text: $job.metadata.network) }
            }
            Text("Press Return after each name. Names come from TMDb when the video is matched.")
                .font(.caption).foregroundStyle(.secondary)
        } else {
            Text("Cast and crew are kept for films and TV shows. Set the kind to Film or TV Show in Info to add them.")
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var infoSections: some View {
        GlassSection("Match") {
            HStack(spacing: 8) {
                if job.isLookingUp {
                    ProgressView().controlSize(.small)
                    Text("Looking up…").foregroundStyle(.secondary)
                } else if job.isMatched {
                    Image(systemName: job.needsReview ? "questionmark.circle.fill" : "checkmark.seal.fill")
                        .foregroundStyle(job.needsReview ? .orange : .green)
                    Text(job.needsReview ? "Check this match"
                         : job.metadata.kind.usesPodcastDirectory ? "Matched in Apple Podcasts"
                         : "Matched on \((job.matchSource ?? .tmdb).label)")
                } else {
                    Image(systemName: "doc.text").foregroundStyle(.secondary)
                    Text(job.lookupMessage ?? "Using the file name")
                        .foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
            }
            .font(.callout)
            HStack {
                switch job.metadata.kind {
                case .homeVideo:
                    EmptyView()
                case .podcast:
                    Button("Find Podcast…") { store.matchPickerJob = job }
                case .education:
                    Button("Find Course…") { store.matchPickerJob = job }
                case .movie, .tvShow:
                    Button("Choose Match…") { store.matchPickerJob = job }
                }
                if job.metadata.kind != .homeVideo {
                    Button("Look Up Again") { Task { await store.lookup(job) } }
                }
                if job.needsReview { Button("Looks Right") { store.confirm(job) } }
            }
            .controlSize(.small)
            .glassButton()
        }

        GlassSection("Details") {
            FieldRow("Kind") {
                if flat {
                    KindPills(metadata: $job.metadata)
                } else {
                    Picker("Kind", selection: $job.metadata.kind) {
                        ForEach(MediaKind.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                    }
                    .labelsHidden()
                }
            }
            switch job.metadata.kind {
            case .tvShow:
                FieldRow("Show") {
                    HStack(spacing: 6) {
                        TextField("Show", text: $job.metadata.showName)
                        SearchButton(job: job, shortcut: true)
                    }
                }
                FieldRow("Season") {
                    IntField(placeholder: "Season", value: job.metadata.season) { job.metadata.season = $0 }
                }
                FieldRow("Episode") {
                    IntField(placeholder: "Episode", value: job.metadata.episode) { job.metadata.episode = $0 }
                }
                FieldRow("Episode title") {
                    HStack(spacing: 6) {
                        TextField("Title", text: $job.metadata.title)
                        SearchButton(job: job, shortcut: false)
                    }
                }
                FieldRow("Network") { TextField("Network", text: $job.metadata.network) }
            case .podcast, .education:
                let edu = job.metadata.kind == .education
                FieldRow(edu ? "Course" : "Podcast") {
                    HStack(spacing: 6) {
                        TextField(edu ? "Course" : "Podcast", text: $job.metadata.showName)
                        SearchButton(job: job, shortcut: true)
                    }
                }
                FieldRow(edu ? "Lesson" : "Episode") {
                    IntField(placeholder: "Number", value: job.metadata.episode) { job.metadata.episode = $0 }
                }
                FieldRow("Title") { TextField("Title", text: $job.metadata.title) }
                FieldRow(edu ? "Teacher" : "Author") { TextField("Author", text: $job.metadata.network) }
            case .movie:
                FieldRow("Title") {
                    HStack(spacing: 6) {
                        TextField("Title", text: $job.metadata.title)
                        SearchButton(job: job, shortcut: true)
                    }
                }
            case .homeVideo:
                FieldRow("Title") { TextField("e.g. Summer in Lisbon", text: $job.metadata.title) }
            }
            FieldRow(job.metadata.kind == .homeVideo ? "Year filmed" : "Year") { TextField("Year", text: $job.metadata.year) }
            FieldRow(job.metadata.kind == .tvShow ? "Air date" : "Release date") {
                TextField(job.metadata.year.isEmpty ? "YYYY-MM-DD" : "\(job.metadata.year)-MM-DD", text: extra(.releaseDate))
            }
            if job.metadata.kind == .movie || job.metadata.kind == .tvShow {
                FieldRow("Tagline") { TextField("Optional", text: extra(.tagline)) }
            }
            FieldRow("Genre") { TextField("Genre", text: $job.metadata.genre) }
            if job.metadata.kind == .movie || job.metadata.kind == .tvShow {
                FieldRow("Age rating") { RatingPicker(job: job) }
            }
            FieldRow("Advisory") {
                Picker("Advisory", selection: extra(.advisory)) {
                    Text("None").tag("")
                    Text("Clean").tag("clean")
                    Text("Explicit").tag("explicit")
                }
                .labelsHidden()
            }
            FieldRow("Definition") {
                Picker("Definition", selection: extra(.definition)) {
                    Text("Automatic (\(DefinitionTag.automaticLabel(job)))").tag("")
                    ForEach(DefinitionTag.allCases, id: \.rawValue) { Text($0.label).tag($0.rawValue) }
                }
                .labelsHidden()
            }
            FieldRow("Rating") { StarRating(value: extra(.starRating)) }
            FieldRow("Comments") { TextField("Optional", text: $job.metadata.comment) }
            Text("Saved as “\(job.metadata.outputBaseName).\(job.probe?.video == nil && job.probe != nil ? "m4a" : "m4v")”")
                .font(.caption).foregroundStyle(.secondary)
        }

        GlassSection(flat ? "Summary" : "Description") {
            if flat {
                TextEditor(text: $job.metadata.overview)
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 120)
                    .padding(8)
                    .recessed(cornerRadius: 10, fill: Theme.field)
            } else {
                TextEditor(text: $job.metadata.overview)
                    .font(.callout)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 110)
                    .padding(6)
                    .background(.background.opacity(0.4), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }

        if job.metadata.kind == .tvShow {
            GlassSection("Season Description") {
                TextEditor(text: extra(.seasonDescription))
                    .font(.system(size: 13))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 80)
                    .padding(8)
                    .recessed(cornerRadius: 10, fill: Theme.field)
            }
        }

        if !job.notes.isEmpty || !job.appliedRules.isEmpty {
            GlassSection("Notes") {
                ForEach(job.appliedRules, id: \.self) { Label($0, systemImage: "wand.and.stars").font(.caption) }
                ForEach(job.notes, id: \.self) { Label($0, systemImage: "info.circle").font(.caption) }
            }
        }
    }
}

enum MetadataPart { case all, info, people }

/// Sorting and Advanced: the tags few people touch, kept out of the Info panel.
struct ExtraTagsSections: View {
    @Bindable var job: ConversionJob

    private func extra(_ key: ExtraTag) -> Binding<String> {
        Binding(get: { job.metadata[extra: key] }, set: { job.metadata[extra: key] = $0 })
    }

    var body: some View {
        GlassSection("Sorting") {
            let auto = job.metadata
            let tv = auto.kind == .tvShow
            FieldRow("Album") { TextField(tv ? "\(auto.showName), Season \(auto.season)" : "", text: extra(.album)) }
            FieldRow("Grouping") { TextField("", text: extra(.grouping)) }
            FieldRow("Artist") { TextField(tv ? auto.showName : auto.director, text: extra(.artist)) }
            FieldRow("Album Artist") { TextField(tv ? auto.showName : "", text: extra(.albumArtist)) }
            FieldRow("Composer") { TextField("", text: extra(.composer)) }
            FieldRow("Sort Name") { TextField(MetadataPostProcessor.sortKey(auto.displayTitle), text: extra(.sortName)) }
            if tv { FieldRow("Sort Show") { TextField(MetadataPostProcessor.sortKey(auto.showName), text: extra(.sortShow)) } }
            FieldRow("Sort Album") { TextField(tv ? MetadataPostProcessor.sortKey("\(auto.showName), Season \(auto.season)") : "", text: extra(.sortAlbum)) }
            FieldRow("Sort Artist") { TextField(tv ? MetadataPostProcessor.sortKey(auto.showName) : "", text: extra(.sortArtist)) }
            FieldRow("Sort Album Artist") { TextField(tv ? MetadataPostProcessor.sortKey(auto.showName) : "", text: extra(.sortAlbumArtist)) }
            FieldRow("Sort Composer") { TextField("", text: extra(.sortComposer)) }
            HStack(spacing: 10) {
                FieldRow("Disc") { TextField("", text: extra(.discNumber)) }
                FieldRow("of") { TextField("", text: extra(.discCount)) }
            }
            HStack(spacing: 10) {
                FieldRow("Track") { TextField(tv ? String(auto.episode) : "", text: extra(.trackNumber)) }
                FieldRow("of") { TextField("", text: extra(.trackCount)) }
            }
            if tv {
                Toggle("Use DVD order", isOn: Binding(
                    get: { job.metadata[extra: .useDVDOrder] == "1" },
                    set: { job.metadata[extra: .useDVDOrder] = $0 ? "1" : "" }))
                HStack(spacing: 10) {
                    FieldRow("DVD Season") { TextField("", text: extra(.dvdSeason)) }
                    FieldRow("DVD Episode") { TextField("", text: extra(.dvdEpisode)) }
                }
                Text("With DVD order on, the file is tagged with the DVD season and episode numbers.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Leave a field empty to use what MangoFlicks fills in, shown in grey.")
                .font(.caption).foregroundStyle(.secondary)
        }

        GlassSection("Advanced") {
            FieldRow("Content ID") { TextField(job.metadata.tmdbID.map(String.init) ?? "Number", text: extra(.contentID)) }
            if job.metadata.kind == .tvShow {
                FieldRow("Episode ID") { TextField(job.metadata.episodeID, text: extra(.episodeID)) }
            }
            FieldRow("Genre ID") { TextField("Number", text: extra(.genreID)) }
            FieldRow("iTunes Account") { TextField("", text: extra(.account)) }
            FieldRow("Purchase Date") { TextField("YYYY-MM-DD", text: extra(.purchaseDate)) }
            FieldRow("Creation Date") { TextField("YYYY-MM-DD", text: extra(.creationDate)) }
            FieldRow("Copyright") { TextField("", text: extra(.copyright)) }
            FieldRow("Encoded by") { TextField("", text: extra(.encodedBy)) }
            FieldRow("Encoding Tool") { TextField("MangoFlicks", text: extra(.encodingTool)) }
            FieldRow("XID") { TextField("", text: extra(.xid)) }
            FieldRow("Tags") { PeopleField(text: extra(.finderTags), placeholder: "Finder tags for the new file") }
        }

    }
}

/// The All Tags sheet opened from the Info panel.
struct AllTagsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var job: ConversionJob

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("All Tags").font(.headline)
                Text(job.tileTitle).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 22).padding(.vertical, 14)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) { ExtraTagsSections(job: job) }
                    .padding(22)
            }
            .environment(\.flatSections, true)
            .textFieldStyle(.roundedBorder)
            Divider()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: 460, height: 620)
    }
}

/// Film, TV Show, Home Video… as pills: the chosen one is an ink dome.
struct KindPills: View {
    @Binding var metadata: VideoMetadata
    @State private var editing = false

    private var custom: String { metadata[extra: .customKind] }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FlowRow(spacing: 6) {
                ForEach(MediaKind.allCases) { k in
                    Button(k == .movie ? "Film" : k.rawValue) {
                        metadata.kind = k
                        metadata[extra: .customKind] = ""
                    }
                    .buttonStyle(TactileButtonStyle(kind: k == metadata.kind && custom.isEmpty ? .ink : .raised))
                    .controlSize(.small)
                }
                if !custom.isEmpty {
                    Button(custom) { editing = true }
                        .buttonStyle(TactileButtonStyle(kind: .ink))
                        .controlSize(.small)
                        .help("Your own kind, filed in the TV app as \(metadata.kind == .movie ? "Film" : metadata.kind.rawValue)")
                }
                Button { editing = true } label: { Label("Custom…", systemImage: "plus") }
                    .buttonStyle(TactileButtonStyle(kind: .raised))
                    .controlSize(.small)
                    .help("Give this video a kind of your own, such as Documentary or Concert")
                    .popover(isPresented: $editing, arrowEdge: .bottom) {
                        CustomKindEditor(metadata: $metadata)
                    }
            }
            if !custom.isEmpty {
                Text("Filed in the TV app as \(metadata.kind == .movie ? "a film" : metadata.kind.rawValue.lowercased()).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Type a kind label of your own and choose which built-in kind it's filed under.
struct CustomKindEditor: View {
    @Binding var metadata: VideoMetadata
    @Environment(\.dismiss) private var dismiss
    @State private var label = ""
    @State private var base = MediaKind.movie
    @AppStorage(CustomKinds.key) private var savedRaw = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Custom kind").font(.headline)
            TextField("e.g. Documentary, Concert, Short Film", text: $label)
                .textFieldStyle(.roundedBorder)
                .onSubmit(apply)
            Picker("Filed in the TV app as", selection: $base) {
                ForEach(MediaKind.allCases) { Text($0 == .movie ? "Film" : $0.rawValue).tag($0) }
            }
            let saved = CustomKinds.list(savedRaw)
            if !saved.isEmpty {
                Text("Used before").font(.caption).foregroundStyle(.secondary)
                FlowRow(spacing: 5) {
                    ForEach(saved, id: \.label) { k in
                        Button(k.label) { label = k.label; base = k.base }
                            .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }
            Text("The TV app only knows its own kinds, so the video is filed under the one you pick. Your label is shown in MangoFlicks, written into the file, and can be used in file names as {Kind}.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if !metadata[extra: .customKind].isEmpty {
                    Button("Remove Custom Kind") { metadata[extra: .customKind] = ""; dismiss() }
                }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Use") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(label.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(16)
        .frame(width: 340)
        .onAppear {
            label = metadata[extra: .customKind]
            base = metadata.kind
        }
    }

    private func apply() {
        let text = label.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        metadata.kind = base
        metadata[extra: .customKind] = text
        CustomKinds.remember(text, base: base)
        dismiss()
    }
}

/// Custom kinds used before, offered again in the editor.
enum CustomKinds {
    static let key = "customKinds"
    struct Entry { let label: String; let base: MediaKind }

    static func list(_ raw: String) -> [Entry] {
        raw.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t").map(String.init)
            guard parts.count == 2, let base = MediaKind(rawValue: parts[1]) else { return nil }
            return Entry(label: parts[0], base: base)
        }
    }

    static func remember(_ label: String, base: MediaKind) {
        var lines = (UserDefaults.standard.string(forKey: key) ?? "").split(separator: "\n").map(String.init)
        lines.removeAll { $0.hasPrefix(label + "\t") }
        lines.insert(label + "\t" + base.rawValue, at: 0)
        UserDefaults.standard.set(lines.prefix(12).joined(separator: "\n"), forKey: key)
    }
}

/// Lays its children out in rows, wrapping when a row is full.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { y += rowHeight + spacing; x = 0; rowHeight = 0 }
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: min(widest, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { y += rowHeight + spacing; x = bounds.minX; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}

/// The magnifying glass beside a title: opens the search window, which starts searching for what's typed.
struct SearchButton: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob
    let shortcut: Bool

    var body: some View {
        let button = Button { store.matchPickerJob = job } label: { Image(systemName: "magnifyingglass") }
            .buttonStyle(.borderless)
            .help("Search for this title (⌘F)")
        if shortcut { button.keyboardShortcut("f") } else { button }
    }
}

/// Drag-and-drop artwork well with buttons to browse online variations or pick a file.
struct ArtworkWell: View {
    @Environment(QueueStore.self) private var store
    @Bindable var job: ConversionJob
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "webp", "tif", "tiff"]

    var body: some View {
        GlassSection("Artwork", trailing: {
            Text(artStyleName).font(.caption).foregroundStyle(.secondary)
        }) {
            ArtworkView(url: job.metadata.posterURL, kind: job.metadata.kind)
                .frame(height: 210)
                .frame(maxWidth: .infinity)
                .artworkDrop(job, cornerRadius: 10)
                .help("Drop an image file, or an image dragged from your browser, to use it as the artwork")
            HStack {
                Button {
                    store.artworkBrowserJob = job
                } label: {
                    Label("Browse Variations…", systemImage: "photo.on.rectangle.angled")
                }
                .disabled(job.metadata.tmdbID == nil && job.metadata.tvdbID == nil)
                Button("Choose File…") { chooseFile() }
                Spacer()
                if job.metadata.posterURL != nil {
                    Button { job.metadata.artworkURL = nil; job.metadata.ownArtworkURL = nil } label: { Image(systemName: "trash") }
                        .help("Remove the artwork")
                }
            }
            .controlSize(.small)
            .glassButton()
        }
    }

    private var artStyleName: String {
        job.metadata.kind == .tvShow ? AppSettings.tvArtStyle.label : AppSettings.movieArtStyle.label
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = "Choose an image to use as the artwork"
        if panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url) { ArtworkStore.use(image: image, file: url, for: job) }
    }
}

// MARK: - Output

struct OutputInspector: View {
    @Bindable var job: ConversionJob
    @AppStorage(AppSettings.Key.useHardware) private var useHardware = true
    @AppStorage(AppSettings.Key.remoteTVFolder) private var remoteFolder = ""
    @AppStorage(AppSettings.Key.deinterlace) private var deinterlace = DeinterlaceMode.automatic.rawValue
    @AppStorage(RecentDestinations.key) private var recentRaw = ""
    @AppStorage(DestinationStore.key + ".changed") private var destChanged = ""

    private var fileExtension: String { job.probe?.video == nil && job.probe != nil ? "m4a" : "m4v" }

    private var outputURL: URL {
        if case .done(let url) = job.status { return url }
        return job.effectiveFolder.appendingPathComponent(job.metadata.outputBaseName + "." + fileExtension)
    }

    var body: some View {
        GlassSection("General") {
            FieldRow("Preset") {
                Picker("Preset", selection: $job.presetOverride) {
                    Text("Default: \(AppSettings.preset.label)").tag(ConversionPreset?.none)
                    Divider()
                    ForEach(ConversionPreset.allCases) { Text($0.label).tag(Optional($0)) }
                }
                .labelsHidden()
            }
            .disabled(job.mode != .convert)
            FieldRow("Destination") { destinationMenu }
            FieldRow("File name") {
                HStack(spacing: 6) {
                    TextField(job.metadata.automaticBaseName, text: Binding(
                        get: { job.metadata.customFileName ?? "" },
                        set: { job.metadata.customFileName = $0.isEmpty ? nil : $0 }
                    ))
                    Text(".\(fileExtension)").foregroundStyle(Theme.inkMuted)
                }
            }
            Toggle("Move original to Trash when done", isOn: $job.trashOriginal)
                .help("Only after the new file has been checked to be complete. MangoFlicks never empties the Trash, so you can put it back.")
        }

        GlassSection("TV") {
            Toggle("Add to the TV app on this Mac", isOn: $job.addToTV)
            Toggle("Add to the TV app on another Mac", isOn: $job.addToRemoteTV)
                .disabled(remoteFolder.isEmpty)
            if remoteFolder.isEmpty {
                Text("Set the other Mac's shared folder in Settings › TV App.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }

        GlassSection("Details") {
            FieldRow("Input") { PathBar(url: job.sourceURL) }
            FieldRow(job.isFinished ? "Output" : "Output (when done)") { PathBar(url: outputURL) }
            if let probe = job.probe {
                FieldRow("Source") { Text(probe.sourceSummary).font(.callout) }
            }
        }

        GlassSection("Conversion") {
            Picker("Mode", selection: $job.mode) {
                ForEach(ProcessingMode.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .pickerStyle(.radioGroup)
            Text(job.mode.explanation).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Text(job.effectivePreset.explanation).font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Toggle("Use hardware encoding (faster)", isOn: $useHardware)
                .disabled(job.mode != .convert)
            if job.probe?.video != nil {
                FieldRow("Deinterlace") {
                    Picker("Deinterlace", selection: $job.deinterlaceOverride) {
                        Text("Default: \((DeinterlaceMode(rawValue: deinterlace) ?? .automatic).label)").tag(DeinterlaceMode?.none)
                        Divider()
                        ForEach(DeinterlaceMode.allCases) { Text($0.label).tag(Optional($0)) }
                    }
                    .labelsHidden()
                }
                .disabled(job.mode != .convert)
                if let hdr = job.hdr {
                    FieldRow("HDR") {
                        HStack { VideoBadges(job: job) }
                    }
                    Text(hdrExplanation(hdr))
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// The destination menu: the default for this kind, saved destinations, folders used recently, and Choose….
    private var destinationMenu: some View {
        let _ = destChanged
        let fallback = DestinationStore.defaultFolder(for: job.metadata.kind)
        let saved = DestinationStore.all
        let savedPaths = Set(saved.map { $0.url.standardizedFileURL.path })
        let recents = RecentDestinations.list(recentRaw).filter {
            $0.path != fallback.standardizedFileURL.path && !savedPaths.contains($0.path)
        }
        let defaultName = DestinationStore.name(for: fallback) ?? fallback.lastPathComponent
        return VStack(alignment: .leading, spacing: 4) {
            Picker("Destination", selection: Binding<String>(
                get: { job.destinationOverride?.standardizedFileURL.path ?? "" },
                set: { value in
                    if value == "choose" { chooseFolder() }
                    else if value.isEmpty { job.destinationOverride = nil }
                    else {
                        let url = URL(fileURLWithPath: value, isDirectory: true)
                        job.destinationOverride = url
                        RecentDestinations.add(url)
                    }
                }
            )) {
                Label("\(defaultName) (default)", systemImage: "folder").tag("")
                if !saved.isEmpty {
                    Section("Saved") {
                        ForEach(saved) { d in
                            Label(d.name, systemImage: d.exists ? (VolumeInfo.isNetwork(d.url) ? "network" : "folder") : "exclamationmark.triangle")
                                .tag(d.url.standardizedFileURL.path)
                        }
                    }
                }
                if let custom = job.destinationOverride?.standardizedFileURL,
                   !recents.contains(custom), !savedPaths.contains(custom.path) {
                    Label(custom.lastPathComponent, systemImage: "folder").tag(custom.path)
                }
                if !recents.isEmpty {
                    Section("Recent") {
                        ForEach(recents, id: \.path) { url in
                            Label(url.lastPathComponent, systemImage: VolumeInfo.isNetwork(url) ? "network" : "folder")
                                .tag(url.path)
                        }
                    }
                }
                Divider()
                Text("Choose…").tag("choose")
            }
            .labelsHidden()
            .help(job.effectiveDestination.path)
            if !VolumeInfo.isReachable(job.effectiveDestination) {
                Label("This folder's drive isn't connected. Connect it, or choose another folder.", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func hdrExplanation(_ hdr: HDRInfo) -> String {
        switch hdr.format {
        case .hdr10, .hlg:
            return "Kept: copied as it is, or re-encoded as HEVC 10-bit with its colour information (even if the preset says H.264)."
        case .dolbyVision:
            if hdr.isDVProfile7 {
                return "Profile 7 (dual layer, from Blu-ray) doesn't play in the TV app, so only its HDR10 base layer is kept."
            }
            if hdr.isDVProfile5 {
                return "Kept when the video is copied as it is. Resizing, burning in or deinterlacing re-encodes it, which can shift the colours."
            }
            return "Kept when the video is copied as it is; a re-encode keeps the HDR10 or HLG picture underneath."
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = job.effectiveDestination
        panel.message = "Choose where to save this video"
        if panel.runModal() == .OK, let url = panel.url {
            job.destinationOverride = url
            RecentDestinations.add(url)
        }
    }
}

// MARK: - Tracks

struct TracksInspector: View {
    @Environment(QueueStore.self) private var store
    @Bindable var job: ConversionJob
    @State private var targeted = false

    var body: some View {
        if let v = job.probe?.video {
            GlassSection("Video") {
                Label("\(v.codec.uppercased()) · \(v.width ?? 0)×\(v.height ?? 0)\(v.isTenBit ? " · 10-bit" : "")",
                      systemImage: "film")
                    .font(.callout)
                if job.hdr != nil || job.interlaced {
                    HStack(spacing: 6) { VideoBadges(job: job) }
                }
                if let hdr = job.hdr, hdr.masterDisplay != nil || hdr.maxCLL != nil {
                    Text("Mastering display and light levels are carried over\(hdr.maxCLL.map { " (MaxCLL, MaxFALL: \($0))" } ?? "").")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }

        GlassSection("Audio") {
            if job.audio.isEmpty {
                Text("No audio tracks").font(.callout).foregroundStyle(.secondary)
            }
            ForEach($job.audio) { $track in
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $track.include) {
                        Text("\(Languages.name(track.language)) · \(track.codec.uppercased()) · \(channelName(track.channels))")
                            .font(.callout)
                    }
                    if track.include {
                        HStack {
                            LanguagePicker(code: $track.language)
                            if track.channels > 2 {
                                Toggle("Keep 5.1 surround", isOn: $track.surround).font(.caption)
                            }
                        }
                        .padding(.leading, 20)
                        HStack(spacing: 8) {
                            Image(systemName: "speaker.wave.2").foregroundStyle(.secondary)
                            Slider(value: $track.gain, in: -12...12, step: 1)
                            Text(track.gain == 0 ? "As is" : String(format: "%+.0f dB", track.gain))
                                .font(.caption).monospacedDigit().frame(width: 44, alignment: .trailing)
                        }
                        .padding(.leading, 20)
                        .help("Make this track louder or quieter. Any change re-encodes the sound.")
                        if track.id != job.audio.first(where: \.include)?.id {
                            Button("Play This Track First") {
                                if let i = job.audio.firstIndex(where: { $0.id == track.id }) {
                                    let t = job.audio.remove(at: i)
                                    job.audio.insert(t, at: 0)
                                }
                            }
                            .buttonStyle(.link).font(.caption)
                            .padding(.leading, 20)
                            .help("The first track is the one the TV app plays unless you pick another")
                        }
                    }
                }
                if track.id != job.audio.last?.id { Divider() }
            }
        }

        GlassSection("Subtitles", trailing: {
            Menu {
                Button("Add Subtitle File…") { addFiles() }
                Button("Search Online…") { store.subtitleSearchJob = job }
                Button("Create with AI…") { store.aiSubtitlesJob = job }
                Button("Study Subtitles…") { store.studySubtitlesJob = job }
            } label: {
                Image(systemName: "plus")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }) {
            if job.subtitles.isEmpty {
                Text("No subtitles yet. Drop .srt, .ass, .vtt or .sup files here, or search online.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach($job.subtitles) { $track in
                SubtitleRow(track: $track,
                            setDefault: { setDefault(track.id) },
                            setBurnIn: { on in setBurnIn(track.id, on) },
                            remove: { job.subtitles.removeAll { $0.id == track.id } })
                if track.id != job.subtitles.last?.id { Divider() }
            }
            HStack {
                Button("Add File…") { addFiles() }
                Button {
                    store.subtitleSearchJob = job
                } label: {
                    Label("Search Online…", systemImage: "magnifyingglass")
                }
            }
            .controlSize(.small)
            .glassButton()
            HStack {
                Button {
                    store.aiSubtitlesJob = job
                } label: {
                    Label("Create with AI…", systemImage: "waveform.badge.mic")
                }
                .disabled(job.audio.isEmpty)
                Button {
                    store.studySubtitlesJob = job
                } label: {
                    Label("Study…", systemImage: "character.book.closed")
                }
                .disabled(job.subtitles.allSatisfy(\.isImageBased))
            }
            .controlSize(.small)
            .glassButton()
        }
        .overlay {
            if targeted {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 5]))
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let subs = urls.filter { SubtitleTrack.fileExtensions.contains($0.pathExtension.lowercased()) }
            guard !subs.isEmpty else { return false }
            job.addSubtitleFiles(subs)
            return true
        } isTargeted: { targeted = $0 }
    }

    private func channelName(_ n: Int) -> String {
        switch n {
        case 1: return "Mono"
        case 2: return "Stereo"
        case 6: return "5.1"
        case 8: return "7.1"
        default: return "\(n) ch"
        }
    }

    private func setDefault(_ id: UUID) {
        for i in job.subtitles.indices {
            job.subtitles[i].isDefault = job.subtitles[i].id == id ? !job.subtitles[i].isDefault : false
        }
    }

    /// Only one subtitle track can be burned into the picture.
    private func setBurnIn(_ id: UUID, _ on: Bool) {
        for i in job.subtitles.indices {
            job.subtitles[i].burnIn = on && job.subtitles[i].id == id
            if job.subtitles[i].burnIn { job.subtitles[i].include = true }
        }
    }

    private func addFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = SubtitleTrack.fileExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = true
        panel.directoryURL = job.sourceURL.deletingLastPathComponent()
        panel.message = "Choose subtitle files (.srt, .ass, .ssa, .vtt or .sup)"
        if panel.runModal() == .OK { job.addSubtitleFiles(panel.urls) }
    }
}

struct SubtitleRow: View {
    @Binding var track: SubtitleTrack
    let setDefault: () -> Void
    let setBurnIn: (Bool) -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle(isOn: $track.include) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(track.title.isEmpty ? Languages.name(track.language) : track.title)
                            .font(.callout)
                        Text(track.sourceLabel).font(.caption2).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .help(track.sourceLabel)
                    }
                }
                Spacer()
                if case .file = track.source {
                    Button(action: remove) { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                        .help("Remove this subtitle file")
                }
            }
            if track.include {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        LanguagePicker(code: $track.language)
                        TextField("Name", text: $track.title).controlSize(.small)
                    }
                    if track.isImageBased {
                        Picker("Picture subtitles", selection: pictureMode) {
                            if track.canOCR { Text("Convert to text (OCR)").tag(PictureMode.ocr) }
                            Text("Burn into the picture").tag(PictureMode.burnIn)
                            Text("Leave out").tag(PictureMode.leaveOut)
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .fixedSize()
                    }
                    HStack(spacing: 12) {
                        Toggle("Default", isOn: Binding(get: { track.isDefault }, set: { _ in setDefault() }))
                            .disabled(track.burnIn || (track.isImageBased && !track.willOCR))
                        Toggle("Forced", isOn: $track.isForced)
                            .disabled(track.burnIn || (track.isImageBased && !track.willOCR))
                        if !track.isImageBased {
                            Toggle("Burn in", isOn: Binding(get: { track.burnIn }, set: { setBurnIn($0) }))
                        }
                    }
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    if case .file = track.source {
                        Toggle("Match the timing to the film's speech", isOn: $track.fitTiming)
                            .toggleStyle(.checkbox)
                            .font(.caption)
                            .help("Subtitles made for another release can run early or late. MangoFlicks listens to the film and corrects them when it converts.")
                    }
                    if track.isImageBased {
                        Text(pictureMode.wrappedValue.explanation)
                            .font(.caption2).foregroundStyle(pictureMode.wrappedValue == .leaveOut ? .orange : .secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.leading, 20)
            }
        }
    }
}

/// What happens to a picture-based (PGS, VobSub, DVB) subtitle track.
enum PictureMode: Hashable {
    case ocr, burnIn, leaveOut
    var explanation: String {
        switch self {
        case .ocr: return "Read into a text track with OCR while the video is converted (“Reading subtitles…”). Check the result: OCR can misread the odd word."
        case .burnIn: return "Drawn into the picture, so it's always on. Needs a re-encode."
        case .leaveOut: return "Picture subtitles can't go into an .m4v as they are, so this track is left out."
        }
    }
}

extension SubtitleRow {
    var pictureMode: Binding<PictureMode> {
        Binding(
            get: { track.burnIn ? .burnIn : (track.ocr && track.canOCR ? .ocr : .leaveOut) },
            set: { mode in
                switch mode {
                case .ocr:
                    track.ocr = true
                    if track.burnIn { setBurnIn(false) }
                case .burnIn:
                    track.ocr = false
                    setBurnIn(true)
                case .leaveOut:
                    track.ocr = false
                    if track.burnIn { setBurnIn(false) }
                }
            }
        )
    }
}

struct LanguagePicker: View {
    @Binding var code: String

    var body: some View {
        Picker("Language", selection: $code) {
            if !Languages.common.contains(code) { Text(Languages.name(code)).tag(code) }
            ForEach(Languages.common, id: \.self) { Text(Languages.name($0)).tag($0) }
        }
        .labelsHidden()
        .controlSize(.small)
        .frame(maxWidth: 140)
    }
}

// MARK: - Chapters

struct ChaptersInspector: View {
    @Bindable var job: ConversionJob

    private var duration: Double { job.probe?.duration ?? 0 }

    var body: some View {
        GlassSection("Chapters", trailing: {
            Menu {
                Button("Add Chapter") { add() }
                Divider()
                ForEach([5, 10, 15], id: \.self) { mins in
                    Button("Make a Chapter Every \(mins) Minutes") { generate(every: Double(mins) * 60) }
                }
                Divider()
                Button("Import Chapters…") { importChapters() }
                Button("Export Chapters…") { ChapterFile.export(job.chapters, name: job.metadata.outputBaseName) }
                    .disabled(job.chapters.isEmpty)
                Button("Number All Titles") {
                    for i in job.chapters.indices { job.chapters[i].title = "Chapter \(i + 1)" }
                    job.chaptersEdited = true
                }
                .disabled(job.chapters.isEmpty)
                Divider()
                Button("Remove All Chapters", role: .destructive) {
                    job.chapters = []
                    job.chaptersEdited = true
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }) {
            if job.chapters.isEmpty {
                Text("This video has no chapters. Add them here and they'll show in the TV app.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ForEach(Array(job.chapters.enumerated()), id: \.element.id) { index, chapter in
                ChapterRow(number: index + 1, chapter: chapter) { updated in
                    if let i = job.chapters.firstIndex(where: { $0.id == chapter.id }) {
                        job.chapters[i] = updated
                        job.chapters.sort { $0.start < $1.start }
                        job.chaptersEdited = true
                    }
                } remove: {
                    job.chapters.removeAll { $0.id == chapter.id }
                    job.chaptersEdited = true
                }
            }
            Button {
                add()
            } label: {
                Label("Add Chapter", systemImage: "plus")
            }
            .controlSize(.small)
            .glassButton()
        }
    }

    private func importChapters() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.message = "Choose a chapter list: one “0:05:00 Title” per line, or an OGM chapters file"
        guard panel.runModal() == .OK, let url = panel.url,
              let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        let marks = ChapterFile.parse(text)
        guard !marks.isEmpty else { return }
        job.chapters = marks.filter { duration <= 0 || $0.start < duration }
        job.chaptersEdited = true
    }

    private func add() {
        let last = job.chapters.last?.start ?? -300
        var start = last + 300
        if duration > 0 { start = min(start, max(0, duration - 1)) }
        job.chapters.append(ChapterMark(start: max(0, start), title: "Chapter \(job.chapters.count + 1)"))
        job.chapters.sort { $0.start < $1.start }
        job.chaptersEdited = true
    }

    private func generate(every step: Double) {
        guard duration > 0 else { return }
        job.chapters = stride(from: 0.0, to: duration, by: step).enumerated().map {
            ChapterMark(start: $0.element, title: "Chapter \($0.offset + 1)")
        }
        job.chaptersEdited = true
    }
}

struct ChapterRow: View {
    let number: Int
    let chapter: ChapterMark
    let update: (ChapterMark) -> Void
    let remove: () -> Void
    @State private var time = ""
    @State private var title = ""

    var body: some View {
        HStack(spacing: 6) {
            Text("\(number)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 20)
            TextField("0:00:00", text: $time)
                .font(.callout.monospacedDigit())
                .frame(width: 78)
                .onSubmit(commit)
            TextField("Title", text: $title)
                .onSubmit(commit)
            Button(action: remove) { Image(systemName: "minus.circle") }
                .buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .onAppear { time = chapter.timecode; title = chapter.title }
        .onChange(of: chapter) { _, c in time = c.timecode; title = c.title }
        .onChange(of: title) { _, _ in if title != chapter.title { commitTitle() } }
    }

    private func commit() {
        var c = chapter
        if let t = ChapterMark.parse(time) { c.start = t } else { time = chapter.timecode }
        c.title = title
        update(c)
    }

    private func commitTitle() {
        var c = chapter
        c.title = title
        update(c)
    }
}

// MARK: - Preview drawer (left)

struct PreviewDrawer: View {
    @Environment(QueueStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Preview", systemImage: "play.rectangle").font(.title3.weight(.semibold))
                .padding(.horizontal, 6)
            if let job = store.selectedJob {
                PreviewPlayer(job: job).id(job.id)
            } else {
                ContentUnavailableView("No Video Selected", systemImage: "play.rectangle",
                                       description: Text("Select a video to preview it."))
                    .frame(maxHeight: .infinity)
            }
        }
        .padding(12)
    }
}

struct PreviewPlayer: View {
    let job: ConversionJob
    @State private var player: AVPlayer?
    @State private var playable = false
    @State private var checked = false
    @State private var position: Double = 0.2
    @State private var frame: URL?
    @State private var loadingFrame = false

    private var url: URL {
        if case .done(let out) = job.status { return out }
        return job.sourceURL
    }
    private var duration: Double { job.probe?.duration ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black)
                if playable, let player {
                    PlayerView(player: player)
                } else if let frame {
                    RemoteImage(url: frame).aspectRatio(contentMode: .fit)
                } else if checked {
                    Image(systemName: "film").font(.largeTitle).foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
                if loadingFrame { ProgressView().controlSize(.small) }
            }
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

            if !playable && checked && duration > 0 {
                VStack(alignment: .leading, spacing: 4) {
                    Slider(value: $position, in: 0...1) { editing in
                        if !editing { Task { await loadFrame() } }
                    }
                    HStack {
                        Text(timecode(position * duration)).monospacedDigit()
                        Spacer()
                        Text("Frame preview (this format can't play directly)")
                    }
                    .font(.caption2).foregroundStyle(.secondary)
                }
            }

            GlassSection(isOutput ? "Converted File" : "Source") {
                Text(url.lastPathComponent).font(.callout).lineLimit(2)
                if let probe = job.probe { Text(probe.sourceSummary).font(.caption).foregroundStyle(.secondary) }
                Button(isOutput ? "Show in Finder" : "Show Original in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .controlSize(.small)
                .glassButton()
            }

            if !job.chapters.isEmpty {
                GlassSection("Jump to Chapter") {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(job.chapters) { c in
                                Button {
                                    seek(to: c.start)
                                } label: {
                                    HStack {
                                        Text(c.timecode).monospacedDigit().foregroundStyle(.secondary)
                                        Text(c.title).lineLimit(2)
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .font(.callout)
                            }
                        }
                    }
                    .frame(maxHeight: 220)
                }
            }
            Spacer(minLength: 0)
        }
        .task(id: url) { await load() }
        .onDisappear { player?.pause() }
    }

    private var isOutput: Bool {
        if case .done = job.status { return true }
        return false
    }

    private func load() async {
        checked = false
        let asset = AVURLAsset(url: url)
        let ok = (try? await asset.load(.isPlayable)) ?? false
        playable = ok
        if ok {
            player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
        } else {
            player = nil
            await loadFrame()
        }
        checked = true
    }

    private func loadFrame() async {
        guard duration > 0 else { frame = job.thumbnailURL; return }
        loadingFrame = true
        frame = await Thumbnailer.frame(of: job.sourceURL, at: position * duration, width: 960) ?? frame
        loadingFrame = false
    }

    private func seek(to seconds: Double) {
        if let player, playable {
            player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        } else if duration > 0 {
            position = min(1, seconds / duration)
            Task { await loadFrame() }
        }
    }

    private func timecode(_ s: Double) -> String {
        let t = Int(s)
        return String(format: "%d:%02d:%02d", t / 3600, (t % 3600) / 60, t % 60)
    }
}

/// AVPlayerView wrapped directly. SwiftUI's own VideoPlayer (from _AVKit_SwiftUI) crashed at launch
/// on macOS 27.2, so the classic AppKit player view is used instead.
struct PlayerView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .floating
        view.showsFullScreenToggleButton = true
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}


/// Age rating, from the ratings the TV app knows for the rating's country.
struct RatingPicker: View {
    @Bindable var job: ConversionJob

    var body: some View {
        let tv = job.metadata.kind == .tvShow
        let country = job.metadata.ratingCountry ?? RatingTable.homeCountry
        let labels = RatingTable.entries(country, tv: tv).map(\.label)
        Picker("", selection: Binding(
            get: { job.metadata.rating ?? "" },
            set: { job.metadata.rating = $0.isEmpty ? nil : $0; job.metadata.ratingCountry = $0.isEmpty ? nil : country }
        )) {
            Text("None").tag("")
            ForEach(Array(Set(labels)).sorted { labels.firstIndex(of: $0)! < labels.firstIndex(of: $1)! }, id: \.self) {
                Text($0).tag($0)
            }
        }
        .labelsHidden()
        .help("Rating for \(Locale.current.localizedString(forRegionCode: country) ?? country). Filled in when the film or show is looked up.")
    }
}


/// Folders chosen as a destination lately, newest first, for the Destination menu.
enum RecentDestinations {
    static let key = "recentDestinations"

    static func list(_ raw: String) -> [URL] {
        raw.split(separator: "\n").map { URL(fileURLWithPath: String($0), isDirectory: true).standardizedFileURL }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    static func add(_ url: URL) {
        let path = url.standardizedFileURL.path
        var paths = (UserDefaults.standard.string(forKey: key) ?? "").split(separator: "\n").map(String.init)
        paths.removeAll { $0 == path }
        paths.insert(path, at: 0)
        UserDefaults.standard.set(paths.prefix(8).joined(separator: "\n"), forKey: key)
    }
}

/// A file's name and the folder it's in. Click it to show the file (or its folder) in Finder.
struct PathBar: View {
    let url: URL

    private var folder: String {
        (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
    }

    var body: some View {
        Button {
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } else {
                NSWorkspace.shared.open(url.deletingLastPathComponent())
            }
        } label: {
            HStack(alignment: .top, spacing: 8) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: FileManager.default.fileExists(atPath: url.path)
                                                       ? url.path : url.deletingLastPathComponent().path))
                    .resizable().frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent).font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(folder).font(.caption).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                        .help(url.path)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Show in Finder: \(url.path)")
    }
}


/// Names as tokens, like Mail's address field. Stored as a comma-separated list.
struct PeopleField: NSViewRepresentable {
    @Binding var text: String
    var placeholder = ""

    func makeNSView(context: Context) -> NSTokenField {
        let field = NSTokenField()
        field.tokenStyle = .rounded
        field.tokenizingCharacterSet = CharacterSet(charactersIn: ",")
        field.placeholderString = placeholder
        field.font = .systemFont(ofSize: NSFont.systemFontSize)
        field.cell?.wraps = true
        field.cell?.isScrollable = false
        field.lineBreakMode = .byWordWrapping
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTokenField, context: Context) {
        context.coordinator.parent = self
        let names = Self.names(text)
        if (field.objectValue as? [String]) != names, field.currentEditor() == nil {
            field.objectValue = names
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTokenField, context: Context) -> CGSize? {
        let width = proposal.width ?? 240
        let height = nsView.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: 10_000)).height ?? 22
        return CGSize(width: width, height: max(22, height))
    }

    static func names(_ text: String) -> [String] {
        text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    final class Coordinator: NSObject, NSTokenFieldDelegate {
        var parent: PeopleField
        init(parent: PeopleField) { self.parent = parent }

        func controlTextDidChange(_ note: Notification) { push(note) }
        func controlTextDidEndEditing(_ note: Notification) { push(note) }

        private func push(_ note: Notification) {
            guard let field = note.object as? NSTokenField else { return }
            let names = (field.objectValue as? [Any] ?? []).compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            let joined = names.joined(separator: ", ")
            if joined != parent.text { parent.text = joined }
            field.invalidateIntrinsicContentSize()
        }
    }
}


/// The HD flag the TV app shows (SD, HD, 4K…). Automatic follows the output height.
enum DefinitionTag: String, CaseIterable {
    case sd = "0", hd720 = "1", hd1080 = "2", uhd = "3"
    var label: String {
        switch self {
        case .sd: return "SD"
        case .hd720: return "HD 720p"
        case .hd1080: return "HD 1080p"
        case .uhd: return "4K"
        }
    }
    static func automaticLabel(_ job: ConversionJob) -> String {
        guard let h = job.probe?.video?.height else { return "from the video" }
        return (h >= 2000 ? uhd : h >= 1000 ? hd1080 : h >= 700 ? hd720 : sd).label
    }
}

/// Five stars, written as the file's rating. Click the current star again to clear it.
struct StarRating: View {
    @Binding var value: String

    var body: some View {
        let stars = Int(value) ?? 0
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { n in
                Button {
                    value = stars == n ? "" : String(n)
                } label: {
                    Image(systemName: n <= stars ? "star.fill" : "star")
                        .foregroundStyle(n <= stars ? Theme.mango : Theme.inkMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 14))
    }
}

/// Chapter lists as text: "0:05:00 Title" lines, or the OGM CHAPTER01= / CHAPTER01NAME= format.
enum ChapterFile {
    static func seconds(_ t: String) -> Double? {
        let parts = t.split(separator: ":").map { Double($0.replacingOccurrences(of: ",", with: ".")) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }.reduce(0) { $0 * 60 + $1 }
    }

    static func parse(_ text: String) -> [ChapterMark] {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        // OGM: CHAPTER01=00:00:00.000 then CHAPTER01NAME=Title
        if lines.contains(where: { $0.uppercased().hasPrefix("CHAPTER") && $0.contains("=") }) {
            var times: [String: Double] = [:], names: [String: String] = [:]
            for line in lines {
                let kv = line.split(separator: "=", maxSplits: 1).map(String.init)
                guard kv.count == 2 else { continue }
                let key = kv[0].uppercased()
                if key.hasSuffix("NAME") { names[String(key.dropLast(4))] = kv[1] }
                else if let t = seconds(kv[1]) { times[key] = t }
            }
            return times.keys.sorted().map { k in ChapterMark(start: times[k]!, title: names[k] ?? "") }
                .sorted { $0.start < $1.start }
        }
        var marks: [ChapterMark] = []
        for line in lines {
            let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
            guard let t = seconds(parts[0]) else { continue }
            let title = parts.count > 1 ? parts[1].trimmingCharacters(in: CharacterSet(charactersIn: " -\t")) : ""
            marks.append(ChapterMark(start: t, title: title.isEmpty ? "Chapter \(marks.count + 1)" : title))
        }
        return marks.sorted { $0.start < $1.start }
    }

    static func export(_ marks: [ChapterMark], name: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = name + " chapters.txt"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let text = marks.map { "\($0.timecode) \($0.title)" }.joined(separator: "\n") + "\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}
