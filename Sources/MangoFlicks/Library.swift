import SwiftUI

/// The four pages in the sidebar.
enum LibraryPage: String, CaseIterable, Identifiable {
    case add, upNext, converting, finished
    var id: String { rawValue }

    var label: String {
        switch self {
        case .add: return "Add Files"
        case .upNext: return "Up Next"
        case .converting: return "Converting"
        case .finished: return "Finished"
        }
    }

    var symbol: String {
        switch self {
        case .add: return "plus"
        case .upNext: return "list.bullet"
        case .converting: return "arrow.triangle.2.circlepath"
        case .finished: return "checkmark.circle"
        }
    }
}

extension ConversionJob {
    var isFinished: Bool {
        switch status {
        case .done, .failed, .cancelled: return true
        default: return false
        }
    }

    /// Waiting to be converted, or still being read and matched.
    var isUpNext: Bool { !isFinished && !status.isActive }
}

extension QueueStore {
    var upNextJobs: [ConversionJob] { jobs.filter(\.isUpNext) }
    var finishedJobs: [ConversionJob] { jobs.filter(\.isFinished) }
    var convertingCount: Int { jobs.filter(\.status.isActive).count + queuedJobs.count }

    func count(for page: LibraryPage) -> Int? {
        switch page {
        case .add: return nil
        case .upNext: return upNextJobs.count
        case .converting: return convertingCount
        case .finished: return finishedJobs.count
        }
    }

    /// The show groups, keeping only the videos that pass `include`.
    func groups(where include: (ConversionJob) -> Bool) -> [QueueGroup] {
        groups.compactMap { g in
            let kept = g.jobs.filter(include)
            return kept.isEmpty ? nil : QueueGroup(id: g.id, title: g.title, subtitle: g.subtitle, kind: g.kind, jobs: kept)
        }
    }
}

// MARK: - Sidebar

struct LibrarySidebar: View {
    @Environment(QueueStore.self) private var store
    @Binding var page: LibraryPage
    @AppStorage(AppSettings.Key.preset) private var presetRaw = ConversionPreset.smart.rawValue
    @AppStorage(AppSettings.Key.watchEnabled) private var watchEnabled = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                ZStack(alignment: .top) {
                    Circle().fill(Theme.mangoFill).frame(width: 24, height: 24).offset(y: 3)
                    Capsule().fill(Theme.ink).frame(width: 2.5, height: 7).rotationEffect(.degrees(30)).offset(x: 3, y: -3)
                }
                .frame(width: 26, height: 28)
                Text("MangoFlicks").font(.system(size: 17, weight: .bold))
            }
            .padding(.horizontal, 10)
            .padding(.top, 6)
            .padding(.bottom, 22)

            heading("Library")
            ForEach(LibraryPage.allCases) { p in
                Button { page = p } label: { row(p) }
                    .buttonStyle(.plain)
            }

            if watchEnabled, !AppSettings.watchFolders.isEmpty {
                heading("Watch folders").padding(.top, 20)
                ForEach(AppSettings.watchFolders, id: \.self) { path in
                    place("folder", URL(fileURLWithPath: path).lastPathComponent)
                        .help(path)
                }
            }

            Spacer(minLength: 16)

            SettingsLink {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Preset").font(.system(size: 12, weight: .bold))
                    Text((ConversionPreset(rawValue: presetRaw) ?? .smart).label)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.inkMuted)
                        .lineLimit(2)
                }
                .padding(.horizontal, 12).padding(.vertical, 11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .raised(cornerRadius: 14, depth: 0.6)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Change the default preset in Settings")
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .frame(width: 220)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.sidebar)
        .overlay(alignment: .trailing) {
            Rectangle().fill(Theme.shadowNear).frame(width: 1)
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(Theme.inkMuted)
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
    }

    private func row(_ p: LibraryPage) -> some View {
        let on = p == page
        return HStack(spacing: 10) {
            Image(systemName: p.symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(on ? Theme.mangoText : Theme.inkMuted)
                .frame(width: 18)
            Text(p.label).font(.system(size: 13.5, weight: .semibold))
            Spacer()
            if let n = store.count(for: p), n > 0 {
                Text("\(n)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.inkMuted)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background {
            if on { Color.clear.knob(RoundedRectangle(cornerRadius: 10, style: .continuous)) }
        }
        .contentShape(Rectangle())
    }

    private func place(_ symbol: String, _ name: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).frame(width: 18)
            Text(name).font(.system(size: 13.5, weight: .medium)).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
    }
}

// MARK: - Page header

struct PageHeader<Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Text(title.uppercased())
                .font(Theme.headline())
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Spacer()
            trailing
        }
        .controlSize(.large)
    }
}

// MARK: - Add Files

/// The big drop zone: a recessed track with a mango button, then three steps.
struct AddFilesView: View {
    @Environment(QueueStore.self) private var store
    let isTargeted: Bool

    var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 26) {
                HStack(spacing: 12) {
                    Button { store.showImporter = true } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(Color(red: 0.07, green: 0.07, blue: 0.07))
                            .frame(width: 88, height: 88)
                            .mangoDome(Circle())
                            .scaleEffect(isTargeted ? 1.08 : 1)
                    }
                    .buttonStyle(.plain)
                    .help("Choose videos")
                    ForEach(Array([0.6, 0.82, 0.48, 0.7, 0.38, 0.9, 0.54].enumerated()), id: \.offset) { _, h in
                        Capsule().fill(.clear).knob(Capsule())
                            .frame(width: 18, height: 104 * h)
                    }
                }
                .padding(.horizontal, 18)
                .frame(height: 124)
                .recessed(Capsule())
                .animation(.snappy, value: isTargeted)

                VStack(spacing: 8) {
                    Text(isTargeted ? "LET GO TO ADD THEM" : "DROP FILMS AND SHOWS HERE")
                        .font(Theme.headline(24))
                        .foregroundStyle(Theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text("MKV, AVI, MP4, MOV, WMV, TS and more. Folders work too. MangoFlicks reads the title, season and episode for you.")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.inkMuted)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 520)
                }
                HStack(spacing: 12) {
                    Button("CHOOSE FILES…") { store.showImporter = true }
                        .buttonStyle(TactileButtonStyle(kind: .mango))
                    Button("Add a Folder…") { store.showFolderImporter = true }
                        .buttonStyle(TactileButtonStyle(kind: .raised))
                }
                .controlSize(.large)
                if store.isRunning {
                    Label("The encoder is running. New videos join the end of the queue.", systemImage: "arrow.triangle.2.circlepath")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Theme.mangoText)
                }
            }
            .padding(36)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .raised(cornerRadius: 24)
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [8]))
                    .foregroundStyle(isTargeted ? Theme.mango : .clear)
            )

            // The three steps only when there's room for them on one line each.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    step(1, "Drop or pick files", "Films, episodes, whole folders")
                    step(2, "Check the details", "Titles and artwork are filled in")
                    step(3, "Convert", "Ready for the TV app, HDR kept")
                }
                Color.clear.frame(height: 0)
            }
        }
    }

    private func step(_ n: Int, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            Text("\(n)")
                .font(Theme.headline(16))
                .frame(width: 38, height: 38)
                .recessed(Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13.5, weight: .bold)).fixedSize()
                Text(detail).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted).fixedSize()
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 16).padding(.vertical, 12)
        .frame(maxWidth: .infinity)
        .raised(cornerRadius: 16, depth: 0.6)
    }
}

// MARK: - Converting

struct ConvertingView: View {
    @Environment(QueueStore.self) private var store
    let isTargeted: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let job = store.currentJob {
                    NowConvertingCard(job: job)
                } else {
                    idleCard
                }

                addMore

                if !store.queuedJobs.isEmpty {
                    Text("NEXT IN LINE")
                        .font(.system(size: 11, weight: .bold)).tracking(0.8)
                        .foregroundStyle(Theme.inkMuted)
                        .padding(.top, 4)
                    VStack(spacing: 10) {
                        ForEach(Array(store.queuedJobs.enumerated()), id: \.element.id) { n, job in
                            NextInLineRow(job: job, position: n + 1)
                                .contextMenu { JobContextMenu(job: job) }
                                .onTapGesture { store.click(job, modifiers: NSEvent.modifierFlags) }
                        }
                    }
                }
            }
            .padding(4)
            .padding(.bottom, 12)
        }
        .scrollContentBackground(.hidden)
    }

    private var addMoreText: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "plus")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(Color(red: 0.07, green: 0.07, blue: 0.07))
                .frame(width: 36, height: 36)
                .mangoDome(Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(isTargeted ? "Let go to add them to the queue" : "Add more films while it converts")
                    .font(.system(size: 14, weight: .bold))
                Text(store.isRunning
                     ? "Drop files here or choose them. They join the end of the queue and convert after the ones waiting."
                     : "Drop files here or choose them. They'll be ready in Up Next.")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var addMoreButtons: some View {
        HStack(spacing: 8) {
            Button("Add Videos…") { store.showImporter = true }
            Button("Add Folder…") { store.showFolderImporter = true }
        }
        .buttonStyle(TactileButtonStyle(kind: .raised))
        .fixedSize()
    }

    private var idleCard: some View {
        HStack(spacing: 16) {
            Image(systemName: "film.stack")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.inkMuted)
                .frame(width: 64, height: 64)
                .recessed(cornerRadius: 16)
            VStack(alignment: .leading, spacing: 3) {
                Text(store.isRunning ? "Getting the next video ready…" : "Nothing is converting")
                    .font(.system(size: 17, weight: .bold))
                Text(store.queuedJobs.isEmpty
                     ? "Queue videos from Up Next, or press Start to queue every ready video."
                     : "\(store.queuedJobs.count) waiting. Press Start to begin.")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.inkMuted)
            }
            Spacer()
            if !store.isRunning {
                Button { store.start() } label: { Label("START", systemImage: "play.fill") }
                    .buttonStyle(TactileButtonStyle(kind: .mango))
                    .controlSize(.large)
                    .disabled(!store.hasReadyJobs)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(22)
        .raised(cornerRadius: 22)
    }

    /// Adding while the encoder runs: new videos go to the end of the queue.
    private var addMore: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                addMoreText.frame(minWidth: 300, alignment: .leading)
                Spacer(minLength: 0)
                addMoreButtons
            }
            VStack(alignment: .leading, spacing: 12) {
                addMoreText
                addMoreButtons
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 16).padding(.vertical, 14)
        .recessed(cornerRadius: 18)
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 2, dash: [7]))
                .foregroundStyle(isTargeted ? Theme.mango : Theme.inkMuted.opacity(0.25))
        )
    }
}

struct NowConvertingCard: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 26) {
                ArtworkView(url: job.metadata.artworkURL ?? job.backdropOrFrame, kind: job.metadata.kind)
                    .frame(width: 170, height: 250)
                    .shadow(color: Theme.shadowFar, radius: 14, y: 10)
                info.frame(minWidth: 380)
            }
            info
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raised(cornerRadius: 24)
    }

    private var info: some View {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("NOW CONVERTING")
                        .font(.system(size: 11, weight: .bold)).tracking(0.8)
                        .foregroundStyle(Theme.inkMuted)
                    Text(job.metadata.outputBaseName.uppercased())
                        .font(Theme.headline(28))
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                    Text(detail)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.inkMuted)
                        .lineLimit(1)
                }
                TactileProgress(value: fraction, height: 14)
                HStack(spacing: 10) {
                    if let f = fraction {
                        Text("\(Int(f * 100))%").font(.system(size: 20, weight: .bold).monospacedDigit())
                    }
                    Text(stage).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 18) {
                        ForEach(JobPhase.allCases, id: \.self) { p in phaseDot(p) }
                    }
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 8) {
                        GridRow { phaseDot(.converting); phaseDot(.tagging) }
                        GridRow { phaseDot(.optimizing); phaseDot(.importing) }
                    }
                }
            }
            .foregroundStyle(Theme.ink)
    }

    private var detail: String {
        var parts: [String] = []
        if !job.metadata.year.isEmpty { parts.append(job.metadata.year) }
        if let hdr = job.hdr { parts.append(hdr.badge) }
        parts.append(job.mode == .convert ? job.effectivePreset.label : job.mode.label)
        return parts.joined(separator: " · ")
    }

    private var fraction: Double? {
        switch job.status {
        case .readingSubtitles(let p), .converting(let p), .copying(let p): return p
        default: return nil
        }
    }

    private var stage: String {
        switch job.status {
        case .readingSubtitles: return store.isPaused ? "Paused" : "Reading subtitles"
        case .converting: return store.isPaused ? "Paused" : job.speed
        case .tagging: return "Tagging"
        case .copying(let p): return store.isPaused ? "Paused" : job.copyLabel(p)
        case .importing: return "Adding to the TV app"
        default: return ""
        }
    }

    @ViewBuilder private func phaseDot(_ p: JobPhase) -> some View {
        let current = job.status.phase ?? .converting
        let done = p.rawValue < current.rawValue
        let now = p == current
        HStack(spacing: 7) {
            ZStack {
                if done {
                    Circle().fill(Theme.dome)
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(Theme.onDome)
                } else if now {
                    Circle().fill(.clear).mangoDome(Circle())
                } else {
                    Circle().fill(.clear).recessed(Circle())
                }
            }
            .frame(width: 20, height: 20)
            Text(p.label)
                .fixedSize()
                .font(.system(size: 12.5, weight: now ? .bold : .semibold))
                .foregroundStyle(done || now ? Theme.ink : Theme.inkMuted)
        }
    }
}

struct NextInLineRow: View {
    @Environment(QueueStore.self) private var store
    let job: ConversionJob
    let position: Int

    var body: some View {
        HStack(spacing: 14) {
            LandscapeArt(job: job)
                .frame(width: 80, height: 45)
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .shadow(color: Theme.shadowNear, radius: 3, y: 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(job.metadata.outputBaseName).font(.system(size: 13.5, weight: .bold)).lineLimit(1)
                Text(job.mode == .convert ? job.effectivePreset.label : job.mode.label)
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted).lineLimit(1)
            }
            Spacer()
            if job.needsReview && !job.addedWhileRunning && AppSettings.holdUncertain {
                Chip("Check match", attention: true)
            }
            if job.addedWhileRunning { Chip("Added") }
            Chip("#\(position)")
        }
        .foregroundStyle(Theme.ink)
        .padding(.vertical, 9).padding(.leading, 9).padding(.trailing, 14)
        .raised(cornerRadius: 16, depth: 0.5)
        .overlay {
            if store.selectedIDs.contains(job.id) {
                RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.mango, lineWidth: 2)
            }
        }
        .contentShape(Rectangle())
    }
}

/// Shown on Finished when nothing has finished yet.
struct EmptyPageNote: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.inkMuted)
                .frame(width: 64, height: 64)
                .recessed(cornerRadius: 18)
            Text(title).font(.system(size: 17, weight: .bold)).foregroundStyle(Theme.ink)
            Text(detail).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
