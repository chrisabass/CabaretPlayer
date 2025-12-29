import Foundation
import UniformTypeIdentifiers
import CoreTransferable
import os.log

private let songLogger = Logger(subsystem: "com.cabaret.CabaretPlayer", category: "Song")

struct Song: Identifiable, Hashable, Codable, Transferable {
    let id: UUID
    let url: URL?
    var title: String
    var duration: TimeInterval?
    var isPauseTrack: Bool
    var securityScopedBookmark: Data?
    var peakLevel: Float?  // Peak audio level in dB for normalization (0.0 = max, negative values = quieter)
    var waveformSamples: [Float]?  // Cached waveform data for quick display

    init(url: URL) {
        self.id = UUID()
        self.url = url
        self.title = url.deletingPathExtension().lastPathComponent
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " - ")
        self.isPauseTrack = false
        // Try to create a security-scoped bookmark
        self.securityScopedBookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    init(pauseTitle: String, pauseDuration: TimeInterval = 60) {
        self.id = UUID()
        self.url = nil
        self.title = pauseTitle.isEmpty ? "— PAUSE —" : pauseTitle
        self.isPauseTrack = true
        self.duration = pauseDuration  // Default 1 minute for pause/announcement
        self.securityScopedBookmark = nil
    }

    /// Returns a URL with security scope started, caller must call stopAccessingSecurityScopedResource when done
    func accessSecurityScopedURL() -> URL? {
        guard let url = url else {
            songLogger.error("❌ accessSecurityScopedURL: No URL for \(self.title)")
            return nil
        }

        songLogger.info("🔐 accessSecurityScopedURL: Attempting access for \(self.title)")
        songLogger.info("   URL: \(url.path)")
        songLogger.info("   Has bookmark: \(self.securityScopedBookmark != nil)")

        // Try to resolve from bookmark first
        if let bookmarkData = securityScopedBookmark {
            var isStale = false
            do {
                let resolvedURL = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
                let accessGranted = resolvedURL.startAccessingSecurityScopedResource()
                songLogger.info("   Bookmark resolved: \(resolvedURL.path), stale: \(isStale), access: \(accessGranted)")
                if isStale {
                    songLogger.warning("⚠️ Bookmark is stale for \(self.title)")
                }
                return resolvedURL
            } catch {
                songLogger.error("❌ Failed to resolve bookmark for \(self.title): \(error.localizedDescription)")
            }
        }

        // Fallback to direct URL access
        let accessGranted = url.startAccessingSecurityScopedResource()
        songLogger.info("   Direct URL access: \(accessGranted)")

        // Check if file actually exists
        let fileExists = FileManager.default.fileExists(atPath: url.path)
        songLogger.info("   File exists: \(fileExists)")

        if !fileExists {
            songLogger.error("❌ File does not exist at path: \(url.path)")
            return nil
        }

        // Check if file is readable
        let isReadable = FileManager.default.isReadableFile(atPath: url.path)
        songLogger.info("   File readable: \(isReadable)")

        if !isReadable {
            songLogger.error("❌ File is not readable (sandbox access denied): \(url.path)")
            return nil
        }

        return url
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    static func == (lhs: Song, rhs: Song) -> Bool {
        lhs.id == rhs.id
    }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .song)
    }
}

extension UTType {
    static var song: UTType {
        UTType(exportedAs: "com.cabaret.song")
    }

    static var cabaretPlaylist: UTType {
        UTType(exportedAs: "com.cabaret.playlist", conformingTo: .json)
    }
}
