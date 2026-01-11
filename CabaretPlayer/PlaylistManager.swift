import Foundation
import SwiftUI
import UniformTypeIdentifiers
import os.log
import AppKit
import AVFoundation

private let logger = Logger(subsystem: "com.cabaret.CabaretPlayer", category: "PlaylistManager")

@MainActor
class PlaylistManager: ObservableObject {
    @Published var songs: [Song] = []
    @Published var currentIndex: Int = 0
    @Published var coverImage: NSImage?
    @Published var coverImageBookmark: Data?
    @Published var currentPlaylistURL: URL?  // Track current file for Save
    @Published var hasUnsavedChanges: Bool = false
    @Published var sourceFolderURL: URL?  // Track source folder for copying files
    @Published var isLocked: Bool = false  // Lock playlist for run of show (prevents reordering)
    @Published var isNormalizationEnabled: Bool = true  // Enable audio normalization
    @Published var isAnalyzingAudio: Bool = false  // True while analyzing audio peaks
    @Published var isPreloadingWaveforms: Bool = false  // True while preloading waveforms
    @Published var waveformProgress: Double = 0  // Progress 0.0 to 1.0
    @Published var waveformsProcessed: Int = 0  // Number of waveforms processed
    @Published var waveformsTotal: Int = 0  // Total waveforms to process
    var sourceFolderBookmark: Data?  // Bookmark for source folder access

    /// Unique identifier for this playlist - used for the playlist's music folder
    @Published var playlistId: UUID = UUID()

    // MARK: - Persistence Keys
    private enum PersistenceKeys {
        static let lastPlaylistBookmark = "lastPlaylistBookmark"
        static let lastFolderBookmark = "lastFolderBookmark"
        static let lastSourceType = "lastSourceType"  // "playlist" or "folder"
    }

    // MARK: - Playlist Music Folder

    /// Returns the folder URL for this specific playlist's music files
    /// The folder is located next to the playlist file: {playlist_directory}/{playlist_name}_files/
    /// This ensures we have write access since the user chose this directory when saving the playlist
    var playlistFolderURL: URL {
        // If we have a playlist file, create folder next to it
        if let playlistURL = currentPlaylistURL {
            let playlistName = playlistURL.deletingPathExtension().lastPathComponent
            let parentDir = playlistURL.deletingLastPathComponent()
            return parentDir.appendingPathComponent("\(playlistName)_files")
        }

        // Fallback: use the source folder if available
        if let sourceFolder = sourceFolderURL {
            return sourceFolder.appendingPathComponent("CabaretPlayer_\(playlistId.uuidString)")
        }

        // Last resort: use container's Music folder (sandboxed but always writable)
        let containerMusicURL = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first!
        return containerMusicURL.appendingPathComponent("CabaretPlayer").appendingPathComponent(playlistId.uuidString)
    }

    /// Ensures the playlist-specific music folder exists and returns its URL
    /// Creates the folder if it doesn't exist
    func ensurePlaylistFolder() -> URL? {
        let folderURL = playlistFolderURL
        let fileManager = FileManager.default

        print("📂 ensurePlaylistFolder: Target path: \(folderURL.path)")
        print("📂 ensurePlaylistFolder: currentPlaylistURL = \(currentPlaylistURL?.path ?? "nil")")

        // If using a path next to the playlist file, we need to access the parent directory
        if let playlistURL = currentPlaylistURL {
            // Start security-scoped access on the playlist file's parent directory
            let parentDir = playlistURL.deletingLastPathComponent()
            _ = parentDir.startAccessingSecurityScopedResource()
            defer { parentDir.stopAccessingSecurityScopedResource() }
        }

        if !fileManager.fileExists(atPath: folderURL.path) {
            print("📂 ensurePlaylistFolder: Folder doesn't exist, creating...")
            do {
                try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true, attributes: nil)
                print("📂 ensurePlaylistFolder: Created successfully")
                logger.info("Created playlist folder: \(folderURL.path)")
            } catch {
                print("📂 ensurePlaylistFolder ERROR: \(error.localizedDescription)")
                logger.error("Failed to create playlist folder: \(error.localizedDescription)")
                return nil
            }
        } else {
            print("📂 ensurePlaylistFolder: Folder already exists")
        }

        return folderURL
    }

    /// Ensures the default music folder exists and returns its URL (in sandbox container)
    /// Creates the folder if it doesn't exist
    func ensureDefaultMusicFolder() -> URL? {
        let containerMusicURL = FileManager.default.urls(for: .musicDirectory, in: .userDomainMask).first!
        let folderURL = containerMusicURL.appendingPathComponent("CabaretPlayer")
        let fileManager = FileManager.default

        if !fileManager.fileExists(atPath: folderURL.path) {
            do {
                try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true, attributes: nil)
                logger.info("Created default music folder: \(folderURL.path)")
            } catch {
                logger.error("Failed to create default music folder: \(error.localizedDescription)")
                return nil
            }
        }

        return folderURL
    }

    /// Check if a song's file is in a reliable location (playlist folder or has valid bookmark)
    private func isInReliableLocation(_ song: Song) -> Bool {
        guard let url = song.url else { return true }  // Pause tracks are fine

        // If it's already in this playlist's folder, it's reliable
        if url.path.hasPrefix(playlistFolderURL.path) {
            return true
        }

        // If we have a valid, non-stale bookmark, it's reliable
        if let bookmarkData = song.securityScopedBookmark {
            var isStale = false
            if let _ = try? URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale), !isStale {
                return true
            }
        }

        return false
    }

    /// Result of a migration operation
    struct MigrationResult {
        let songsCopied: Int
        let songsSkipped: Int
        let songsFailed: Int
        let destinationFolder: URL
        let failureReason: String?  // Details about why migration failed
    }

    /// Migrate all songs in the playlist to this playlist's music folder
    /// - Parameter forceAll: If true, migrate ALL songs even if they already have valid bookmarks.
    ///                       If false, only migrate songs that don't have reliable access.
    /// - Returns: A MigrationResult describing what happened
    @discardableResult
    func migratePlaylistToDefaultFolder(forceAll: Bool = false) -> MigrationResult {
        return migrateToFolder(playlistFolderURL, forceAll: forceAll)
    }

    /// Migrate all songs in the playlist to a user-selected folder
    /// - Parameters:
    ///   - destinationFolder: The folder to copy songs to (user must have granted access via NSOpenPanel)
    ///   - forceAll: If true, migrate ALL songs even if they already have valid bookmarks.
    /// - Returns: A MigrationResult describing what happened
    @discardableResult
    func migrateToFolder(_ destinationFolder: URL, forceAll: Bool = false) -> MigrationResult {
        print("📦 Starting migration (forceAll: \(forceAll)) for \(self.songs.count) songs to folder: \(destinationFolder.path)")
        logger.info("📦 Starting migration (forceAll: \(forceAll)) for \(self.songs.count) songs to folder: \(destinationFolder.path)")

        let fileManager = FileManager.default
        var migrationCount = 0
        var skippedCount = 0
        var failedCount = 0
        var migratedSongs: [Song] = []
        var lastFailureReason: String? = nil

        // Ensure destination folder exists
        if !fileManager.fileExists(atPath: destinationFolder.path) {
            do {
                try fileManager.createDirectory(at: destinationFolder, withIntermediateDirectories: true, attributes: nil)
                print("📦 Created destination folder: \(destinationFolder.path)")
            } catch {
                print("📦 ERROR: Failed to create folder: \(error.localizedDescription)")
                return MigrationResult(
                    songsCopied: 0,
                    songsSkipped: 0,
                    songsFailed: songs.count,
                    destinationFolder: destinationFolder,
                    failureReason: "Failed to create folder: \(error.localizedDescription)"
                )
            }
        }

        for (index, song) in songs.enumerated() {
            print("📦 Processing song \(index + 1)/\(songs.count): \(song.title)")

            if song.isPauseTrack {
                print("📦 -> Skipping pause track")
                migratedSongs.append(song)
                skippedCount += 1
                continue
            }

            // Check if song is already in the destination folder
            if let url = song.url, url.path.hasPrefix(destinationFolder.path) {
                print("📦 -> Already in destination folder, skipping")
                logger.info("📦 Skipping \(song.title) - already in destination folder")
                migratedSongs.append(song)
                skippedCount += 1
                continue
            }

            // Migrate if forced, or if not in a reliable location
            let needsMigration = forceAll || !isInReliableLocation(song)
            print("📦 -> forceAll=\(forceAll), needsMigration=\(needsMigration)")

            if needsMigration {
                print("📦 -> Calling migrateSongToFolder...")
                let (migratedSong, failReason) = migrateSongToFolder(song, destinationFolder: destinationFolder)
                if let migratedSong = migratedSong {
                    migratedSongs.append(migratedSong)
                    migrationCount += 1
                    print("📦 -> SUCCESS: Migrated \(song.title)")
                } else {
                    // Keep original if migration fails
                    migratedSongs.append(song)
                    failedCount += 1
                    lastFailureReason = failReason
                    print("📦 -> FAILED: Could not migrate \(song.title) - \(failReason ?? "unknown")")
                }
            } else {
                print("📦 -> Skipping (reliable location)")
                migratedSongs.append(song)
                skippedCount += 1
            }
        }

        if migrationCount > 0 {
            songs = migratedSongs
            hasUnsavedChanges = true
            print("📦 Migration complete - \(migrationCount) songs copied to library")
            logger.info("📦 Migration complete - \(migrationCount) songs copied to library")
        } else {
            print("📦 No songs needed migration (skipped: \(skippedCount), failed: \(failedCount))")
            logger.info("📦 No songs needed migration")
        }

        return MigrationResult(
            songsCopied: migrationCount,
            songsSkipped: skippedCount,
            songsFailed: failedCount,
            destinationFolder: destinationFolder,
            failureReason: lastFailureReason
        )
    }

    /// Migrate a song to a specific folder
    /// Returns (migratedSong, failureReason) tuple
    private func migrateSongToFolder(_ song: Song, destinationFolder: URL) -> (Song?, String?) {
        guard !song.isPauseTrack else { return (song, nil) }
        guard let sourceURL = song.url else {
            return (nil, "No URL for song")
        }

        let fileManager = FileManager.default
        let destinationURL = destinationFolder.appendingPathComponent(sourceURL.lastPathComponent)
        print("📦 Migration: Destination: \(destinationURL.path)")

        // If file already exists in destination folder, just update the song to point there
        if fileManager.fileExists(atPath: destinationURL.path) {
            logger.info("📦 Migration: File already exists in destination folder: \(sourceURL.lastPathComponent)")
            var newSong = Song(url: destinationURL)
            newSong.title = song.title
            newSong.duration = song.duration
            newSong.waveformSamples = song.waveformSamples
            newSong.peakLevel = song.peakLevel
            return (newSong, nil)
        }

        // Use the song's built-in security-scoped URL access (this is what works for playback)
        guard let accessibleURL = song.accessSecurityScopedURL() else {
            let exists = fileManager.fileExists(atPath: sourceURL.path)
            return (nil, "Cannot access file via bookmark (exists=\(exists), hasBookmark=\(song.securityScopedBookmark != nil))")
        }
        defer { accessibleURL.stopAccessingSecurityScopedResource() }

        print("📦 Migration: Accessing via song.accessSecurityScopedURL(): \(accessibleURL.path)")

        do {
            try fileManager.copyItem(at: accessibleURL, to: destinationURL)
            logger.info("📦 Migration: Copied \(sourceURL.lastPathComponent) to destination folder")

            var newSong = Song(url: destinationURL)
            newSong.title = song.title
            newSong.duration = song.duration
            newSong.waveformSamples = song.waveformSamples
            newSong.peakLevel = song.peakLevel
            return (newSong, nil)
        } catch {
            return (nil, "Copy failed: \(error.localizedDescription)")
        }
    }

    enum SourceType: String {
        case playlist
        case folder
    }

    // MARK: - Last Loaded Persistence

    /// Save the last loaded playlist/folder for restoring on app launch
    func saveLastLoadedSource() {
        if let playlistURL = currentPlaylistURL {
            // Save playlist bookmark
            if let bookmark = try? playlistURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                UserDefaults.standard.set(bookmark, forKey: PersistenceKeys.lastPlaylistBookmark)
                UserDefaults.standard.set(SourceType.playlist.rawValue, forKey: PersistenceKeys.lastSourceType)
                logger.info("Saved last playlist bookmark: \(playlistURL.lastPathComponent)")
            }
        } else if let folderURL = sourceFolderURL {
            // Save folder bookmark
            if let bookmark = sourceFolderBookmark ?? (try? folderURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)) {
                UserDefaults.standard.set(bookmark, forKey: PersistenceKeys.lastFolderBookmark)
                UserDefaults.standard.set(SourceType.folder.rawValue, forKey: PersistenceKeys.lastSourceType)
                logger.info("Saved last folder bookmark: \(folderURL.lastPathComponent)")
            }
        }
    }

    /// Load the last playlist/folder from persistence
    /// Returns true if something was loaded
    func loadLastSource(lyricsManager: LyricsManager? = nil) -> Bool {
        guard let sourceTypeString = UserDefaults.standard.string(forKey: PersistenceKeys.lastSourceType),
              let sourceType = SourceType(rawValue: sourceTypeString) else {
            logger.info("No last source type found")
            return false
        }

        switch sourceType {
        case .playlist:
            guard let bookmarkData = UserDefaults.standard.data(forKey: PersistenceKeys.lastPlaylistBookmark) else {
                logger.info("No last playlist bookmark found")
                return false
            }

            var isStale = false
            do {
                let resolvedURL = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
                _ = resolvedURL.startAccessingSecurityScopedResource()
                try loadPlaylist(from: resolvedURL, lyricsManager: lyricsManager)
                logger.info("Restored last playlist: \(resolvedURL.lastPathComponent), stale: \(isStale)")

                // Update bookmark if stale
                if isStale {
                    if let newBookmark = try? resolvedURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                        UserDefaults.standard.set(newBookmark, forKey: PersistenceKeys.lastPlaylistBookmark)
                    }
                }
                return true
            } catch {
                logger.error("Failed to restore last playlist: \(error.localizedDescription)")
                return false
            }

        case .folder:
            guard let bookmarkData = UserDefaults.standard.data(forKey: PersistenceKeys.lastFolderBookmark) else {
                logger.info("No last folder bookmark found")
                return false
            }

            var isStale = false
            do {
                let resolvedURL = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
                _ = resolvedURL.startAccessingSecurityScopedResource()
                loadFromFolder(resolvedURL)
                logger.info("Restored last folder: \(resolvedURL.lastPathComponent), stale: \(isStale)")

                // Update bookmark if stale
                if isStale {
                    if let newBookmark = try? resolvedURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
                        UserDefaults.standard.set(newBookmark, forKey: PersistenceKeys.lastFolderBookmark)
                    }
                }
                return true
            } catch {
                logger.error("Failed to restore last folder: \(error.localizedDescription)")
                return false
            }
        }
    }

    /// Clear the last loaded source from persistence
    func clearLastSource() {
        UserDefaults.standard.removeObject(forKey: PersistenceKeys.lastPlaylistBookmark)
        UserDefaults.standard.removeObject(forKey: PersistenceKeys.lastFolderBookmark)
        UserDefaults.standard.removeObject(forKey: PersistenceKeys.lastSourceType)
        logger.info("Cleared last source from persistence")
    }

    // MARK: - Audio Normalization

    /// Analyze peak levels for all songs that don't have them yet
    func analyzeAudioPeaks() {
        isAnalyzingAudio = true

        Task.detached { [weak self] in
            guard let self = self else { return }

            for i in 0..<(await self.songs.count) {
                let song = await self.songs[i]
                if !song.isPauseTrack && song.peakLevel == nil {
                    if let url = song.accessSecurityScopedURL() {
                        let peakLevel = await self.analyzePeakLevel(url: url)
                        url.stopAccessingSecurityScopedResource()

                        await MainActor.run {
                            if i < self.songs.count {
                                self.songs[i].peakLevel = peakLevel
                            }
                        }
                    }
                }
            }

            await MainActor.run {
                self.isAnalyzingAudio = false
                self.objectWillChange.send()
            }
        }
    }

    /// Analyze peak level of an audio file
    private func analyzePeakLevel(url: URL) async -> Float {
        let asset = AVURLAsset(url: url)

        // Use AVAssetReader to analyze audio peaks
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else {
            return 0.0
        }

        do {
            let reader = try AVAssetReader(asset: asset)
            let outputSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsNonInterleaved: false
            ]

            let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
            reader.add(output)

            guard reader.startReading() else {
                return 0.0
            }

            var maxPeak: Float = 0.0
            var sampleCount = 0
            let maxSamplesToAnalyze = 44100 * 60 * 5  // Analyze up to 5 minutes of audio

            while let sampleBuffer = output.copyNextSampleBuffer() {
                guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }

                var length = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)

                if let data = dataPointer {
                    let floatCount = length / MemoryLayout<Float>.size
                    let floatPointer = data.withMemoryRebound(to: Float.self, capacity: floatCount) { $0 }

                    for i in 0..<floatCount {
                        let sample = abs(floatPointer[i])
                        if sample > maxPeak {
                            maxPeak = sample
                        }
                        sampleCount += 1
                        if sampleCount >= maxSamplesToAnalyze {
                            break
                        }
                    }
                }

                if sampleCount >= maxSamplesToAnalyze {
                    break
                }
            }

            reader.cancelReading()

            // Convert to dB (0.0 = max, negative = quieter)
            if maxPeak > 0 {
                return 20.0 * log10(maxPeak)
            }
            return -60.0  // Very quiet
        } catch {
            logger.error("Error analyzing audio peak: \(error.localizedDescription)")
            return 0.0
        }
    }

    /// Calculate normalized volume for a song (1.0 = no change, >1.0 = boost, <1.0 = reduce)
    func normalizedVolume(for song: Song) -> Float {
        guard isNormalizationEnabled else { return 1.0 }
        guard let peakLevel = song.peakLevel else { return 1.0 }

        // Target peak level in dB (slightly below 0 to avoid clipping)
        let targetPeak: Float = -1.0

        // Calculate gain needed to reach target
        let gainDB = targetPeak - peakLevel

        // Convert dB to linear gain, but cap to avoid excessive boost
        let linearGain = pow(10.0, gainDB / 20.0)

        // Cap gain to avoid boosting quiet tracks too much (max 6dB boost = ~2x)
        return min(linearGain, 2.0)
    }

    // MARK: - Undo/Redo System
    private struct PlaylistState {
        let songs: [Song]
        let currentIndex: Int
    }

    private var undoStack: [PlaylistState] = []
    private var redoStack: [PlaylistState] = []
    private let maxHistorySize = 5
    private var isUndoingOrRedoing = false

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    /// Save current state before making changes
    func saveStateForUndo() {
        guard !isUndoingOrRedoing else { return }
        undoStack.append(PlaylistState(songs: songs, currentIndex: currentIndex))
        if undoStack.count > maxHistorySize {
            undoStack.removeFirst()
        }
        redoStack.removeAll()  // Clear redo stack on new action
    }

    func undo() {
        guard let previousState = undoStack.popLast() else { return }
        isUndoingOrRedoing = true
        redoStack.append(PlaylistState(songs: songs, currentIndex: currentIndex))
        if redoStack.count > maxHistorySize {
            redoStack.removeFirst()
        }
        songs = previousState.songs
        currentIndex = previousState.currentIndex
        isUndoingOrRedoing = false
    }

    func redo() {
        guard let nextState = redoStack.popLast() else { return }
        isUndoingOrRedoing = true
        undoStack.append(PlaylistState(songs: songs, currentIndex: currentIndex))
        if undoStack.count > maxHistorySize {
            undoStack.removeFirst()
        }
        songs = nextState.songs
        currentIndex = nextState.currentIndex
        isUndoingOrRedoing = false
    }

    var currentSong: Song? {
        guard currentIndex >= 0 && currentIndex < songs.count else { return nil }
        return songs[currentIndex]
    }

    /// Total runtime of all songs (including pause estimates)
    var totalDuration: TimeInterval {
        songs.reduce(0) { $0 + ($1.duration ?? 0) }
    }

    /// Formatted total runtime string
    var formattedTotalDuration: String {
        formatDuration(totalDuration)
    }

    private func formatDuration(_ duration: TimeInterval) -> String {
        let hours = Int(duration) / 3600
        let minutes = (Int(duration) % 3600) / 60
        let seconds = Int(duration) % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }

    func setCoverImage(from url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        defer { url.stopAccessingSecurityScopedResource() }

        if let image = NSImage(contentsOf: url) {
            coverImage = image
            // Store bookmark for persistence
            coverImageBookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        }
    }

    func clearCoverImage() {
        coverImage = nil
        coverImageBookmark = nil
    }

    func loadFromFolder(_ url: URL) {
        logger.info("loadFromFolder called with: \(url.path)")
        let fileManager = FileManager.default
        let audioExtensions = ["mp3", "m4a", "wav", "aiff", "aac", "flac"]

        // Generate a new playlistId for folder-based playlists
        playlistId = UUID()
        logger.info("Generated new playlistId for folder: \(self.playlistId.uuidString)")

        // Store source folder for later file additions
        sourceFolderURL = url
        sourceFolderBookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)

        // Check if directory exists
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory)
        logger.info("Directory exists: \(exists), isDirectory: \(isDirectory.boolValue)")

        do {
            let contents = try fileManager.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
            logger.info("Found \(contents.count) items in directory")

            let audioFiles = contents.filter { audioExtensions.contains($0.pathExtension.lowercased()) }
            logger.info("Found \(audioFiles.count) audio files")

            for file in audioFiles.prefix(5) {
                logger.info("  - \(file.lastPathComponent)")
            }

            // Create songs and fetch durations while folder access is active
            songs = audioFiles
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
                .map { fileURL -> Song in
                    var song = Song(url: fileURL)
                    // Fetch duration while we still have folder security scope access
                    let asset = AVURLAsset(url: fileURL)
                    let duration = CMTimeGetSeconds(asset.duration)
                    if duration.isFinite && duration > 0 {
                        song.duration = duration
                        logger.info("  Duration for \(fileURL.lastPathComponent): \(duration)s")
                    }
                    return song
                }

            logger.info("Created \(self.songs.count) Song objects with durations")
            currentIndex = 0
        } catch {
            logger.error("Error loading folder: \(error.localizedDescription)")
        }
    }

    func addSongs(from urls: [URL]) {
        let audioExtensions = ["mp3", "m4a", "wav", "aiff", "aac", "flac"]
        let newSongs = urls
            .filter { audioExtensions.contains($0.pathExtension.lowercased()) }
            .map { Song(url: $0) }
        songs.append(contentsOf: newSongs)
    }

    /// Add files by copying them to the source folder (or default music folder) and inserting at specified position
    func addFiles(_ urls: [URL], at index: Int) {
        // Use source folder if set, otherwise use the default music folder
        let folderURL: URL
        var usingDefaultFolder = false

        if let sourceURL = sourceFolderURL {
            folderURL = sourceURL
        } else if let defaultURL = ensureDefaultMusicFolder() {
            folderURL = defaultURL
            usingDefaultFolder = true
            logger.info("Using default music folder: \(defaultURL.path)")
        } else {
            logger.warning("No source folder and couldn't create default folder, adding songs without copying")
            addSongsAtIndex(urls, at: index)
            return
        }

        // Access source folder (default music folder doesn't need security scope since it's in ~/Music)
        var folderAccess = false
        if !usingDefaultFolder {
            if let bookmark = sourceFolderBookmark {
                var isStale = false
                if let resolvedURL = try? URL(resolvingBookmarkData: bookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale) {
                    folderAccess = resolvedURL.startAccessingSecurityScopedResource()
                }
            }
            if !folderAccess {
                folderAccess = folderURL.startAccessingSecurityScopedResource()
            }
        }
        defer {
            if folderAccess && !usingDefaultFolder {
                folderURL.stopAccessingSecurityScopedResource()
            }
        }

        let fileManager = FileManager.default
        var newSongs: [Song] = []

        for sourceURL in urls {
            // Start accessing source file
            let sourceAccess = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if sourceAccess {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }

            let destinationURL = folderURL.appendingPathComponent(sourceURL.lastPathComponent)

            // Check if file already exists
            if fileManager.fileExists(atPath: destinationURL.path) {
                logger.info("File already exists in folder: \(sourceURL.lastPathComponent)")
                // Use the existing file
                var song = Song(url: destinationURL)
                // Fetch duration
                let asset = AVURLAsset(url: destinationURL)
                let duration = CMTimeGetSeconds(asset.duration)
                if duration.isFinite && duration > 0 {
                    song.duration = duration
                }
                newSongs.append(song)
            } else {
                // Copy file to destination folder
                do {
                    try fileManager.copyItem(at: sourceURL, to: destinationURL)
                    logger.info("Copied file: \(sourceURL.lastPathComponent) to \(folderURL.path)")
                    var song = Song(url: destinationURL)
                    // Fetch duration
                    let asset = AVURLAsset(url: destinationURL)
                    let duration = CMTimeGetSeconds(asset.duration)
                    if duration.isFinite && duration > 0 {
                        song.duration = duration
                    }
                    newSongs.append(song)
                } catch {
                    logger.error("Failed to copy file \(sourceURL.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }

        // Insert songs at specified index
        if !newSongs.isEmpty {
            saveStateForUndo()
        }
        let insertIndex = min(index, songs.count)
        songs.insert(contentsOf: newSongs, at: insertIndex)

        // Update current index if we inserted before it
        if insertIndex <= currentIndex {
            currentIndex += newSongs.count
        }

        hasUnsavedChanges = true
        logger.info("Added \(newSongs.count) songs at index \(insertIndex)")
    }

    private func addSongsAtIndex(_ urls: [URL], at index: Int) {
        let audioExtensions = ["mp3", "m4a", "wav", "aiff", "aac", "flac"]
        let newSongs = urls
            .filter { audioExtensions.contains($0.pathExtension.lowercased()) }
            .compactMap { url -> Song? in
                // Start security-scoped access before creating bookmark
                let hasAccess = url.startAccessingSecurityScopedResource()
                defer {
                    if hasAccess {
                        url.stopAccessingSecurityScopedResource()
                    }
                }

                var song = Song(url: url)

                // Verify bookmark was created successfully
                if song.securityScopedBookmark == nil {
                    logger.warning("Failed to create security bookmark for: \(url.lastPathComponent)")
                }

                let asset = AVURLAsset(url: url)
                let duration = CMTimeGetSeconds(asset.duration)
                if duration.isFinite && duration > 0 {
                    song.duration = duration
                }
                return song
            }

        if !newSongs.isEmpty {
            saveStateForUndo()
        }
        let insertIndex = min(index, songs.count)
        songs.insert(contentsOf: newSongs, at: insertIndex)

        if insertIndex <= currentIndex {
            currentIndex += newSongs.count
        }

        hasUnsavedChanges = true
    }

    func moveSong(from source: IndexSet, to destination: Int) {
        saveStateForUndo()
        songs.move(fromOffsets: source, toOffset: destination)

        // Update current index if needed
        if let sourceIndex = source.first {
            if sourceIndex == currentIndex {
                currentIndex = destination > sourceIndex ? destination - 1 : destination
            } else if sourceIndex < currentIndex && destination > currentIndex {
                currentIndex -= 1
            } else if sourceIndex > currentIndex && destination <= currentIndex {
                currentIndex += 1
            }
        }
    }

    func selectSong(at index: Int) {
        guard index >= 0 && index < songs.count else { return }
        currentIndex = index
    }

    func next() -> Bool {
        guard currentIndex < songs.count - 1 else { return false }
        currentIndex += 1
        return true
    }

    func previous() -> Bool {
        guard currentIndex > 0 else { return false }
        currentIndex -= 1
        return true
    }

    func removeSong(at index: Int) {
        guard index >= 0 && index < songs.count else { return }
        saveStateForUndo()
        songs.remove(at: index)
        if currentIndex >= songs.count {
            currentIndex = max(0, songs.count - 1)
        }
    }

    func renameSong(at index: Int, to newTitle: String) {
        guard index >= 0 && index < songs.count else { return }
        saveStateForUndo()
        songs[index].title = newTitle
    }

    func updatePauseDuration(at index: Int, duration: TimeInterval) {
        guard index >= 0 && index < songs.count else { return }
        guard songs[index].isPauseTrack else { return }
        saveStateForUndo()
        songs[index].duration = duration
    }

    /// Cache waveform samples for a song
    func setWaveform(_ samples: [Float], for songId: UUID) {
        guard let index = songs.firstIndex(where: { $0.id == songId }) else { return }
        songs[index].waveformSamples = samples
        // Mark as having changes so it gets saved
        hasUnsavedChanges = true
    }

    // MARK: - Waveform Preloading

    /// Preload waveforms for all songs that don't have them cached
    func preloadWaveforms() {
        Task.detached { [weak self] in
            guard let self = self else { return }

            let songCount = await self.songs.count

            // Count songs that need waveform processing
            var songsNeedingWaveforms: [(index: Int, song: Song)] = []
            for i in 0..<songCount {
                let song = await self.songs[i]
                if song.waveformSamples == nil && !song.isPauseTrack {
                    songsNeedingWaveforms.append((i, song))
                }
            }

            let totalToProcess = songsNeedingWaveforms.count
            guard totalToProcess > 0 else { return }

            await MainActor.run {
                self.isPreloadingWaveforms = true
                self.waveformsTotal = totalToProcess
                self.waveformsProcessed = 0
                self.waveformProgress = 0
            }

            for (processedCount, item) in songsNeedingWaveforms.enumerated() {
                let (i, song) = item

                if let url = song.accessSecurityScopedURL() {
                    let samples = await self.extractWaveformSamples(from: url, count: 150)
                    url.stopAccessingSecurityScopedResource()

                    await MainActor.run {
                        if i < self.songs.count && self.songs[i].id == song.id {
                            self.songs[i].waveformSamples = samples
                        }
                        self.waveformsProcessed = processedCount + 1
                        self.waveformProgress = Double(processedCount + 1) / Double(totalToProcess)
                    }
                }
            }

            await MainActor.run {
                self.isPreloadingWaveforms = false
                self.waveformProgress = 1.0
            }
        }
    }

    /// Extract waveform samples from audio file
    private func extractWaveformSamples(from url: URL, count: Int) async -> [Float] {
        let asset = AVURLAsset(url: url)

        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else {
            return Array(repeating: 0.3, count: count)
        }

        do {
            let reader = try AVAssetReader(asset: asset)
            let outputSettings: [String: Any] = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ]

            let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings)
            reader.add(output)

            guard reader.startReading() else {
                return Array(repeating: 0.3, count: count)
            }

            var allSamples: [Int16] = []
            let maxSamplesToRead = 44100 * 60 * 10  // Max 10 minutes of samples

            while let sampleBuffer = output.copyNextSampleBuffer() {
                guard let blockBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }

                var length = 0
                var dataPointer: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &dataPointer)

                if let data = dataPointer {
                    let sampleCount = length / MemoryLayout<Int16>.size
                    let int16Pointer = data.withMemoryRebound(to: Int16.self, capacity: sampleCount) { $0 }

                    for j in stride(from: 0, to: sampleCount, by: 2) {
                        allSamples.append(int16Pointer[j])
                        if allSamples.count >= maxSamplesToRead {
                            break
                        }
                    }
                }

                if allSamples.count >= maxSamplesToRead {
                    break
                }
            }

            reader.cancelReading()

            guard !allSamples.isEmpty else {
                return Array(repeating: 0.3, count: count)
            }

            return downsampleWaveform(samples: allSamples, to: count)
        } catch {
            return Array(repeating: 0.3, count: count)
        }
    }

    private func downsampleWaveform(samples: [Int16], to targetCount: Int) -> [Float] {
        guard !samples.isEmpty else { return Array(repeating: 0.3, count: targetCount) }

        let chunkSize = max(1, samples.count / targetCount)
        var result: [Float] = []

        for i in 0..<targetCount {
            let start = i * chunkSize
            let end = min(start + chunkSize, samples.count)

            if start >= samples.count {
                result.append(0.1)
                continue
            }

            // Calculate RMS for this chunk
            var sum: Float = 0
            for j in start..<end {
                let normalized = Float(samples[j]) / Float(Int16.max)
                sum += normalized * normalized
            }
            let rms = sqrt(sum / Float(end - start))

            // Scale to 0.1-1.0 range
            let scaled = min(1.0, max(0.1, rms * 3.0))
            result.append(scaled)
        }

        return result
    }

    /// Fetch durations for all songs that don't have them yet
    func fetchAllDurations() {
        for i in 0..<songs.count {
            if !songs[i].isPauseTrack && songs[i].duration == nil {
                if let url = songs[i].accessSecurityScopedURL() {
                    let asset = AVURLAsset(url: url)
                    let duration = CMTimeGetSeconds(asset.duration)
                    if duration.isFinite && duration > 0 {
                        songs[i].duration = duration
                    }
                    url.stopAccessingSecurityScopedResource()
                }
            }
        }
        objectWillChange.send()
    }

    func clear() {
        songs.removeAll()
        currentIndex = 0
        coverImage = nil
        coverImageBookmark = nil
        currentPlaylistURL = nil
        sourceFolderURL = nil
        sourceFolderBookmark = nil
        hasUnsavedChanges = false
        playlistId = UUID()  // Generate new ID for next playlist
    }

    func insertPauseTrack(at index: Int, title: String = "") {
        saveStateForUndo()
        let pauseTrack = Song(pauseTitle: title)
        let insertIndex = min(index, songs.count)
        songs.insert(pauseTrack, at: insertIndex)
        if insertIndex <= currentIndex {
            currentIndex += 1
        }
    }

    func insertPauseAfterCurrent(title: String = "") {
        insertPauseTrack(at: currentIndex + 1, title: title)
    }

    // MARK: - Save/Load Playlist

    struct SavedPlaylist: Codable {
        let songs: [SavedSong]
        let currentIndex: Int
        let coverImageBookmark: Data?
        let playlistId: UUID?  // Unique ID for playlist-specific folder

        init(songs: [SavedSong], currentIndex: Int, coverImageBookmark: Data? = nil, playlistId: UUID? = nil) {
            self.songs = songs
            self.currentIndex = currentIndex
            self.coverImageBookmark = coverImageBookmark
            self.playlistId = playlistId
        }
    }

    struct SavedSong: Codable {
        let urlPath: String?
        let title: String
        let isPauseTrack: Bool
        let securityBookmark: Data?  // Store security-scoped bookmark for sandbox access
        let duration: TimeInterval?  // Store duration (especially for pause tracks)
        let waveformSamples: [Float]?  // Cached waveform data
        let peakLevel: Float?  // Cached peak audio level for normalization
        let lyrics: KaraokeLyrics?  // Lyrics saved with each song

        init(urlPath: String?, title: String, isPauseTrack: Bool, securityBookmark: Data? = nil, duration: TimeInterval? = nil, waveformSamples: [Float]? = nil, peakLevel: Float? = nil, lyrics: KaraokeLyrics? = nil) {
            self.urlPath = urlPath
            self.title = title
            self.isPauseTrack = isPauseTrack
            self.securityBookmark = securityBookmark
            self.duration = duration
            self.waveformSamples = waveformSamples
            self.peakLevel = peakLevel
            self.lyrics = lyrics
        }
    }

    func savePlaylist(to url: URL, lyricsManager: LyricsManager? = nil) throws {
        logger.info("Saving playlist with \(self.songs.count) songs")

        let savedSongs = songs.map { song in
            // Get lyrics for this song if available
            let songLyrics: KaraokeLyrics?
            if let lm = lyricsManager, lm.hasLyrics(for: song.id) {
                songLyrics = lm.getLyrics(for: song.id)
                logger.info("  Saving: \(song.title), hasBookmark: \(song.securityScopedBookmark != nil), duration: \(song.duration ?? 0), hasWaveform: \(song.waveformSamples != nil), lyricsLines: \(songLyrics?.lines.count ?? 0)")
            } else {
                songLyrics = nil
                logger.info("  Saving: \(song.title), hasBookmark: \(song.securityScopedBookmark != nil), duration: \(song.duration ?? 0), hasWaveform: \(song.waveformSamples != nil), lyricsLines: 0")
            }

            return SavedSong(
                urlPath: song.url?.path,
                title: song.title,
                isPauseTrack: song.isPauseTrack,
                securityBookmark: song.securityScopedBookmark,
                duration: song.duration,
                waveformSamples: song.waveformSamples,
                peakLevel: song.peakLevel,
                lyrics: songLyrics
            )
        }

        let playlist = SavedPlaylist(
            songs: savedSongs,
            currentIndex: currentIndex,
            coverImageBookmark: coverImageBookmark,
            playlistId: playlistId
        )

        let data = try JSONEncoder().encode(playlist)
        try data.write(to: url)
        currentPlaylistURL = url
        hasUnsavedChanges = false
        logger.info("Playlist saved successfully to \(url.path)")
    }

    /// Save to the current playlist file (if one exists)
    func save(lyricsManager: LyricsManager? = nil) throws {
        guard let url = currentPlaylistURL else {
            throw NSError(domain: "PlaylistManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "No playlist file to save to"])
        }
        _ = url.startAccessingSecurityScopedResource()
        defer { url.stopAccessingSecurityScopedResource() }
        try savePlaylist(to: url, lyricsManager: lyricsManager)
    }

    var canSave: Bool {
        currentPlaylistURL != nil
    }

    private var playlistFileBookmark: Data?  // Bookmark for the playlist file itself

    func loadPlaylist(from url: URL, lyricsManager: LyricsManager? = nil) throws {
        logger.info("Loading playlist from \(url.path)")

        // Store bookmark to playlist file for future saves
        playlistFileBookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        currentPlaylistURL = url

        let data = try Data(contentsOf: url)
        let playlist = try JSONDecoder().decode(SavedPlaylist.self, from: data)

        // Restore playlistId or generate a new one for legacy playlists
        if let savedPlaylistId = playlist.playlistId {
            playlistId = savedPlaylistId
            logger.info("Restored playlistId: \(savedPlaylistId.uuidString)")
        } else {
            playlistId = UUID()
            logger.info("Generated new playlistId for legacy playlist: \(self.playlistId.uuidString)")
        }

        logger.info("Found \(playlist.songs.count) songs in playlist file")

        // Track songs and their lyrics together to handle compactMap correctly
        var loadedSongs: [Song] = []
        var lyricsToRestore: [(song: Song, lyrics: KaraokeLyrics)] = []

        for saved in playlist.songs {
            if saved.isPauseTrack {
                logger.info("  Loading pause track: \(saved.title), duration: \(saved.duration ?? 60)")
                loadedSongs.append(Song(pauseTitle: saved.title, pauseDuration: saved.duration ?? 60))
                continue
            }

            var song: Song?

            // Try to restore from security-scoped bookmark first
            if let bookmarkData = saved.securityBookmark {
                var isStale = false
                do {
                    let resolvedURL = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
                    logger.info("  Restored from bookmark: \(saved.title), stale: \(isStale), hasLyrics: \(saved.lyrics != nil)")

                    var s = Song(url: resolvedURL)
                    s.title = saved.title
                    s.duration = saved.duration
                    s.waveformSamples = saved.waveformSamples
                    s.peakLevel = saved.peakLevel
                    if isStale {
                        s.securityScopedBookmark = try? resolvedURL.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
                    } else {
                        s.securityScopedBookmark = bookmarkData
                    }
                    song = s
                } catch {
                    logger.error("  Failed to resolve bookmark for \(saved.title): \(error.localizedDescription)")
                }
            }

            // Fallback to path (won't work in sandbox without user re-selecting)
            if song == nil, let path = saved.urlPath {
                let fileURL = URL(fileURLWithPath: path)
                if FileManager.default.fileExists(atPath: path) {
                    logger.info("  Loading from path (may fail in sandbox): \(saved.title), hasLyrics: \(saved.lyrics != nil)")
                    var s = Song(url: fileURL)
                    s.title = saved.title
                    s.duration = saved.duration
                    s.waveformSamples = saved.waveformSamples
                    s.peakLevel = saved.peakLevel
                    song = s
                } else {
                    logger.warning("  File not found: \(path)")
                }
            }

            if let loadedSong = song {
                loadedSongs.append(loadedSong)

                // Queue lyrics for restoration with the actual song reference
                if let savedLyrics = saved.lyrics, !savedLyrics.lines.isEmpty {
                    lyricsToRestore.append((loadedSong, savedLyrics))
                    logger.info("🎤 Queued \(savedLyrics.lines.count) lyrics for restoration: \(loadedSong.title)")
                } else {
                    logger.info("🎤 No lyrics found in saved data for: \(saved.title)")
                }
            } else {
                logger.warning("  Could not load song: \(saved.title)")
            }
        }

        songs = loadedSongs

        // Restore lyrics with correct song IDs
        if let lm = lyricsManager {
            logger.info("🎤 Restoring lyrics for \(lyricsToRestore.count) songs")
            for (song, savedLyrics) in lyricsToRestore {
                let updatedLyrics = KaraokeLyrics(songId: song.id, lines: savedLyrics.lines)
                lm.saveLyrics(updatedLyrics)
                logger.info("🎤 Restored \(savedLyrics.lines.count) lyrics lines for \(song.title) (songId: \(song.id))")
            }
        } else {
            logger.warning("🎤 No lyricsManager provided - lyrics will NOT be restored!")
        }

        currentIndex = min(playlist.currentIndex, max(0, songs.count - 1))

        // Restore cover image from bookmark
        if let coverBookmark = playlist.coverImageBookmark {
            var isStale = false
            if let coverURL = try? URL(resolvingBookmarkData: coverBookmark, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale) {
                _ = coverURL.startAccessingSecurityScopedResource()
                coverImage = NSImage(contentsOf: coverURL)
                coverURL.stopAccessingSecurityScopedResource()
                coverImageBookmark = coverBookmark
                logger.info("Restored cover image")
            }
        }

        hasUnsavedChanges = false
        logger.info("Loaded \(self.songs.count) songs successfully")

        // Fetch durations for songs that don't have them (e.g., older playlists or edited files)
        fetchAllDurations()

        // Migrate any songs that aren't in reliable locations to the default music folder
        migratePlaylistToDefaultFolder()
    }
}
