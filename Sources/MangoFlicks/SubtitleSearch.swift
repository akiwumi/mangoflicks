import SwiftUI

/// Searches OpenSubtitles for the selected video and adds downloads as subtitle tracks.
struct SubtitleSearch: View {
    @Environment(\.dismiss) private var dismiss
    let job: ConversionJob
    @AppStorage(AppSettings.Key.subtitleLanguages) private var languages = "en"
    @AppStorage(AppSettings.Key.openSubtitlesKey) private var apiKey = ""
    @AppStorage(AppSettings.Key.wyzieKey) private var wyzieKey = ""
    @AppStorage(AppSettings.Key.subdlKey) private var subdlKey = ""
    @AppStorage(AppSettings.Key.subtitleProvider) private var provider = "both"
    private var hasKey: Bool { !apiKey.isEmpty || !wyzieKey.isEmpty || !subdlKey.isEmpty }
    @State private var results: [SubtitleResult] = []
    @State private var selection: Set<SubtitleResult.ID> = []
    @State private var searching = false
    @State private var downloading = false
    @State private var message: String?
    @State private var added: [String] = []

    private var heading: String {
        let m = job.metadata
        return m.kind == .tvShow ? "\(m.showName) \(m.episodeID)" : m.outputBaseName
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Subtitles for \(heading)").font(.title3.weight(.semibold))
                    Text("From Wyzie Subs, SubDL and OpenSubtitles.com. Matches for this exact file are marked.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                TextField("Languages, e.g. en,fr", text: $languages)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                    .onSubmit { Task { await search() } }
                Picker("Source", selection: $provider) {
                    Text("All sources").tag("both")
                    ForEach(SubtitleProvider.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .labelsHidden()
                .fixedSize()
                Button("Search") { Task { await search() } }
                    .glassButton()
                    .disabled(searching || !hasKey)
            }

            Group {
                if !hasKey {
                    ContentUnavailableView {
                        Label("Subtitle Key Needed", systemImage: "key")
                    } description: {
                        Text("Add a Wyzie Subs, SubDL or OpenSubtitles key in Settings › Subtitles.")
                    } actions: {
                        SettingsLink { Text("Open Settings…") }
                    }
                } else if searching {
                    ProgressView("Searching…").frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if results.isEmpty {
                    ContentUnavailableView("No Results", systemImage: "captions.bubble",
                                           description: Text(message ?? "Try other languages, or check the title in the Metadata drawer."))
                } else {
                    Table(results, selection: $selection) {
                        TableColumn("") { r in
                            if r.hashMatch {
                                Image(systemName: "checkmark.seal.fill").foregroundStyle(.green)
                                    .help("Made for this exact file")
                            }
                        }
                        .width(22)
                        TableColumn("Language") { r in Text(Languages.name(Languages.alpha3(r.language) ?? r.language)) }
                            .width(min: 70, ideal: 90)
                        TableColumn("Release") { r in
                            Text(r.release.isEmpty ? r.fileName : r.release).lineLimit(1).truncationMode(.middle)
                                .help(r.fileName)
                        }
                        TableColumn("Source") { r in Text(r.provider.label).foregroundStyle(.secondary) }
                            .width(min: 70, ideal: 90)
                        TableColumn("Downloads") { r in Text("\(r.downloads)").monospacedDigit() }
                            .width(min: 60, ideal: 80)
                        TableColumn("SDH") { r in
                            if r.hearingImpaired { Image(systemName: "ear").help("For the deaf and hard of hearing") }
                        }
                        .width(34)
                    }
                    .scrollContentBackground(.hidden)
                    .contextMenu(forSelectionType: SubtitleResult.ID.self) { _ in } primaryAction: { ids in
                        selection = ids
                        Task { await download() }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .glassPanel(cornerRadius: 16)

            HStack {
                if let message, !results.isEmpty {
                    Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                } else if !added.isEmpty {
                    Label("Added: \(added.joined(separator: ", "))", systemImage: "checkmark.circle")
                        .font(.caption).foregroundStyle(.green).lineLimit(2)
                }
                Spacer()
                Menu {
                    let langs = languages.lowercased().split(separator: ",").map { String($0.prefix(2)) }
                    ForEach(ManualSubtitleSearch.links(for: job.metadata, languages: langs), id: \.0) { link in
                        Button(link.0) { NSWorkspace.shared.open(link.1) }
                    }
                } label: {
                    Label("Search the Web", systemImage: "safari")
                }
                .fixedSize()
                .help("Open subtitle sites in your browser. Drag a downloaded file onto the film to attach it.")
                Button("Done") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .glassButton()
                Button {
                    Task { await download() }
                } label: {
                    if downloading { ProgressView().controlSize(.small) } else { Text("Download & Add") }
                }
                .keyboardShortcut(.defaultAction)
                .glassButton(prominent: true)
                .disabled(selection.isEmpty || downloading)
            }
        }
        .controlSize(.large)
        .padding(18)
        .frame(width: 820, height: 540)
        .background(AmbientBackground(url: job.backdropOrFrame))
        .task { if hasKey { await search() } }
    }

    private func search() async {
        searching = true
        message = nil
        defer { searching = false }
        let langs = languages.lowercased().replacingOccurrences(of: " ", with: "")
        let lang = langs.isEmpty ? "en" : langs
        let useWyzie = !wyzieKey.isEmpty && (provider == "both" || provider == SubtitleProvider.wyzie.rawValue)
        let useOS = !apiKey.isEmpty && (provider == "both" || provider == SubtitleProvider.openSubtitles.rawValue)
        let useSD = !subdlKey.isEmpty && (provider == "both" || provider == SubtitleProvider.subdl.rawValue)
        let metadata = job.metadata
        let file = job.sourceURL
        let wKey = wyzieKey, oKey = apiKey, sKey = subdlKey
        async let wyzie: Result<[SubtitleResult], Error> = useWyzie
            ? await capture { try await WyzieClient(apiKey: wKey).search(for: metadata, file: file, languages: lang) }
            : .success([])
        async let opensubs: Result<[SubtitleResult], Error> = useOS
            ? await capture { try await OpenSubtitlesClient(apiKey: oKey).search(for: metadata, file: file, languages: lang) }
            : .success([])
        async let subdl: Result<[SubtitleResult], Error> = useSD
            ? await capture { try await SubDLClient(apiKey: sKey).search(for: metadata, languages: lang) }
            : .success([])
        let (w, o, d) = await (wyzie, opensubs, subdl)
        var all: [SubtitleResult] = []
        var errors: [String] = []
        for r in [w, d, o] {
            switch r {
            case .success(let list): all += list
            case .failure(let error): errors.append(error.localizedDescription)
            }
        }
        if !useWyzie && !useOS && !useSD { errors.append("Add a key for the chosen source in Settings › Subtitles.") }
        results = all.sorted { ($0.hashMatch ? 1 : 0, $0.downloads) > ($1.hashMatch ? 1 : 0, $1.downloads) }
        message = errors.isEmpty ? nil : errors.joined(separator: " ")
        selection = results.first(where: \.hashMatch).map { [$0.id] } ?? []
    }

    private func download() async {
        downloading = true
        defer { downloading = false }
        let base = job.sourceURL.deletingPathExtension().lastPathComponent
        for result in results where selection.contains(result.id) {
            do {
                let file: URL
                switch result.provider {
                case .wyzie:
                    file = try await WyzieClient(apiKey: wyzieKey)
                        .download(result, baseName: base, into: OpenSubtitlesClient.downloadFolder)
                case .subdl:
                    file = try await SubDLClient(apiKey: subdlKey)
                        .download(result, baseName: base, into: OpenSubtitlesClient.downloadFolder)
                case .openSubtitles:
                    file = try await OpenSubtitlesClient(apiKey: apiKey)
                        .download(result, baseName: base, into: OpenSubtitlesClient.downloadFolder)
                }
                job.addSubtitleFiles([file])
                if let i = job.subtitles.firstIndex(where: { $0.source == .file(file) }) {
                    // The saved file has the film's name, so whether it's forced comes from the result.
                    let title = job.metadata.kind == .tvShow ? job.metadata.showName : job.metadata.title
                    let forced = SubtitleTrack.saysForced(result.fileName, film: title)
                        || SubtitleTrack.saysForced(result.release, film: title)
                    job.subtitles[i].isForced = forced
                    job.subtitles[i].title = Languages.name(job.subtitles[i].language)
                        + (result.hearingImpaired ? " (SDH)" : "") + (forced ? " (forced)" : "")
                }
                added.append(Languages.name(Languages.alpha3(result.language) ?? result.language))
                message = nil
            } catch {
                message = error.localizedDescription
            }
        }
        selection = []
    }
}

/// Runs an async throwing call and returns its outcome as a Result.
func capture<T>(_ operation: () async throws -> T) async -> Result<T, Error> {
    do { return .success(try await operation()) } catch { return .failure(error) }
}
