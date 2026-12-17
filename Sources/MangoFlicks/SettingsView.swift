import SwiftUI
import ServiceManagement

struct SettingsView: View {
    var body: some View {
        TabView {
            WorkflowSettings()
                .tabItem { Label("Workflow", systemImage: "arrow.triangle.branch") }
            AppearanceSettings()
                .tabItem { Label("Appearance", systemImage: "paintpalette") }
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            TVSettings()
                .tabItem { Label("TV App", systemImage: "tv") }
            EncodingSettings()
                .tabItem { Label("Encoding", systemImage: "film") }
            MetadataSettings()
                .tabItem { Label("Metadata", systemImage: "photo.on.rectangle") }
            SubtitleSettings()
                .tabItem { Label("Subtitles", systemImage: "captions.bubble") }
            RulesSettings()
                .tabItem { Label("Rules", systemImage: "wand.and.stars") }
            ToolsSettings()
                .tabItem { Label("Tools", systemImage: "wrench.and.screwdriver") }
        }
        .frame(width: 680, height: 580)
    }
}

private func chooseFolder(prompt: String, message: String, start: String) -> String? {
    let panel = NSOpenPanel()
    panel.canChooseDirectories = true
    panel.canChooseFiles = false
    panel.canCreateDirectories = true
    panel.prompt = prompt
    panel.message = message
    if !start.isEmpty { panel.directoryURL = URL(fileURLWithPath: start) }
    return panel.runModal() == .OK ? panel.url?.path : nil
}

private struct FolderRow: View {
    let title: String
    let path: String
    let choose: () -> Void

    var body: some View {
        LabeledContent(title) {
            HStack {
                if VolumeInfo.isNetwork(URL(fileURLWithPath: path)) {
                    Image(systemName: "network").foregroundStyle(.secondary).help("Network drive")
                }
                Text(path.isEmpty ? "Not set" : path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Button("Choose…", action: choose)
            }
        }
    }
}

private struct WorkflowSettings: View {
    @Environment(QueueStore.self) private var store
    @AppStorage(AppSettings.Key.autoStart) private var autoStart = false
    @AppStorage(AppSettings.Key.holdUncertain) private var holdUncertain = true
    @AppStorage(AppSettings.Key.autoLookup) private var autoLookup = true
    @AppStorage(AppSettings.Key.watchEnabled) private var watchEnabled = false
    @AppStorage(AppSettings.Key.notifyDone) private var notifyDone = true
    @AppStorage(AppSettings.Key.notifyFailed) private var notifyFailed = true
    @AppStorage(AppSettings.Key.notifyQueue) private var notifyQueue = true
    @AppStorage(AppSettings.Key.showMenuBar) private var showMenuBar = true
    @State private var folders: [String] = AppSettings.watchFolders
    @State private var selectedFolder: String?
    @State private var openAtLogin = SMAppService.mainApp.status == .enabled
    @State private var loginMessage: String?

    var body: some View {
        Form {
            Section("When you add videos") {
                Toggle("Find metadata and artwork automatically", isOn: $autoLookup)
                Toggle("Start encoding automatically (skip the queue)", isOn: $autoStart)
                Toggle("Wait for me when a match is uncertain", isOn: $holdUncertain)
                    .disabled(!autoStart)
                Text("Off (the default): videos are matched and wait in the list. Add them to the encoding queue, put them in the order you want, and press Start Queue. On: each video goes straight into the queue and encoding starts by itself, but uncertain matches are marked “Check match” and wait for you.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Watch folders") {
                Toggle("Process new videos that appear in these folders", isOn: $watchEnabled)
                    .onChange(of: watchEnabled) { store.restartWatching() }
                List(selection: $selectedFolder) {
                    ForEach(folders, id: \.self) { path in
                        HStack {
                            Image(systemName: VolumeInfo.isNetwork(URL(fileURLWithPath: path)) ? "network" : "folder")
                                .foregroundStyle(.secondary)
                            Text(path).lineLimit(1).truncationMode(.middle)
                        }
                        .tag(path)
                    }
                }
                .frame(minHeight: 90)
                HStack {
                    Button("Add Folder…") {
                        if let p = chooseFolder(prompt: "Watch", message: "Choose a folder to watch, for example your downloads folder or a NAS share.", start: ""),
                           !folders.contains(p) {
                            folders.append(p)
                            save()
                        }
                    }
                    Button("Remove") {
                        folders.removeAll { $0 == selectedFolder }
                        selectedFolder = nil
                        save()
                    }
                    .disabled(selectedFolder == nil)
                    Spacer()
                    Button("Forget Processed Files") { AppSettings.watchSeen = [] }
                        .help("Lets files that were already picked up from watch folders be picked up again")
                }
                Text("Checked every 20 seconds. A file is picked up once it has stopped growing, so downloads and copies in progress are left alone. Files already in a folder when you add it are processed too.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Notifications") {
                Toggle("When a video finishes", isOn: $notifyDone)
                Toggle("When a video fails (with the reason)", isOn: $notifyFailed)
                Toggle("When the whole queue is done", isOn: $notifyQueue)
                Text("macOS asks for permission the first time MangoFlicks sends one.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Menu bar and login") {
                Toggle("Show MangoFlicks in the menu bar", isOn: $showMenuBar)
                Text("Shows the video being converted, its progress, and Start, Pause and Resume buttons.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in setOpenAtLogin(on) }
                if let loginMessage {
                    Text(loginMessage).font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func setOpenAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        do {
            if on {
                if service.status != .enabled { try service.register() }
            } else if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
            loginMessage = service.status == .requiresApproval
                ? "Approve MangoFlicks in System Settings ▸ General ▸ Login Items to finish."
                : nil
        } catch {
            loginMessage = "Couldn't change this: \(error.localizedDescription)"
            openAtLogin = service.status == .enabled
        }
    }

    private func save() {
        AppSettings.watchFolders = folders
        store.restartWatching()
    }
}

private struct GeneralSettings: View {
    @AppStorage(AppSettings.Key.outputFolder) private var outputFolder = AppSettings.defaultOutputFolder
    @AppStorage(AppSettings.Key.afterConversion) private var afterConversion = AfterConversion.keep.rawValue
    @AppStorage(AppSettings.Key.encodeLocallyForNetwork) private var encodeLocally = true
    @AppStorage(AppSettings.Key.showSplash) private var showSplash = true

    var body: some View {
        Form {
            Section("Converted files") {
                FolderRow(title: "Save to", path: outputFolder) {
                    if let p = chooseFolder(prompt: "Save Here", message: "Choose where converted videos are saved. Network drives work too.", start: outputFolder) {
                        outputFolder = p
                    }
                }
                Text("Any folder works, including a NAS or a shared folder on another Mac. Connect the share in Finder first (Go ▸ Connect to Server).")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Network drives") {
                Toggle("Encode on this Mac, then copy to the network drive", isOn: $encodeLocally)
                Text("Safer and faster than writing a large video across the network while encoding. Originals on network drives are read directly.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("After a successful conversion") {
                Picker("Original file", selection: $afterConversion) {
                    ForEach(AfterConversion.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.radioGroup)
                Text("The original, and any subtitle files beside it, only goes to the Trash after the new file has been checked to be complete and, if adding to the TV app is on, added. MangoFlicks never empties the Trash, so you can put originals back. You can change this for one video in its Output drawer.")
                    .font(.caption).foregroundStyle(.secondary)
                Text("Network drives often have no Trash. Originals there are kept, and the video says so.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Launch") {
                Toggle("Show splash screen at launch", isOn: $showSplash)
                Text("Shows the MangoFlicks title, version and credits for 5 seconds when the app opens. You can see it any time from MangoFlicks ▸ About MangoFlicks.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct TVSettings: View {
    @AppStorage(AppSettings.Key.addToTV) private var addToTV = true
    @AppStorage(AppSettings.Key.addToRemoteTV) private var addToRemoteTV = false
    @AppStorage(AppSettings.Key.remoteTVFolder) private var remoteFolder = ""

    var body: some View {
        Form {
            Section("This Mac") {
                Toggle("Add finished videos to the TV app on this Mac", isOn: $addToTV)
            }

            Section("Another Mac") {
                Toggle("Also send finished videos to the TV app on another Mac", isOn: $addToRemoteTV)
                FolderRow(title: "Its “Automatically Add to TV” folder", path: remoteFolder) {
                    if let p = chooseFolder(prompt: "Use This Folder", message: "Choose the other Mac's “Automatically Add to TV” folder on the mounted network share.", start: remoteFolder) {
                        remoteFolder = p
                    }
                }
                .disabled(!addToRemoteTV)
                VStack(alignment: .leading, spacing: 4) {
                    Text("To set up the other Mac:").bold()
                    Text("1. On that Mac, turn on System Settings ▸ General ▸ Sharing ▸ File Sharing, and add its Movies folder as a shared folder.")
                    Text("2. On this Mac, connect to it in Finder (Go ▸ Connect to Server, or the Network sidebar).")
                    Text("3. Choose Movies ▸ TV ▸ Media ▸ Automatically Add to TV on the share above.")
                    Text("The other Mac's TV app imports anything placed there, metadata and artwork included.")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section("Streaming") {
                Text("To stream to Apple TVs, turn on Home Sharing on the Mac that holds the library (System Settings ▸ General ▸ Sharing ▸ Media Sharing) and on each Apple TV (Settings ▸ Users and Accounts ▸ Home Sharing). To copy to iPhone or iPad, sync from Finder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct EncodingSettings: View {
    @AppStorage(AppSettings.Key.preset) private var presetRaw = ConversionPreset.smart.rawValue
    @AppStorage(AppSettings.Key.useHardware) private var useHardware = true
    @AppStorage(AppSettings.Key.customCodec) private var codec = VideoCodecChoice.hevc.rawValue
    @AppStorage(AppSettings.Key.customMaxHeight) private var maxHeight = 0
    @AppStorage(AppSettings.Key.customQuality) private var quality = VideoQuality.balanced.rawValue
    @AppStorage(AppSettings.Key.customCopyCompatible) private var copyCompatible = true
    @AppStorage(AppSettings.Key.customSurround) private var surround = true
    @AppStorage(AppSettings.Key.customStereoBitrate) private var stereoBitrate = 192
    @AppStorage(AppSettings.Key.customSubtitles) private var subtitles = true
    @AppStorage(AppSettings.Key.customToneMap) private var toneMap = false
    @AppStorage(AppSettings.Key.deinterlace) private var deinterlace = DeinterlaceMode.automatic.rawValue

    var body: some View {
        Form {
            Section("Preset") {
                Picker("Default preset", selection: $presetRaw) {
                    ForEach(ConversionPreset.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Text(ConversionPreset(rawValue: presetRaw)?.explanation ?? "")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Use the Mac's hardware video encoder", isOn: $useHardware)
                Text("Hardware encoding (VideoToolbox) is many times faster. Software encoding (x264/x265) gives slightly smaller files at the same quality but takes much longer.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Interlaced video") {
                Picker("Deinterlace", selection: $deinterlace) {
                    ForEach(DeinterlaceMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Text("Automatic deinterlaces DVD, broadcast and camcorder video that's interlaced (found from the file, or a quick check of 500 frames). Interlaced H.264 is re-encoded rather than copied. Each video can override this in its Output drawer.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("HDR") {
                Text("HDR10, HLG and Dolby Vision are kept. Re-encoded HDR becomes HEVC 10-bit with its colour information, even if the preset says H.264. Dolby Vision profiles 5 and 8 are copied with their Dolby Vision tag; profile 7 (Blu-ray) keeps its HDR10 base layer, because the TV app can't play it.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Custom preset") {
                Picker("Video codec", selection: $codec) {
                    ForEach(VideoCodecChoice.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Maximum resolution", selection: $maxHeight) {
                    Text("Keep original").tag(0)
                    Text("4K (2160p)").tag(2160)
                    Text("1080p").tag(1080)
                    Text("720p").tag(720)
                    Text("480p").tag(480)
                }
                Picker("Quality", selection: $quality) {
                    ForEach(VideoQuality.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Toggle("Keep compatible video as-is instead of re-encoding", isOn: $copyCompatible)
                Picker("Stereo AAC bitrate", selection: $stereoBitrate) {
                    ForEach([128, 160, 192, 256, 320], id: \.self) { Text("\($0) kbit/s").tag($0) }
                }
                Toggle("Add a 5.1 surround track (AC3) when the source has one", isOn: $surround)
                Toggle("Keep subtitles", isOn: $subtitles)
                Toggle("Tone-map HDR to SDR", isOn: $toneMap)
                Text(FFmpegCapabilities.hasFilter("zscale")
                     ? "Turns HDR into a standard picture for older screens, instead of keeping HDR."
                     : "Needs ffmpeg's zscale filter, which this ffmpeg doesn't have, so HDR is kept with a note.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(presetRaw != ConversionPreset.custom.rawValue)
        }
        .formStyle(.grouped)
    }
}

private struct MetadataSettings: View {
    @AppStorage(AppSettings.Key.tmdbKey) private var tmdbKey = ""
    @AppStorage(AppSettings.Key.metadataLanguage) private var language = "en-US"
    @AppStorage(AppSettings.Key.tvdbKey) private var tvdbKey = ""
    @AppStorage(AppSettings.Key.tvdbPin) private var tvdbPin = ""
    @AppStorage(AppSettings.Key.tvShowSource) private var tvSource = TVShowSource.tmdbFirst.rawValue
    @State private var testing = false
    @State private var testResult: String?
    @State private var remembered = MatchMemory.count

    var body: some View {
        Form {
            Section("TMDb (The Movie Database)") {
                SecureField("API key or Read Access Token", text: $tmdbKey)
                TextField("Language", text: $language)
                    .help("TMDb language code, for example en-US, en-GB, fr-FR")
                Link("Get a free key at themoviedb.org/settings/api",
                     destination: URL(string: "https://www.themoviedb.org/settings/api")!)
                    .font(.caption)
            }
            Section("TheTVDB") {
                SecureField("API key", text: $tvdbKey)
                TextField("Subscriber PIN (only for user-supported keys)", text: $tvdbPin)
                HStack {
                    Button("Test") { Task { await test() } }
                        .disabled(tvdbKey.isEmpty || testing)
                    if testing { ProgressView().controlSize(.small) }
                    if let testResult { Text(testResult).font(.caption).foregroundStyle(.secondary) }
                }
                Link("Get a key at thetvdb.com/api-information",
                     destination: URL(string: "https://thetvdb.com/api-information")!)
                    .font(.caption)
                Text("The key is kept in MangoFlicks' settings on this Mac only.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("TV shows") {
                Picker("TV show source", selection: $tvSource) {
                    ForEach(TVShowSource.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                Text("The other source is asked when the first finds no show or doesn't know the episode. TheTVDB also adds its posters and backgrounds to the artwork browser.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Remembered matches") {
                HStack {
                    Text(remembered == 1 ? "1 file name pattern remembered" : "\(remembered) file name patterns remembered")
                    Spacer()
                    Button("Forget All") {
                        MatchMemory.forgetAll()
                        remembered = 0
                    }
                    .disabled(remembered == 0)
                }
                Text("When you pick a match or confirm one, MangoFlicks remembers it for that show or film name, so the next file is matched the same way.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { remembered = MatchMemory.count }
    }

    private func test() async {
        testing = true
        testResult = nil
        defer { testing = false }
        do {
            try await TVDBClient(key: tvdbKey.trimmingCharacters(in: .whitespacesAndNewlines),
                                 pin: tvdbPin.trimmingCharacters(in: .whitespacesAndNewlines)).test()
            testResult = "✓ Signed in to TheTVDB."
        } catch {
            testResult = error.localizedDescription
        }
    }
}

private struct ToolsSettings: View {
    @AppStorage(AppSettings.Key.ffmpegFolder) private var ffmpegFolder = ""
    @State private var refresh = 0

    var body: some View {
        Form {
            Section("Tools") {
                tool("ffmpeg")
                tool("ffprobe")
                tool("AtomicParsley", label: "AtomicParsley (optional)")
            }
            .id(refresh)
            Section("Where MangoFlicks looks") {
                Text("1. The copies built into MangoFlicks, which the downloaded app includes\n2. Homebrew (/opt/homebrew/bin, /usr/local/bin)\n3. Your tools folder below")
                    .font(.caption).foregroundStyle(.secondary)
                FolderRow(title: "Tools folder", path: ffmpegFolder) {
                    if let p = chooseFolder(prompt: "Use This Folder", message: "Choose a folder that holds ffmpeg and ffprobe.", start: ffmpegFolder) {
                        ffmpegFolder = p
                    }
                }
                if !ffmpegFolder.isEmpty {
                    Button("Clear Tools Folder") { ffmpegFolder = "" }
                }
                Text("Nothing to install: the downloaded app carries its own ffmpeg, ffprobe and AtomicParsley. Homebrew copies are only used by builds made without them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: ffmpegFolder) { refresh += 1 }
    }

    private func tool(_ name: String, label: String? = nil) -> some View {
        let found = FFmpegLocator.locate(name)
        return LabeledContent(label ?? name) {
            VStack(alignment: .trailing, spacing: 2) {
                Text(found?.url.path ?? "Not found").lineLimit(1).truncationMode(.middle)
                if let origin = found?.origin { Text(origin.rawValue).font(.caption).foregroundStyle(.secondary) }
            }
        }
    }
}

private struct AppearanceSettings: View {
    @AppStorage(AppSettings.Key.appearance) private var appearance = AppAppearance.system.rawValue
    @AppStorage(AppSettings.Key.groupShows) private var groupShows = true
    @AppStorage(AppSettings.Key.movieArtStyle) private var movieArt = MovieArtStyle.poster.rawValue
    @AppStorage(AppSettings.Key.tvArtStyle) private var tvArt = TVArtStyle.seasonPoster.rawValue
    @AppStorage(AppSettings.Key.defaultMode) private var mode = ProcessingMode.convert.rawValue

    var body: some View {
        Form {
            Section("Look") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(AppAppearance.allCases) { Text($0.label).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
                .onChange(of: appearance) { _, new in AppAppearance.apply(new) }
                Text("Match the Mac switches between light and dark with System Settings ▸ Appearance, including Auto.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Group TV episodes by show, in episode order", isOn: $groupShows)
                Text("Podcasts and education series are grouped the same way. Films and home videos get their own sections.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Artwork style") {
                Picker("Films", selection: $movieArt) {
                    ForEach(MovieArtStyle.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("TV episodes", selection: $tvArt) {
                    ForEach(TVArtStyle.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Text("Landscape artwork fills the TV app's rows. You can still browse every variation for a single video from its Metadata drawer.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("New videos") {
                Picker("Processing", selection: $mode) {
                    ForEach(ProcessingMode.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Text((ProcessingMode(rawValue: mode) ?? .convert).explanation)
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct SubtitleSettings: View {
    @AppStorage(AppSettings.Key.openSubtitlesKey) private var apiKey = ""
    @AppStorage(AppSettings.Key.wyzieKey) private var wyzieKey = ""
    @AppStorage(AppSettings.Key.subdlKey) private var subdlKey = ""
    @AppStorage(AppSettings.Key.subtitleProvider) private var provider = "both"
    @AppStorage(AppSettings.Key.openSubtitlesUser) private var user = ""
    @AppStorage(AppSettings.Key.subtitleLanguages) private var languages = "en"
    @State private var password = ""
    @State private var saved = false

    var body: some View {
        Form {
            Section("Search") {
                Picker("Search in", selection: $provider) {
                    Text("All sources").tag("both")
                    ForEach(SubtitleProvider.allCases) { Text($0.label).tag($0.rawValue) }
                }
            }
            Section("Wyzie Subs") {
                SecureField("API key", text: $wyzieKey)
                Text("Searches many subtitle sites at once. Free keys allow 1,000 requests a day.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("SubDL") {
                SecureField("API key", text: $subdlKey)
                Link("Get a free key at subdl.com/panel", destination: URL(string: "https://subdl.com/panel")!)
                    .font(.caption)
            }
            Section("OpenSubtitles.com") {
                SecureField("API key", text: $apiKey)
                Link("Create a free API consumer at opensubtitles.com/consumers",
                     destination: URL(string: "https://www.opensubtitles.com/consumers")!)
                    .font(.caption)
                TextField("Username (optional)", text: $user)
                HStack {
                    SecureField("Password", text: $password)
                    Button(saved ? "Saved" : "Save to Keychain") {
                        guard !user.isEmpty, !password.isEmpty else { return }
                        Keychain.save(password, account: user)
                        OpenSubtitlesClient.resetLogin()
                        password = ""
                        saved = true
                    }
                    .disabled(user.isEmpty || password.isEmpty)
                }
                Text("Signing in raises the daily download limit. The password is kept in your Keychain, not in MangoFlicks' settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Languages") {
                TextField("Search languages", text: $languages)
                Text("Two-letter codes separated by commas, for example en,fr,es.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}

private struct RulesSettings: View {
    @State private var rules: [MetadataRule] = RulesEngine.rules

    var body: some View {
        Form {
            Section {
                if rules.isEmpty {
                    Text("No rules yet. Rules run when you add a video, for example “If folder path contains Kids, use preset Small file”.")
                        .foregroundStyle(.secondary)
                }
                ForEach($rules) { $rule in
                    RuleRow(rule: $rule) { rules.removeAll { $0.id == rule.id } }
                }
                Button {
                    rules.append(MetadataRule())
                } label: {
                    Label("Add Rule", systemImage: "plus")
                }
            } header: {
                Text("If … then")
            }
        }
        .formStyle(.grouped)
        .onChange(of: rules) { _, new in RulesEngine.rules = new }
    }
}

private struct RuleRow: View {
    @Binding var rule: MetadataRule
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle("", isOn: $rule.enabled).labelsHidden()
                Text("If")
                Picker("", selection: $rule.field) {
                    ForEach(MetadataRule.Field.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize()
                Picker("", selection: $rule.comparison) {
                    ForEach(MetadataRule.Comparison.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize()
                TextField("value", text: $rule.value)
                Button(action: remove) { Image(systemName: "minus.circle") }.buttonStyle(.plain)
            }
            HStack {
                Text("then").padding(.leading, 30)
                Picker("", selection: $rule.action) {
                    ForEach(MetadataRule.Action.allCases) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize()
                if rule.action.needsValue { valueField }
            }
        }
        .disabled(false)
        .opacity(rule.enabled ? 1 : 0.6)
    }

    @ViewBuilder private var valueField: some View {
        switch rule.action {
        case .setKind:
            Picker("", selection: $rule.actionValue) {
                ForEach(MediaKind.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            .labelsHidden()
        case .setPreset:
            Picker("", selection: $rule.actionValue) {
                ForEach(ConversionPreset.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .labelsHidden()
        case .setMode:
            Picker("", selection: $rule.actionValue) {
                ForEach(ProcessingMode.allCases) { Text($0.label).tag($0.rawValue) }
            }
            .labelsHidden()
        case .setDestination:
            HStack {
                Text(rule.actionValue.isEmpty ? "No folder" : rule.actionValue)
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                Button("Choose…") {
                    if let path = chooseFolder(prompt: "Choose", message: "Save matching videos here", start: rule.actionValue) {
                        rule.actionValue = path
                    }
                }
            }
        default:
            TextField("value", text: $rule.actionValue)
        }
    }
}
