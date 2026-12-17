import Foundation
import AppKit

enum TVAppImporterError: LocalizedError {
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .failed(let message): return "Couldn't add to the TV app: \(message)"
        }
    }
}

/// Adds a finished file to the TV app's library, from where Home Sharing streams it
/// to Apple TVs and Finder syncs it to iPhone and iPad.
enum TVAppImporter {
    /// The TV app's watch folder. Anything copied here is imported automatically.
    static var autoAddFolder: URL? {
        let movies = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies/TV")
        let candidates = [
            movies.appendingPathComponent("Media.localized/Automatically Add to TV.localized"),
            movies.appendingPathComponent("Media/Automatically Add to TV.localized"),
        ]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// Copies the file into another Mac's "Automatically Add to TV" folder, shared over the network
    /// (File Sharing / SMB) and mounted on this Mac. That Mac's TV app imports it by itself.
    static func sendToOtherMac(_ file: URL, folder: URL?) async throws {
        guard let folder else {
            throw TVAppImporterError.failed("choose the other Mac's “Automatically Add to TV” folder in Settings.")
        }
        guard VolumeInfo.isReachable(folder), FileManager.default.fileExists(atPath: folder.path) else {
            throw TVAppImporterError.failed("the other Mac's folder \(folder.path) isn't connected. Mount the share and use Convert Again.")
        }
        let destination = folder.appendingPathComponent(file.lastPathComponent)
        // Copy under a hidden name first so the TV app never picks up a half-copied file.
        let staging = folder.appendingPathComponent(".\(file.lastPathComponent).copying")
        try await Task.detached {
            let fm = FileManager.default
            try? fm.removeItem(at: staging)
            try fm.copyItem(at: file, to: staging)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.moveItem(at: staging, to: destination)
        }.value
    }

    /// Must be called on the main thread (NSAppleScript).
    @MainActor
    static func add(_ file: URL) throws {
        let escaped = file.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
        tell application "TV"
            add (POSIX file "\(escaped)")
        end tell
        """
        var errorInfo: NSDictionary?
        if let script = NSAppleScript(source: source) {
            script.executeAndReturnError(&errorInfo)
            if errorInfo == nil { return }
        }
        // Fall back to the watch folder (works even if Automation permission was refused).
        if let folder = autoAddFolder {
            do {
                try FileManager.default.copyItem(at: file, to: folder.appendingPathComponent(file.lastPathComponent))
                return
            } catch {
                throw TVAppImporterError.failed(error.localizedDescription)
            }
        }
        let message = (errorInfo?[NSAppleScript.errorMessage] as? String) ?? "unknown error"
        throw TVAppImporterError.failed(message)
    }
}
