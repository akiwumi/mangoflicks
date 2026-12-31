import SwiftUI
import AppKit
import UserNotifications

/// Handles files dropped on the Dock icon or opened with MangoFlicks from Finder, mangoflicks:// links,
/// notifications, and saving the queue and stopping the converter on quit.
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    @MainActor static var store: QueueStore?
    @MainActor static var pending: [URL] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        Notifier.setUp(delegate: self)
        // Skip the splash when macOS started the app to open a file, a link or a script command.
        let ordinaryLaunch = notification.userInfo?[NSApplication.launchIsDefaultUserInfoKey] as? Bool ?? true
        if ordinaryLaunch {
            MainActor.assumeIsolated { SplashController.showAtLaunch() }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        let links = urls.filter { $0.scheme?.lowercased() == "mangoflicks" }
        let files = urls.filter { $0.isFileURL }
        Task { @MainActor in
            if !files.isEmpty {
                if let store = AppDelegate.store { store.add(urls: files) } else { AppDelegate.pending += files }
            }
            links.forEach(ScriptBridge.handle)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        MainActor.assumeIsolated {
            // Saved first, so the video being converted comes back waiting in the queue.
            AppDelegate.store?.saveNow()
            AppDelegate.store?.stopForQuit()
        }
    }

    /// Shows notifications even while MangoFlicks is the frontmost app.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

@main
struct MangoFlicksApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store: QueueStore
    @AppStorage("flatSection") private var flatSection = FlatSection.toConvert.rawValue
    @AppStorage("inspectorTab") private var inspectorTab = InspectorTab.metadata.rawValue
    @AppStorage("showInspector") private var showInspector = true
    @AppStorage(PosterSize.key) private var posterSize = PosterSize.standard
    @AppStorage(AppSettings.Key.showMenuBar) private var showMenuBar = true

    init() {
        AppSettings.registerDefaults()
        // Makes `swift run` behave like a normal app (Dock icon, key window).
        NSApplication.shared.setActivationPolicy(.regular)
        let store = QueueStore()
        _store = State(initialValue: store)
        // Scripts and mangoflicks:// links can arrive before the window exists.
        AppDelegate.store = store
    }

    var body: some Scene {
        WindowGroup("MangoFlicks", id: "main") {
            ContentView()
                .environment(store)
                .frame(minWidth: 900, minHeight: 560)
                .onAppear {
                    NSApplication.shared.activate(ignoringOtherApps: true)
                    AppDelegate.store = store
                    TestHooks.run(store: store)
                    if !AppDelegate.pending.isEmpty {
                        store.add(urls: AppDelegate.pending)
                        AppDelegate.pending = []
                    }
                }
        }
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About MangoFlicks") { SplashController.showAbout() }
                Button("Acknowledgements") {
                    if let url = Bundle.main.url(forResource: "THIRD-PARTY-NOTICES", withExtension: "txt") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
            CommandGroup(after: .newItem) {
                Button("Add Videos…") { store.showImporter = true }
                    .keyboardShortcut("o")
                Button("Add Folder…") { store.showFolderImporter = true }
                    .keyboardShortcut("o", modifiers: [.command, .shift])
            }
            CommandGroup(before: .sidebar) {
                ForEach(Array(FlatSection.allCases.enumerated()), id: \.element) { n, sec in
                    Button(sec.label) { flatSection = sec.rawValue }
                        .keyboardShortcut(KeyEquivalent(Character(String(n + 1))), modifiers: .command)
                }
                Divider()
                Button(showInspector ? "Hide Details" : "Show Details") { showInspector.toggle() }
                    .keyboardShortcut("i", modifiers: .command)
                ForEach(Array(InspectorTab.allCases.enumerated()), id: \.element) { n, tab in
                    Button("Show \(tab.label)") { inspectorTab = tab.rawValue; showInspector = true }
                        .keyboardShortcut(KeyEquivalent(Character(String(n + 1))), modifiers: [.command, .option])
                }
                Divider()
                Button("Bigger Posters") { posterSize = PosterSize.bigger(posterSize) }
                    .keyboardShortcut("+", modifiers: .command)
                    .disabled(posterSize >= PosterSize.range.upperBound)
                Button("Smaller Posters") { posterSize = PosterSize.smaller(posterSize) }
                    .keyboardShortcut("-", modifiers: .command)
                    .disabled(posterSize <= PosterSize.range.lowerBound)
                Button("Standard Poster Size") { posterSize = PosterSize.standard }
                    .keyboardShortcut("0", modifiers: .command)
                Divider()
            }
            CommandMenu("Controls") {
                Button(store.isRunning ? "Converting…" : "Start") { store.start() }
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(store.isRunning || !store.hasReadyJobs)
                Button(store.isPaused ? "Resume" : "Pause") { store.togglePause() }
                    .keyboardShortcut("p", modifiers: [.command, .option])
                    .disabled(!store.isRunning)
                Button("Stop After Current Video") { store.stopAfterCurrent() }
                    .disabled(!store.isRunning)
                Button("Stop Now") { store.stop() }
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(!store.isRunning)
                Divider()
                Button("Next Video") { store.selectAdjacent(1, in: store.jobs) }
                    .keyboardShortcut("]", modifiers: .command)
                    .disabled(store.jobs.isEmpty)
                Button("Previous Video") { store.selectAdjacent(-1, in: store.jobs) }
                    .keyboardShortcut("[", modifiers: .command)
                    .disabled(store.jobs.isEmpty)
            }
            CommandMenu("Video") {
                let job = store.selectedJob
                VideoDetailsCommands(job: job)
                    .environment(store)
                Divider()
                Button("Add to Queue") { if let job { store.enqueue([job]) } }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(job == nil || job?.queued == true)
                Button("Remove from Queue") { if let job { store.dequeue([job]) } }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(job?.queued != true)
                Divider()
                Button("Show Original in Finder") { if let job { NSWorkspace.shared.activateFileViewerSelecting([job.sourceURL]) } }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(job == nil)
                Button("Show Converted File in Finder") {
                    if let job, case .done(let url) = job.status { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                .disabled(!(job?.isFinishedSuccessfully ?? false))
                Button("Show in TV App") { if let job { store.showInTV(job) } }
                    .disabled(!(job?.isFinishedSuccessfully ?? false))
                Divider()
                Button("Remove from List") { store.removeSelected() }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(store.selectedIDs.isEmpty)
            }
            CommandMenu("Queue") {
                Button("Queue All Ready Videos") { store.queueAll() }
                Button("Look Up Details for All") { store.lookupAll() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Divider()
                Button("Select All Videos") { store.selectAll() }
                    .keyboardShortcut("a", modifiers: [.command, .option])
                    .disabled(store.jobs.isEmpty)
                Divider()
                Button("Move to Top") { store.move(store.movingIDs(for: nil), .top) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option, .shift])
                    .disabled(store.selectedIDs.isEmpty)
                Button("Move Up") { store.move(store.movingIDs(for: nil), .up) }
                    .keyboardShortcut(.upArrow, modifiers: [.command, .option])
                    .disabled(store.selectedIDs.isEmpty)
                Button("Move Down") { store.move(store.movingIDs(for: nil), .down) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option])
                    .disabled(store.selectedIDs.isEmpty)
                Button("Move to Bottom") { store.move(store.movingIDs(for: nil), .bottom) }
                    .keyboardShortcut(.downArrow, modifiers: [.command, .option, .shift])
                    .disabled(store.selectedIDs.isEmpty)
                Divider()
                Button("Clear Finished") { store.clearFinished() }
                    .keyboardShortcut("k", modifiers: [.command, .shift])
                    .disabled(!store.jobs.contains { if case .done = $0.status { return true } else { return false } })
            }
        }

        Settings {
            SettingsView()
                .environment(store)
        }

        MenuBarExtra(isInserted: $showMenuBar) {
            MenuBarContent()
                .environment(store)
        } label: {
            Image(systemName: store.isRunning ? (store.isPaused ? "pause.circle" : "film.stack.fill") : "film.stack")
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu-bar item: the video being converted, its progress, and Start / Pause / Resume.
struct MenuBarContent: View {
    @Environment(QueueStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MangoFlicks").font(.headline)
            if let job = store.currentJob {
                VStack(alignment: .leading, spacing: 4) {
                    Text(job.metadata.outputBaseName).font(.callout.weight(.medium)).lineLimit(2)
                    Text(stage(job)).font(.caption).foregroundStyle(.secondary)
                    if let p = fraction(job) {
                        ProgressView(value: p).controlSize(.small)
                    } else {
                        ProgressView().progressViewStyle(.linear).controlSize(.small)
                    }
                }
            } else {
                Text(store.isRunning ? "Getting the next video ready…" : "Nothing is converting.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Text("\(store.queuedJobs.count) waiting in the queue").font(.caption).foregroundStyle(.secondary)
            HStack {
                if store.isRunning {
                    Button {
                        store.togglePause()
                    } label: {
                        Label(store.isPaused ? "Resume" : "Pause", systemImage: store.isPaused ? "play.fill" : "pause.fill")
                    }
                    Button {
                        store.stop()
                    } label: {
                        Label("Stop", systemImage: "stop.fill")
                    }
                } else {
                    Button {
                        store.start()
                    } label: {
                        Label("Start Queue", systemImage: "play.fill")
                    }
                    .disabled(!store.hasReadyJobs)
                }
            }
            .glassButton()
            Divider()
            HStack {
                Button("Open MangoFlicks") { showWindow() }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 290)
    }

    private func stage(_ job: ConversionJob) -> String {
        switch job.status {
        case .readingSubtitles(let p): return "Reading subtitles… \(Int(p * 100))%"
        case .converting(let p): return store.isPaused ? "Paused at \(Int(p * 100))%" : "Converting \(Int(p * 100))% \(job.speed)"
        case .tagging: return "Tagging"
        case .copying(let p): return job.copyLabel(p)
        case .importing: return "Adding to the TV app"
        default: return ""
        }
    }

    private func fraction(_ job: ConversionJob) -> Double? {
        switch job.status {
        case .readingSubtitles(let p), .converting(let p), .copying(let p): return p
        default: return nil
        }
    }

    private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.identifier?.rawValue.hasPrefix("main") == true }) {
            window.makeKeyAndOrderFront(nil)
        } else if !NSApp.windows.contains(where: { $0.isVisible && $0.canBecomeMain }) {
            openWindow(id: "main")
        }
    }
}
