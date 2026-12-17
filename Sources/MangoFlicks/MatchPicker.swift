import SwiftUI

/// Search TMDb (or TheTVDB for TV) and pick the right film or show for a video.
struct MatchPicker: View {
    @Environment(QueueStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let job: ConversionJob

    @State private var query = ""
    @State private var year = ""
    @State private var kind: MediaKind = .movie
    @State private var source: MetadataSource = .tmdb
    @State private var results: [TMDbCandidate] = []
    @State private var selected: TMDbCandidate.ID?
    @State private var isSearching = false
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose the right match")
                .font(.title2.bold())
            Text(job.sourceURL.lastPathComponent)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)

            HStack {
                Picker("", selection: $kind) {
                    Text("Film").tag(MediaKind.movie)
                    Text("TV Show").tag(MediaKind.tvShow)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 170)
                TextField(kind == .tvShow ? "Show name" : "Film title", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await search() } }
                TextField("Year", text: $year)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .onSubmit { Task { await search() } }
                Button("Search") { Task { await search() } }
            }
            if kind == .tvShow {
                HStack {
                    Text("Season \(job.metadata.season), episode \(job.metadata.episode). Change these in the details panel if they're wrong.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !AppSettings.tvdbKey.isEmpty && !AppSettings.tmdbKey.isEmpty {
                        Picker("Source", selection: $source) {
                            ForEach(MetadataSource.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                    }
                }
            }

            ZStack {
                List(results, selection: $selected) { candidate in
                    CandidateRow(candidate: candidate)
                        .tag(candidate.id)
                }
                .listStyle(.inset(alternatesRowBackgrounds: true))
                if isSearching {
                    ProgressView()
                } else if results.isEmpty {
                    Text(message ?? "No results. Try a shorter title or remove the year.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 320)

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text("Your choice is remembered for files with this name.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Use This Match") {
                    guard let pick = results.first(where: { $0.id == selected }) else { return }
                    Task { await store.choose(pick, for: job) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected == nil)
            }
        }
        .padding(20)
        .frame(width: 640, height: 560)
        .task {
            kind = job.metadata.kind == .tvShow ? .tvShow : .movie
            source = sourceForKind(kind, preferred: job.matchSource)
            query = kind == .tvShow ? job.metadata.showName : job.metadata.title
            year = kind == .tvShow ? "" : job.metadata.year
            if !job.candidates.isEmpty, job.candidates.first?.kind == kind, job.candidates.first?.source == source {
                results = job.candidates
                selected = results.first?.id
            } else {
                await search()
            }
        }
        .onChange(of: kind) {
            source = sourceForKind(kind, preferred: source)
            Task { await search() }
        }
        .onChange(of: source) { Task { await search() } }
    }

    /// Films only come from TMDb; TV uses the source from Settings unless only one key is set.
    private func sourceForKind(_ kind: MediaKind, preferred: MetadataSource?) -> MetadataSource {
        guard kind == .tvShow else { return .tmdb }
        if AppSettings.tmdbKey.isEmpty { return .tvdb }
        if AppSettings.tvdbKey.isEmpty { return .tmdb }
        return preferred ?? (AppSettings.tvShowSource == .tvdbFirst ? .tvdb : .tmdb)
    }

    private func search() async {
        isSearching = true
        message = nil
        defer { isSearching = false }
        do {
            if kind == .tvShow && source == .tvdb {
                results = try await TVDBClient(key: AppSettings.tvdbKey).search(query, year: year)
            } else {
                results = try await TMDbClient(key: AppSettings.tmdbKey).search(query, kind: kind, year: year)
            }
            selected = results.first?.id
        } catch {
            results = []
            message = error.localizedDescription
        }
    }
}

private struct CandidateRow: View {
    let candidate: TMDbCandidate

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ArtworkView(url: candidate.posterURL, kind: candidate.kind)
                .frame(width: 54, height: 80)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text(candidate.title).font(.headline)
                    if !candidate.year.isEmpty {
                        Text(candidate.year).foregroundStyle(.secondary)
                    }
                }
                Text(candidate.overview.isEmpty ? "No description." : candidate.overview)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
        }
        .padding(.vertical, 4)
    }
}
