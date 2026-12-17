import Foundation
import AppKit

/// Grabs single frames from videos with ffmpeg (used for the queue grid and the preview scrubber).
enum Thumbnailer {
    static var cacheFolder: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("MangoFlicks/Frames", isDirectory: true)
    }

    static func frame(of video: URL, at seconds: Double, width: Int = 640) async -> URL? {
        guard let ffmpeg = FFmpegLocator.ffmpeg else { return nil }
        try? FileManager.default.createDirectory(at: cacheFolder, withIntermediateDirectories: true)
        let key = "\(video.path.hashValue)-\(Int(seconds * 10))-\(width)"
        let out = cacheFolder.appendingPathComponent("\(key).jpg")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        let args = ["-hide_banner", "-y", "-nostdin", "-loglevel", "error",
                    "-ss", String(format: "%.2f", max(0, seconds)), "-i", video.path,
                    "-frames:v", "1", "-vf", "scale=\(width):-2", "-q:v", "4", out.path]
        do {
            try await ProcessRunner().run(ffmpeg, args)
            return FileManager.default.fileExists(atPath: out.path) ? out : nil
        } catch {
            return nil
        }
    }
}

/// Shows overall queue progress on the Dock icon.
@MainActor
enum DockProgress {
    weak static var store: QueueStore?
    private static var indicator: NSProgressIndicator?

    static func set(_ fraction: Double?, paused: Bool = false) {
        let tile = NSApplication.shared.dockTile
        guard let fraction else {
            tile.contentView = nil
            tile.badgeLabel = nil
            tile.display()
            indicator = nil
            return
        }
        if indicator == nil {
            let view = NSImageView(frame: NSRect(origin: .zero, size: tile.size))
            view.image = NSApplication.shared.applicationIconImage
            let bar = NSProgressIndicator(frame: NSRect(x: tile.size.width * 0.1, y: tile.size.height * 0.08,
                                                        width: tile.size.width * 0.8, height: 14))
            bar.style = .bar
            bar.isIndeterminate = false
            bar.minValue = 0
            bar.maxValue = 1
            view.addSubview(bar)
            tile.contentView = view
            indicator = bar
        }
        indicator?.doubleValue = fraction
        tile.badgeLabel = paused ? "❚❚" : nil
        tile.display()
    }
}

// MARK: - Rules

/// An "if … then …" rule applied to each video when it's added.
struct MetadataRule: Identifiable, Codable, Equatable {
    enum Field: String, Codable, CaseIterable, Identifiable {
        case fileName, folderPath, kind, showName, resolution
        var id: String { rawValue }
        var label: String {
            switch self {
            case .fileName: return "File name"
            case .folderPath: return "Folder path"
            case .kind: return "Kind"
            case .showName: return "Show name"
            case .resolution: return "Video height (lines)"
            }
        }
    }
    enum Comparison: String, Codable, CaseIterable, Identifiable {
        case contains, doesNotContain, equals, atLeast, below
        var id: String { rawValue }
        var label: String {
            switch self {
            case .contains: return "contains"
            case .doesNotContain: return "doesn't contain"
            case .equals: return "is"
            case .atLeast: return "is at least"
            case .below: return "is below"
            }
        }
    }
    enum Action: String, Codable, CaseIterable, Identifiable {
        case setKind, setGenre, setPreset, setMode, setDestination, skipTVImport, addToQueue
        var id: String { rawValue }
        var label: String {
            switch self {
            case .setKind: return "Set kind to"
            case .setGenre: return "Set genre to"
            case .setPreset: return "Use preset"
            case .setMode: return "Use processing mode"
            case .setDestination: return "Save to folder"
            case .skipTVImport: return "Don't add to the TV app"
            case .addToQueue: return "Add to the encoding queue"
            }
        }
        var needsValue: Bool { self != .skipTVImport && self != .addToQueue }
    }

    var id = UUID()
    var enabled = true
    var field: Field = .fileName
    var comparison: Comparison = .contains
    var value = ""
    var action: Action = .setGenre
    var actionValue = ""

    var summary: String {
        let then = action.needsValue ? "\(action.label) \(actionValue)" : action.label
        return "If \(field.label.lowercased()) \(comparison.label) “\(value)”, \(then.lowercased())"
    }
}

@MainActor
enum RulesEngine {
    static var rules: [MetadataRule] {
        get {
            guard let data = UserDefaults.standard.data(forKey: AppSettings.Key.rules),
                  let list = try? JSONDecoder().decode([MetadataRule].self, from: data) else { return [] }
            return list
        }
        set {
            UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: AppSettings.Key.rules)
        }
    }

    static func matches(_ rule: MetadataRule, _ job: ConversionJob) -> Bool {
        let subject: String
        switch rule.field {
        case .fileName: subject = job.sourceURL.lastPathComponent
        case .folderPath: subject = job.sourceURL.deletingLastPathComponent().path
        case .kind: subject = job.metadata.kind.rawValue
        case .showName: subject = job.metadata.showName
        case .resolution: subject = String(job.probe?.video?.height ?? 0)
        }
        let a = subject.lowercased()
        let b = rule.value.lowercased()
        switch rule.comparison {
        case .contains: return !b.isEmpty && a.contains(b)
        case .doesNotContain: return !a.contains(b)
        case .equals: return a == b
        case .atLeast: return (Double(a) ?? 0) >= (Double(b) ?? .infinity)
        case .below: return (Double(a) ?? .infinity) < (Double(b) ?? 0)
        }
    }

    static func apply(to job: ConversionJob) {
        for rule in rules where rule.enabled && matches(rule, job) {
            let v = rule.actionValue
            switch rule.action {
            case .setKind:
                if let kind = MediaKind.allCases.first(where: { $0.rawValue.lowercased() == v.lowercased() }) {
                    job.metadata.kind = kind
                }
            case .setGenre: job.metadata.genre = v
            case .setPreset:
                job.presetOverride = ConversionPreset.allCases.first { $0.rawValue == v || $0.label == v }
            case .setMode:
                job.mode = ProcessingMode.allCases.first { $0.rawValue == v || $0.label == v } ?? job.mode
            case .setDestination:
                if !v.isEmpty { job.destinationOverride = URL(fileURLWithPath: v, isDirectory: true) }
            case .skipTVImport:
                job.addToTV = false
                job.addToRemoteTV = false
            case .addToQueue:
                job.queued = true
            }
            job.appliedRules.append(rule.summary)
        }
    }
}
