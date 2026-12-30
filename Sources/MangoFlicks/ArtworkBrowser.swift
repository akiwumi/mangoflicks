import SwiftUI

/// Preview window that fetches poster and landscape variations from TMDb and TheTVDB
/// (and can open a web image search). Opened for one of several selected videos, the choice applies to all of them.
struct ArtworkBrowser: View {
    @Environment(QueueStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let job: ConversionJob
    /// The main window's undo manager: the sheet's own goes away with the sheet.
    let undo: UndoManager?
    @State private var options: [ArtworkOption] = []
    @State private var kind: ArtworkKind = .poster
    @State private var selected: ArtworkOption?
    @State private var loading = true
    @State private var error: String?
    @State private var language = "all"

    private var kinds: [ArtworkKind] {
        let found = ArtworkKind.allCases.filter { k in options.contains { $0.kind == k } }
        // With nothing found, still offer both shapes for the web search.
        return found.isEmpty ? [.poster, .landscape] : found
    }
    private var shown: [ArtworkOption] {
        options.filter { $0.kind == kind && (language == "all" || ($0.language ?? "none") == language) }
    }
    private var languages: [String] {
        Array(Set(options.filter { $0.kind == kind }.map { $0.language ?? "none" })).sorted()
    }
    private var targets: [ConversionJob] { store.targets(for: job) }
    private var name: String { job.metadata.kind == .tvShow ? job.metadata.showName : job.metadata.title }
    private var sources: String {
        let names = Array(Set(options.map(\.source))).sorted()
        return names.isEmpty ? "TMDb" : names.joined(separator: " and ")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(targets.count > 1 ? "One poster for \(targets.count) videos" : "Artwork for \(name)").font(.title3.weight(.semibold))
                    Text("\(targets.count > 1 ? "Artwork for \(name)" : "Variations") from \(sources). Landscape art suits the TV app's rows.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if kinds.count > 1 {
                    Picker("Style", selection: $kind) {
                        ForEach(kinds) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                Picker("Language", selection: $language) {
                    Text("All languages").tag("all")
                    ForEach(languages, id: \.self) { code in
                        Text(code == "none" ? "No text" : Languages.name(Languages.alpha3(code) ?? code)).tag(code)
                    }
                }
                .labelsHidden()
                .fixedSize()
            }
            .padding(16)

            HStack(spacing: 0) {
                grid
                preview.frame(width: 340)
            }
        }
        .frame(width: 980, height: 640)
        .background(AmbientBackground(url: selected?.thumbnailURL ?? job.backdropOrFrame))
        .task { await load() }
        .onChange(of: kind) { _, _ in language = "all"; selected = shown.first }
    }

    @ViewBuilder private var grid: some View {
        if loading {
            ProgressView("Searching for artwork…").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error {
            ContentUnavailableView(options.isEmpty && job.metadata.tmdbID == nil && job.metadata.tvdbID == nil ? "Not Matched Yet" : "Couldn't Load Artwork", systemImage: "photo.on.rectangle",
                                   description: Text(error))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if shown.isEmpty {
            ContentUnavailableView("No Artwork", systemImage: "photo",
                                   description: Text("TMDb has no images of this style. Try another style or search the web."))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: kind.isLandscape ? 200 : 120), spacing: 14)], spacing: 14) {
                    ForEach(shown) { option in
                        RemoteImage(url: option.thumbnailURL)
                            .aspectRatio(kind.isLandscape ? 16 / 9 : 2 / 3, contentMode: .fill)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(selected == option ? Color.accentColor : .clear, lineWidth: 3)
                            }
                            .shadow(color: .black.opacity(0.25), radius: 5, y: 3)
                            .onTapGesture { selected = option }
                            .onTapGesture(count: 2) { use(option) }
                    }
                }
                .padding(16)
            }
            .glassPanel(cornerRadius: 20)
            .padding([.leading, .bottom], 16)
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.black.opacity(0.2))
                if let selected {
                    RemoteImage(url: selected.thumbnailURL).aspectRatio(contentMode: .fit)
                } else {
                    Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                }
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            if let selected {
                Text("\(selected.width > 0 ? "\(selected.width) × \(selected.height) · " : "")\(selected.source)\(selected.language.map { " · \($0.uppercased())" } ?? "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button {
                if let selected { use(selected) }
            } label: {
                Label(targets.count > 1 ? "Use for All \(targets.count)" : "Use as Artwork", systemImage: "checkmark").frame(maxWidth: .infinity)
            }
            .glassButton(prominent: true)
            .disabled(selected == nil)
            Divider()
            Button {
                searchWeb()
            } label: {
                Label("Search the Web…", systemImage: "safari")
            }
            .glassButton()
            Text("Found a better image online? Drag it from your browser onto the poster in the details, or onto the film in the grid.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            HStack {
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction).glassButton()
            }
        }
        .controlSize(.large)
        .padding(16)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        var all: [ArtworkOption] = []
        var problems: [String] = []
        if job.metadata.tmdbID != nil, !AppSettings.tmdbKey.isEmpty {
            do { all += try await TMDbClient(key: AppSettings.tmdbKey).artwork(for: job.metadata) } catch { problems.append(error.localizedDescription) }
        }
        // TheTVDB adds more posters and backgrounds for TV shows.
        if job.metadata.kind == .tvShow, !AppSettings.tvdbKey.isEmpty {
            var tvdbID = job.metadata.tvdbID
            if tvdbID == nil, let tmdb = job.metadata.tmdbID, !AppSettings.tmdbKey.isEmpty {
                tvdbID = await TMDbClient(key: AppSettings.tmdbKey).tvdbID(forShow: tmdb)
                if let tvdbID { job.metadata.tvdbID = tvdbID }
            }
            if let tvdbID {
                do {
                    all += try await TVDBClient(key: AppSettings.tvdbKey)
                        .artwork(seriesID: tvdbID, season: job.metadata.season, episode: job.metadata.episode)
                } catch {
                    problems.append(error.localizedDescription)
                }
            }
        }
        options = all
        if all.isEmpty {
            error = problems.isEmpty ? "Match the video on TMDb or TheTVDB to see their posters, or press Search the Web… for portrait or landscape images." : problems.joined(separator: "\n")
            return
        }
        let preferred: ArtworkKind
        if job.metadata.kind == .tvShow {
            switch AppSettings.tvArtStyle {
            case .seasonPoster: preferred = .seasonPoster
            case .showPoster: preferred = .poster
            case .episodeStill: preferred = .episodeStill
            case .landscape: preferred = .landscape
            }
        } else {
            preferred = AppSettings.movieArtStyle == .landscape ? .landscape : .poster
        }
        kind = kinds.contains(preferred) ? preferred : (kinds.first ?? .poster)
        selected = shown.first
    }

    private func use(_ option: ArtworkOption) {
        store.usePoster(option, for: targets, undo: undo)
        dismiss()
    }

    private func searchWeb() {
        var q = name
        if job.metadata.kind == .tvShow { q += " season \(job.metadata.season)" } else if !job.metadata.year.isEmpty { q += " \(job.metadata.year)" }
        q += kind.isLandscape ? " landscape wallpaper" : " poster"
        var comps = URLComponents(string: "https://www.google.com/search")!
        comps.queryItems = [URLQueryItem(name: "q", value: q), URLQueryItem(name: "tbm", value: "isch")]
        if let url = comps.url { NSWorkspace.shared.open(url) }
    }
}

extension ArtworkOption {
    func url(size: String) -> URL { remoteURL ?? URL(string: TMDbClient.imageBase + size + path)! }
}
