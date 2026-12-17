import SwiftUI

/// Search TMDb (or TheTVDB for TV) and pick the right film or show for a video. Results fill in as you type.
/// Opened for one of several selected videos, the choice applies to all of them (each episode keeps its own
/// season and episode number).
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
    @State private var season = 1
    @State private var episode = 1
    @State private var searchCount = 0

    /// Every video the choice applies to: the whole selection when this video is part of it.
    private var targets: [ConversionJob] {
        store.selectedIDs.contains(job.id) && store.selectedIDs.count > 1 ? store.selectedJobs : [job]
    }

    private struct SearchKey: Equatable {
        let query: String, year: String, kind: MediaKind, source: MetadataSource
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(targets.count > 1 ? "Choose the match for \(targets.count) videos" : "Choose the right match")
                .font(.title2.bold())
            Text(targets.count > 1 ? targets.map(\.sourceURL.lastPathComponent).joined(separator: ", ") : job.sourceURL.lastPathComponent)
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
                HStack(spacing: 4) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField(kind == .tvShow ? "Show name" : "Film title", text: $query)
                        .textFieldStyle(.plain)
                        .onSubmit { apply() }
                    if isSearching { ProgressView().controlSize(.mini) }
                }
                .padding(.horizontal, 7).padding(.vertical, 4)
                .background(.background, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                TextField("Year", text: $year)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .onSubmit { apply() }
            }
            if kind == .tvShow {
                HStack {
                    if targets.count > 1 {
                        Text("Each episode is looked up by its own season and episode number.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("Season").font(.callout)
                        IntField(placeholder: "1", value: season) { season = $0 }
                            .textFieldStyle(.roundedBorder).frame(width: 52)
                        Text("Episode").font(.callout)
                        IntField(placeholder: "1", value: episode) { episode = $0 }
                            .textFieldStyle(.roundedBorder).frame(width: 52)
                    }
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
                .contextMenu(forSelectionType: TMDbCandidate.ID.self, menu: { _ in EmptyView() }) { ids in
                    // Double-click a result to use it.
                    if let id = ids.first { selected = id; apply() }
                }
                if isSearching && results.isEmpty {
                    ProgressView()
                } else if results.isEmpty && !query.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text(message ?? "No results. Try a shorter title or remove the year.")
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 320)

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Text("Return or double-click uses the selected result. Your choice is remembered for files with this name.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Use This Match") { apply() }
                .keyboardShortcut(.defaultAction)
                .disabled(selected == nil)
            }
        }
        .padding(20)
        .frame(width: 640, height: 560)
        .onAppear {
            kind = job.metadata.kind == .tvShow ? .tvShow : .movie
            source = sourceForKind(kind, preferred: job.matchSource)
            query = kind == .tvShow ? job.metadata.showName : job.metadata.title
            year = kind == .tvShow ? "" : job.metadata.year
            season = job.metadata.season
            episode = job.metadata.episode
            if !job.candidates.isEmpty, job.candidates.first?.kind == kind, job.candidates.first?.source == source {
                results = job.candidates
                selected = results.first?.id
            }
        }
        // Searches as you type, a moment after the last key press.
        .task(id: SearchKey(query: query, year: year, kind: kind, source: source)) {
            if !query.trimmingCharacters(in: .whitespaces).isEmpty { isSearching = true }
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            await search()
        }
        .onChange(of: kind) { source = sourceForKind(kind, preferred: source) }
    }

    private func apply() {
        guard let pick = results.first(where: { $0.id == selected }) else { return }
        let jobs = targets
        if jobs.count == 1, pick.kind == .tvShow {
            job.metadata.season = season
            job.metadata.episode = episode
        }
        Task {
            for j in jobs { await store.choose(pick, for: j) }
        }
        dismiss()
    }

    /// Films only come from TMDb; TV uses the source from Settings unless only one key is set.
    private func sourceForKind(_ kind: MediaKind, preferred: MetadataSource?) -> MetadataSource {
        guard kind == .tvShow else { return .tmdb }
        if AppSettings.tmdbKey.isEmpty { return .tvdb }
        if AppSettings.tvdbKey.isEmpty { return .tmdb }
        return preferred ?? (AppSettings.tvShowSource == .tvdbFirst ? .tvdb : .tmdb)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { results = []; isSearching = false; return }
        searchCount += 1
        let mine = searchCount
        isSearching = true
        message = nil
        defer { if mine == searchCount { isSearching = false } }
        do {
            let found: [TMDbCandidate]
            if kind == .tvShow && source == .tvdb {
                found = try await TVDBClient(key: AppSettings.tvdbKey).search(text, year: year)
            } else {
                found = try await TMDbClient(key: AppSettings.tmdbKey).search(text, kind: kind, year: year)
            }
            // A slower, older search mustn't replace newer results.
            guard mine == searchCount else { return }
            results = found
            if !found.contains(where: { $0.id == selected }) { selected = found.first?.id }
        } catch {
            guard mine == searchCount else { return }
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
