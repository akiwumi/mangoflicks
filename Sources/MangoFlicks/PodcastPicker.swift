import SwiftUI

/// Finds the podcast (or education series) and the episode in Apple's podcast directory.
struct PodcastPicker: View {
    @Environment(\.dismiss) private var dismiss
    let job: ConversionJob
    @State private var query = ""
    @State private var shows: [PodcastClient.Show] = []
    @State private var show: PodcastClient.Show?
    @State private var episodes: [PodcastClient.Episode] = []
    @State private var episode: PodcastClient.Episode?
    @State private var filter = ""
    @State private var busy = false
    @State private var message: String?

    private var isEducation: Bool { job.metadata.kind == .education }
    private var unit: String { isEducation ? "Lesson" : "Episode" }
    private var shownEpisodes: [PodcastClient.Episode] {
        let list = episodes.reversed() as [PodcastClient.Episode]
        guard !filter.isEmpty else { return list }
        return list.filter { $0.title.localizedCaseInsensitiveContains(filter) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: job.metadata.kind.symbol).font(.title2).foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Text(isEducation ? "Find the Course" : "Find the Podcast").font(.title3.weight(.semibold))
                    Text(job.sourceURL.lastPathComponent).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                TextField(isEducation ? "Course or channel name" : "Podcast name", text: $query)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                    .onSubmit { Task { await search() } }
                Button("Search") { Task { await search() } }.glassButton()
            }

            HStack(spacing: 14) {
                // Shows
                List(shows, selection: Binding(get: { show?.id }, set: { id in
                    show = shows.first { $0.id == id }
                    if let show { Task { await loadEpisodes(show) } }
                })) { s in
                    HStack(spacing: 10) {
                        Group {
                            if let url = s.artworkURL { RemoteImage(url: url) } else { Image(systemName: "mic") }
                        }
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).font(.callout.weight(.medium)).lineLimit(2)
                            Text("\(s.author) · \(s.genre)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    .tag(s.id)
                }
                .scrollContentBackground(.hidden)
                .frame(width: 300)
                .glassPanel(cornerRadius: 16)

                // Episodes
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Filter \(unit.lowercased())s", text: $filter).textFieldStyle(.roundedBorder)
                    List(shownEpisodes, selection: Binding(get: { episode?.id }, set: { id in
                        episode = episodes.first { $0.id == id }
                    })) { e in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text("\(e.number)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                Text(e.title).font(.callout.weight(.medium)).lineLimit(2)
                            }
                            HStack(spacing: 8) {
                                if let d = e.date { Text(d, format: .dateTime.day().month().year()) }
                                if e.duration > 0 { Text(Duration.seconds(e.duration).formatted(.time(pattern: .hourMinuteSecond))) }
                                if let probe = job.probe, e.duration > 0, abs(probe.duration - e.duration) < 5 {
                                    Label("Same length as your file", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                                }
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                        .tag(e.id)
                    }
                    .scrollContentBackground(.hidden)
                    .overlay {
                        if busy { ProgressView() }
                        else if show == nil { Text("Choose a \(isEducation ? "course" : "podcast") on the left.").foregroundStyle(.secondary) }
                    }
                }
                .padding(10)
                .glassPanel(cornerRadius: 16)
            }

            HStack {
                if let message { Text(message).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).glassButton()
                Button(episode == nil ? "Use \(isEducation ? "Course" : "Podcast") Only" : "Use This \(unit)") { apply() }
                    .keyboardShortcut(.defaultAction)
                    .glassButton(prominent: true)
                    .disabled(show == nil)
            }
        }
        .controlSize(.large)
        .padding(18)
        .frame(width: 900, height: 600)
        .background(AmbientBackground(url: show?.artworkURL ?? job.metadata.artworkURL))
        .task {
            query = job.metadata.showName.isEmpty ? job.metadata.title : job.metadata.showName
            if !query.isEmpty { await search() }
        }
    }

    private func search() async {
        guard !query.isEmpty else { return }
        busy = true
        defer { busy = false }
        do {
            shows = try await PodcastClient().searchShows(query, education: isEducation)
            message = shows.isEmpty ? "Nothing found. Try a shorter name." : nil
            if let first = shows.first {
                show = first
                await loadEpisodes(first)
            }
        } catch {
            message = error.localizedDescription
        }
    }

    private func loadEpisodes(_ s: PodcastClient.Show) async {
        busy = true
        defer { busy = false }
        episodes = (try? await PodcastClient().episodes(of: s.id)) ?? []
        let duration = job.probe?.duration ?? 0
        episode = episodes.map { ($0, PodcastClient.score($0, title: job.metadata.title, number: job.metadata.episode, duration: duration)) }
            .filter { $0.1 >= 0.35 }
            .max { $0.1 < $1.1 }?.0
    }

    private func apply() {
        guard let show else { return }
        let kind = job.metadata.kind
        job.metadata = PodcastClient().apply(show: show, episode: episode, to: job.metadata)
        job.metadata.kind = kind
        job.isMatched = true
        job.needsReview = false
        job.lookupMessage = nil
        dismiss()
    }
}
