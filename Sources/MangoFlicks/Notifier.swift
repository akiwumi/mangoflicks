import Foundation
import UserNotifications

/// Mac notifications when a video finishes or fails, and when the whole queue is done.
/// Permission is asked the first time one is sent.
@MainActor
enum Notifier {
    /// Notifications need a real app bundle (not `swift run`).
    static var isAvailable: Bool {
        Bundle.main.bundleURL.pathExtension == "app" && Bundle.main.bundleIdentifier != nil
    }

    static func setUp(delegate: UNUserNotificationCenterDelegate) {
        guard isAvailable else { return }
        UNUserNotificationCenter.current().delegate = delegate
    }

    static func jobFinished(_ job: ConversionJob, output: URL) {
        guard AppSettings.notifyDone else { return }
        let m = job.metadata
        let title = m.kind == .tvShow ? "\(m.showName.isEmpty ? "Episode" : m.showName) \(m.episodeID)" : m.displayTitle
        var body = m.kind == .tvShow ? "“\(m.displayTitle)” is ready" : "Ready"
        body += job.addToTV ? " and in the TV app." : ": \(output.lastPathComponent)"
        if let problem = job.subtitleProblem { body += " Check the subtitles: \(problem)" }
        post(title: "Converted: \(title)", body: body, artwork: m.posterURL, id: job.id.uuidString)
    }

    static func jobFailed(_ job: ConversionJob, reason: String) {
        guard AppSettings.notifyFailed else { return }
        let name = job.metadata.title.isEmpty ? job.sourceURL.lastPathComponent : job.metadata.outputBaseName
        post(title: "Couldn't convert \(name)", body: String(reason.prefix(240)), artwork: nil, id: job.id.uuidString)
    }

    static func queueFinished(done: Int, failed: Int) {
        guard AppSettings.notifyQueue else { return }
        var body = "\(done) video\(done == 1 ? "" : "s") converted"
        if failed > 0 { body += ", \(failed) failed" }
        post(title: "MangoFlicks queue finished", body: body + ".", artwork: nil, id: "queue-finished")
    }

    private static func post(title: String, body: String, artwork: URL?, id: String) {
        guard isAvailable else { return }
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            if settings.authorizationStatus == .notDetermined {
                guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            } else if settings.authorizationStatus == .denied {
                return
            }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            if let attachment = await attachment(for: artwork) { content.attachments = [attachment] }
            try? await center.add(UNNotificationRequest(identifier: id + "-" + UUID().uuidString, content: content, trigger: nil))
        }
    }

    /// The poster, copied to a temporary file (the notification takes ownership of it).
    private static func attachment(for url: URL?) async -> UNNotificationAttachment? {
        guard let url else { return nil }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("mangoflicks-note-\(UUID().uuidString)")
            .appendingPathExtension(url.pathExtension.isEmpty ? "jpg" : url.pathExtension.lowercased())
        if url.isFileURL {
            guard (try? FileManager.default.copyItem(at: url, to: tmp)) != nil else { return nil }
        } else {
            guard let fetched = try? await ArtworkFetcher.localFile(for: url),
                  (try? FileManager.default.moveItem(at: fetched.url, to: tmp)) != nil else { return nil }
        }
        return try? UNNotificationAttachment(identifier: "poster", url: tmp, options: nil)
    }
}
