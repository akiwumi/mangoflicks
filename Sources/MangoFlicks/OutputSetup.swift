import SwiftUI
import UniformTypeIdentifiers

// Settings › Output: saved destinations, file name patterns and the user's own presets.

// MARK: - Presets

/// A preset the user made: the choices of a built-in one, with a name.
struct UserPreset: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name: String
    var codec: String = VideoCodecChoice.hevc.rawValue
    /// 0 keeps the source resolution.
    var maxHeight = 0
    var quality: String = VideoQuality.balanced.rawValue
    var copyCompatible = true
    var includeSurround = true
    var stereoBitrate = 192
    var keepSubtitles = true
    var toneMapHDR = false

    init(name: String, profile: EncodingProfile) {
        self.name = name
        codec = profile.codec.rawValue
        maxHeight = profile.maxHeight
        quality = profile.quality.rawValue
        copyCompatible = profile.copyCompatible
        includeSurround = profile.includeSurround
        stereoBitrate = profile.stereoBitrate
        keepSubtitles = profile.keepSubtitles
        toneMapHDR = profile.toneMapHDR
    }

    var profile: EncodingProfile {
        EncodingProfile(codec: VideoCodecChoice(rawValue: codec) ?? .hevc, maxHeight: maxHeight,
                        quality: VideoQuality(rawValue: quality) ?? .balanced, copyCompatible: copyCompatible,
                        includeSurround: includeSurround, stereoBitrate: max(96, stereoBitrate),
                        keepSubtitles: keepSubtitles, toneMapHDR: toneMapHDR)
    }

    static func resolutionLabel(_ h: Int) -> String {
        switch h {
        case 0: return "original size"
        case 2160: return "4K"
        default: return "\(h)p"
        }
    }

    var summary: String {
        let c = codec == VideoCodecChoice.h264.rawValue ? "H.264" : "HEVC"
        var parts = ["\(c) up to \(Self.resolutionLabel(maxHeight))",
                     (VideoQuality(rawValue: quality) ?? .balanced).label.lowercased() + " quality",
                     "\(stereoBitrate) kbit/s stereo"]
        if includeSurround { parts.append("5.1 kept") }
        if copyCompatible { parts.append("compatible video copied untouched") }
        if !keepSubtitles { parts.append("no subtitles") }
        if toneMapHDR { parts.append("HDR turned into SDR") }
        return parts.joined(separator: ", ").prefix(1).uppercased() + parts.joined(separator: ", ").dropFirst() + "."
    }
}

enum PresetStore {
    static let key = "userPresets"

    static var all: [UserPreset] {
        migrateIfNeeded()
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([UserPreset].self, from: data)) ?? []
    }

    static func save(_ presets: [UserPreset]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(presets), forKey: key)
        // Bumped so views showing the list redraw.
        UserDefaults.standard.set(UUID().uuidString, forKey: key + ".changed")
    }

    static func find(_ id: String) -> UserPreset? { all.first { $0.id == id } }

    /// The old single Custom preset becomes the first user preset, so jobs and settings that chose it keep working.
    private static func migrateIfNeeded() {
        let d = UserDefaults.standard
        guard d.object(forKey: key) == nil else { return }
        var custom = UserPreset(name: "Custom", profile: AppSettings.customProfile)
        custom.id = "custom"
        d.set(try? JSONEncoder().encode([custom]), forKey: key)
    }

    static func export(_ preset: UserPreset) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = preset.name + ".json"
        panel.message = "Save the preset to share it or keep a copy"
        if panel.runModal() == .OK, let url = panel.url {
            try? JSONEncoder().encode(preset).write(to: url)
        }
    }

    /// Reads presets exported from MangoFlicks. Returns how many were added.
    static func importFiles() -> Int {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.message = "Choose presets exported from MangoFlicks"
        guard panel.runModal() == .OK else { return 0 }
        var list = all
        var added = 0
        for url in panel.urls {
            guard let data = try? Data(contentsOf: url), var p = try? JSONDecoder().decode(UserPreset.self, from: data) else { continue }
            p.id = UUID().uuidString
            list.append(p)
            added += 1
        }
        save(list)
        return added
    }
}

// MARK: - Destinations

/// A folder with a name, such as Films, TV or NAS, offered in every video's Destination menu.
struct SavedDestination: Codable, Identifiable, Hashable {
    var id = UUID().uuidString
    var name: String
    var path: String

    var url: URL { URL(fileURLWithPath: path, isDirectory: true) }
    var exists: Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }
}

enum DestinationStore {
    static let key = "savedDestinations"
    static let movieKey = "movieDestination"
    static let tvKey = "tvDestination"

    static var all: [SavedDestination] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([SavedDestination].self, from: data)) ?? []
    }

    static func save(_ list: [SavedDestination]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
        UserDefaults.standard.set(UUID().uuidString, forKey: key + ".changed")
    }

    /// The name of a saved destination for a folder, if it has one.
    static func name(for url: URL) -> String? {
        let path = url.standardizedFileURL.path
        return all.first { $0.url.standardizedFileURL.path == path }?.name
    }

    /// Where a video of this kind goes unless it's given its own folder.
    static func defaultFolder(for kind: MediaKind) -> URL {
        let path: String
        switch kind {
        case .movie: path = UserDefaults.standard.string(forKey: movieKey) ?? ""
        case .tvShow: path = UserDefaults.standard.string(forKey: tvKey) ?? ""
        default: path = ""
        }
        return path.isEmpty ? AppSettings.outputFolder : URL(fileURLWithPath: path, isDirectory: true)
    }

    static func chooseFolder(message: String, start: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = start
        panel.message = message
        panel.prompt = "Choose"
        return panel.runModal() == .OK ? panel.url : nil
    }
}

// MARK: - File name patterns

/// File names built from tokens such as {Title} and {Year}. A "/" in a pattern makes folders.
enum NamePattern {
    static let movieKey = "movieNamePattern"
    static let tvKey = "tvNamePattern"
    static let movieDefault = "{Title} ({Year})"
    static let tvDefault = "{Show} {S00E00}"

    struct Token: Identifiable {
        let name: String
        let help: String
        var id: String { name }
        var text: String { "{\(name)}" }
    }

    static let movieTokens: [Token] = [
        Token(name: "Title", help: "The film's title"),
        Token(name: "Year", help: "The release year"),
        Token(name: "Genre", help: "The first genre"),
        Token(name: "Studio", help: "The production company"),
        Token(name: "Kind", help: "Film, or your own kind such as Documentary"),
    ]

    static let tvTokens: [Token] = [
        Token(name: "Show", help: "The show's name"),
        Token(name: "S00E00", help: "Season and episode, as S01E02"),
        Token(name: "Season", help: "The season number, as 1"),
        Token(name: "Season00", help: "The season number, as 01"),
        Token(name: "Episode", help: "The episode number, as 2"),
        Token(name: "Episode00", help: "The episode number, as 02"),
        Token(name: "Episode Title", help: "The episode's title"),
        Token(name: "Year", help: "The year it aired"),
        Token(name: "Network", help: "The TV network"),
        Token(name: "Kind", help: "TV Show, or your own kind"),
    ]

    static var moviePattern: String { pattern(movieKey, movieDefault) }
    static var tvPattern: String { pattern(tvKey, tvDefault) }

    private static func pattern(_ key: String, _ fallback: String) -> String {
        let p = (UserDefaults.standard.string(forKey: key) ?? "").trimmingCharacters(in: .whitespaces)
        return p.isEmpty ? fallback : p
    }

    static func values(_ m: VideoMetadata) -> [String: String] {
        func two(_ n: Int) -> String { String(format: "%02d", n) }
        return [
            "Title": m.title.isEmpty ? "Untitled" : m.title,
            "Year": m.year,
            "Genre": m.genre.split(separator: ",").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? "",
            "Studio": m[extra: .studio],
            "Show": m.showName.isEmpty ? "Unknown Show" : m.showName,
            "S00E00": m.episodeID,
            "Season": String(m.season),
            "Season00": two(m.season),
            "Episode": String(m.episode),
            "Episode00": two(m.episode),
            "Episode Title": m.title,
            "Network": m.network,
            "Kind": m[extra: .customKind].isEmpty ? (m.kind == .movie ? "Film" : m.kind.rawValue) : m[extra: .customKind],
        ]
    }

    /// The pattern filled in, as path components: folders first, the file name last.
    static func render(_ pattern: String, _ m: VideoMetadata) -> [String] {
        var out = pattern
        for (k, v) in values(m) { out = out.replacingOccurrences(of: "{\(k)}", with: v.replacingOccurrences(of: "/", with: "-")) }
        let parts = out.split(separator: "/").map { tidy(String($0)) }.filter { !$0.isEmpty }
        return parts.isEmpty ? ["Untitled"] : parts
    }

    /// Takes out what an empty token leaves behind: "()", "[]", doubled spaces and dangling dashes.
    private static func tidy(_ s: String) -> String {
        var t = s.replacingOccurrences(of: ":", with: " -")
        for empty in ["()", "[]", "( )", "[ ]"] { t = t.replacingOccurrences(of: empty, with: "") }
        while t.contains("  ") { t = t.replacingOccurrences(of: "  ", with: " ") }
        while t.contains("- -") { t = t.replacingOccurrences(of: "- -", with: "-") }
        return t.trimmingCharacters(in: CharacterSet(charactersIn: " -_.,"))
    }
}

// MARK: - Settings › Output

struct OutputSettingsView: View {
    @AppStorage(AppSettings.Key.outputFolder) private var outputFolder = AppSettings.defaultOutputFolder
    @AppStorage(DestinationStore.movieKey) private var movieFolder = ""
    @AppStorage(DestinationStore.tvKey) private var tvFolder = ""
    @AppStorage(DestinationStore.key + ".changed") private var destChanged = ""
    @AppStorage(PresetStore.key + ".changed") private var presetChanged = ""
    @AppStorage(NamePattern.movieKey) private var moviePattern = NamePattern.movieDefault
    @AppStorage(NamePattern.tvKey) private var tvPattern = NamePattern.tvDefault
    @AppStorage(AppSettings.Key.preset) private var presetRaw = ConversionPreset.smart.rawValue
    @State private var editing: UserPreset?
    @State private var selectedPreset: String?

    var body: some View {
        let _ = (destChanged, presetChanged)
        Group {
            destinations
            names
            presets
        }
        .sheet(item: $editing) { p in
            PresetEditor(preset: p) { saved in
                var list = PresetStore.all
                if let i = list.firstIndex(where: { $0.id == saved.id }) { list[i] = saved } else { list.append(saved) }
                PresetStore.save(list)
            }
        }
    }

    // MARK: Destinations

    @ViewBuilder private var destinations: some View {
        let saved = DestinationStore.all
        Section {
            if saved.isEmpty {
                Text("No saved destinations yet. Add the folders you use most, such as Films, TV or a NAS.")
                    .foregroundStyle(.secondary)
            }
            ForEach(saved) { dest in
                HStack(spacing: 10) {
                    Image(systemName: dest.exists ? "folder.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(dest.exists ? Color.accentColor : .orange)
                    TextField("Name", text: Binding(
                        get: { dest.name },
                        set: { v in update(dest.id) { $0.name = v } }))
                        .textFieldStyle(.plain)
                        .frame(width: 120)
                    Text((dest.path as NSString).abbreviatingWithTildeInPath)
                        .foregroundStyle(dest.exists ? .secondary : Color.orange)
                        .lineLimit(2).truncationMode(.middle)
                        .help(dest.exists ? dest.path : "This folder can't be found. Connect its drive, or choose it again.")
                    Spacer()
                    Button("Change…") {
                        if let url = DestinationStore.chooseFolder(message: "Choose the folder for \(dest.name)", start: dest.url) {
                            update(dest.id) { $0.path = url.path }
                        }
                    }
                    Button { move(dest.id, by: -1) } label: { Image(systemName: "chevron.up") }
                        .disabled(saved.first?.id == dest.id)
                        .help("Move up")
                    Button { move(dest.id, by: 1) } label: { Image(systemName: "chevron.down") }
                        .disabled(saved.last?.id == dest.id)
                        .help("Move down")
                    Button { DestinationStore.save(saved.filter { $0.id != dest.id }) } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.borderless)
                        .help("Remove from the list. The folder itself is not touched.")
                }
            }
            Button {
                if let url = DestinationStore.chooseFolder(message: "Choose a folder to save to") {
                    DestinationStore.save(saved + [SavedDestination(name: url.lastPathComponent, path: url.path)])
                }
            } label: { Label("Add Destination…", systemImage: "plus") }
        } header: {
            Text("Saved destinations")
        } footer: {
            Text("Every video's Destination menu shows these first, then folders used recently.")
                .font(.caption).foregroundStyle(.secondary)
        }

        Section("Where videos go") {
            HStack {
                Text("Main folder")
                Spacer()
                Text((outputFolder as NSString).abbreviatingWithTildeInPath)
                    .foregroundStyle(.secondary).lineLimit(2).truncationMode(.middle)
                    .multilineTextAlignment(.trailing)
                    .help(outputFolder)
                Button("Choose…") {
                    if let url = DestinationStore.chooseFolder(message: "Choose the main folder for converted videos",
                                                               start: URL(fileURLWithPath: outputFolder)) {
                        outputFolder = url.path
                    }
                }
            }
            kindPicker("Films", selection: $movieFolder, saved: saved)
            kindPicker("TV shows", selection: $tvFolder, saved: saved)
            Text("Home videos, podcasts and lessons go to the main folder. Any video can be sent elsewhere from its Output panel.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func kindPicker(_ title: String, selection: Binding<String>, saved: [SavedDestination]) -> some View {
        Picker(title, selection: selection) {
            Text("Main folder").tag("")
            if !saved.isEmpty { Divider() }
            ForEach(saved) { Text($0.name).tag($0.path) }
            if !selection.wrappedValue.isEmpty, !saved.contains(where: { $0.path == selection.wrappedValue }) {
                Text((selection.wrappedValue as NSString).lastPathComponent).tag(selection.wrappedValue)
            }
        }
    }

    private func update(_ id: String, _ change: (inout SavedDestination) -> Void) {
        var list = DestinationStore.all
        guard let i = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[i])
        DestinationStore.save(list)
    }

    private func move(_ id: String, by offset: Int) {
        var list = DestinationStore.all
        guard let i = list.firstIndex(where: { $0.id == id }), list.indices.contains(i + offset) else { return }
        list.swapAt(i, i + offset)
        DestinationStore.save(list)
    }

    // MARK: File names

    @ViewBuilder private var names: some View {
        Section {
            PatternEditor(title: "Films", pattern: $moviePattern, fallback: NamePattern.movieDefault,
                          tokens: NamePattern.movieTokens, sample: Self.sampleFilm)
            PatternEditor(title: "TV shows", pattern: $tvPattern, fallback: NamePattern.tvDefault,
                          tokens: NamePattern.tvTokens, sample: Self.sampleEpisode)
        } header: {
            Text("File names")
        } footer: {
            Text("Click a token to add it. Type a / to put files in folders, for example {Show}/Season {Season}/{Show} {S00E00}. A name typed in a video's Output panel wins over the pattern.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    static var sampleFilm: VideoMetadata {
        var m = VideoMetadata()
        m.kind = .movie; m.title = "Paris, Texas"; m.year = "1984"; m.genre = "Drama"
        m[extra: .studio] = "Road Movies"
        return m
    }

    static var sampleEpisode: VideoMetadata {
        var m = VideoMetadata()
        m.kind = .tvShow; m.showName = "The Office"; m.season = 2; m.episode = 1
        m.title = "The Dundies"; m.year = "2005"; m.network = "NBC"
        return m
    }

    // MARK: Presets

    @ViewBuilder private var presets: some View {
        let user = PresetStore.all
        Section {
            Picker("Default preset", selection: $presetRaw) {
                ForEach(ConversionPreset.allCases) { Text($0.label).tag($0.rawValue) }
            }
            ForEach(ConversionPreset.builtIns) { p in
                presetRow(name: p.label, summary: p.explanation, edit: nil) {
                    editing = UserPreset(name: "\(p.label) copy", profile: p.profile)
                }
            }
            ForEach(user) { p in
                presetRow(name: p.name, summary: p.summary, edit: { editing = p }) {
                    var copy = p; copy.id = UUID().uuidString; copy.name = p.name + " copy"
                    editing = copy
                }
                .contextMenu {
                    Button("Edit…") { editing = p }
                    Button("Export…") { PresetStore.export(p) }
                    Button("Delete", role: .destructive) { PresetStore.save(user.filter { $0.id != p.id }) }
                }
            }
            HStack {
                Button { editing = UserPreset(name: "New preset", profile: ConversionPreset.smart.profile) } label: {
                    Label("New Preset…", systemImage: "plus")
                }
                Button("Import…") { _ = PresetStore.importFiles() }
            }
        } header: {
            Text("Presets")
        } footer: {
            Text("Built-in presets can't be changed, but Duplicate makes an editable copy. Right-click your own presets to export or delete them.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func presetRow(name: String, summary: String, edit: (() -> Void)?, duplicate: @escaping () -> Void) -> some View {
        let builtIn = edit == nil
        return
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: builtIn ? "lock" : "slider.horizontal.3")
                .foregroundStyle(.secondary).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text(summary).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if let edit { Button("Edit…", action: edit) }
            Button("Duplicate", action: duplicate)
        }
    }
}

/// One file name pattern: the text, the tokens to add, and an example of the result.
struct PatternEditor: View {
    let title: String
    @Binding var pattern: String
    let fallback: String
    let tokens: [NamePattern.Token]
    let sample: VideoMetadata

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                TextField(title, text: $pattern, prompt: Text(fallback))
                    .labelsHidden()
                    .font(.system(.body, design: .monospaced))
                Button("Reset") { pattern = fallback }
                    .disabled(pattern == fallback)
            }
            FlowRow(spacing: 5) {
                ForEach(tokens) { token in
                    Button(token.name) {
                        let needsSpace = !(pattern.isEmpty || pattern.hasSuffix(" ") || pattern.hasSuffix("/"))
                        pattern += (needsSpace ? " " : "") + token.text
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(token.help)
                }
            }
            let parts = NamePattern.render(pattern.isEmpty ? fallback : pattern, sample)
            Label(parts.joined(separator: " ▸ ") + ".m4v", systemImage: "doc")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

/// Make or change one of the user's presets.
struct PresetEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var preset: UserPreset
    let save: (UserPreset) -> Void

    var body: some View {
        VStack(spacing: 0) {
            Form {
                TextField("Name", text: $preset.name)
                Picker("Video codec", selection: $preset.codec) {
                    ForEach(VideoCodecChoice.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Maximum resolution", selection: $preset.maxHeight) {
                    Text("Keep original").tag(0)
                    ForEach([2160, 1080, 720, 576, 540, 480, 360], id: \.self) { h in
                        Text(h == 2160 ? "4K (2160p)" : "\(h)p").tag(h)
                    }
                }
                Picker("Quality", selection: $preset.quality) {
                    ForEach(VideoQuality.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Toggle("Copy compatible video untouched instead of re-encoding", isOn: $preset.copyCompatible)
                Picker("Stereo AAC bitrate", selection: $preset.stereoBitrate) {
                    ForEach([96, 128, 160, 192, 256, 320], id: \.self) { Text("\($0) kbit/s").tag($0) }
                }
                Toggle("Keep 5.1 surround (AC3) when the source has it", isOn: $preset.includeSurround)
                Toggle("Keep subtitles", isOn: $preset.keepSubtitles)
                Toggle("Turn HDR into SDR", isOn: $preset.toneMapHDR)
                Text(preset.summary).font(.caption).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") { save(preset); dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(preset.name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(14)
        }
        .frame(width: 480, height: 520)
    }
}

// MARK: - Watch folder options

/// A watch folder's own destination and preset. Empty values follow Settings › Output.
struct WatchFolderOptions: Codable, Equatable {
    var destination = ""
    var preset = ""

    static let key = "watchFolderOptions"

    static var all: [String: WatchFolderOptions] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [:] }
        return (try? JSONDecoder().decode([String: WatchFolderOptions].self, from: data)) ?? [:]
    }

    static func set(_ options: WatchFolderOptions, for path: String) {
        var map = all
        map[path] = options == WatchFolderOptions() ? nil : options
        UserDefaults.standard.set(try? JSONEncoder().encode(map), forKey: key)
    }

    /// The options of the watch folder a file was found in.
    static func forFile(_ file: URL) -> WatchFolderOptions? {
        let path = file.standardizedFileURL.path
        return all.filter { path.hasPrefix(URL(fileURLWithPath: $0.key).standardizedFileURL.path + "/") }
            .max { $0.key.count < $1.key.count }?.value
    }
}

/// Destination and preset for the watch folder selected in Settings › Watch Folders.
struct WatchFolderOptionsView: View {
    let path: String
    @State private var options = WatchFolderOptions()

    var body: some View {
        Section("Videos from “\((path as NSString).lastPathComponent)”") {
            Picker("Save to", selection: $options.destination) {
                Text("Default for their kind").tag("")
                let saved = DestinationStore.all
                if !saved.isEmpty { Divider() }
                ForEach(saved) { Text($0.name).tag($0.path) }
                if !options.destination.isEmpty, !saved.contains(where: { $0.path == options.destination }) {
                    Text((options.destination as NSString).lastPathComponent).tag(options.destination)
                }
                Divider()
                Text("Choose…").tag("choose")
            }
            Picker("Preset", selection: $options.preset) {
                Text("Default preset").tag("")
                Divider()
                ForEach(ConversionPreset.allCases) { Text($0.label).tag($0.rawValue) }
            }
        }
        .onAppear { options = WatchFolderOptions.all[path] ?? WatchFolderOptions() }
        .onChange(of: path) { options = WatchFolderOptions.all[path] ?? WatchFolderOptions() }
        .onChange(of: options) { _, new in
            if new.destination == "choose" {
                options.destination = DestinationStore.chooseFolder(message: "Choose where videos from this folder go")?.path ?? ""
                return
            }
            WatchFolderOptions.set(new, for: path)
        }
    }
}
