import Foundation
import AVFoundation
import Combine
import os.log

private let audioLogger = Logger(subsystem: "com.cabaret.CabaretPlayer", category: "AudioEngine")

/// Cached preloaded audio player for instant track switching
struct PreloadedAudio {
    let songId: UUID
    let player: AVAudioPlayer
    let url: URL  // Keep reference to stop security scope later
}

@MainActor
class AudioEngine: ObservableObject {
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var currentSong: Song?
    @Published var isPaused = false  // True when on a pause track

    private var player: AVAudioPlayer?
    private var timer: Timer?
    private var currentAccessedURL: URL?  // Track URL for security scope cleanup

    // MARK: - Audio Preloading Cache
    private var preloadCache: [UUID: PreloadedAudio] = [:]
    private let maxCacheSize = 3  // Cache up to 3 tracks (prev, current, next)

    func load(_ song: Song, normalizedVolume: Float = 1.0) {
        let loadStart = CFAbsoluteTimeGetCurrent()
        audioLogger.info("⏱️ load() START for: \(song.title)")

        stop()
        audioLogger.info("⏱️ stop() took: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - loadStart) * 1000))ms")

        // Release previous security-scoped access (but don't release preloaded URLs)
        if let previousURL = currentAccessedURL, preloadCache.values.first(where: { $0.url == previousURL }) == nil {
            previousURL.stopAccessingSecurityScopedResource()
        }
        currentAccessedURL = nil

        currentSong = song
        isPaused = song.isPauseTrack

        if song.isPauseTrack {
            // Pause track - no audio to load
            player = nil
            duration = 0
            currentTime = 0
            audioLogger.info("⏱️ load() END (pause track): \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - loadStart) * 1000))ms")
            return
        }

        // Check if we have this song preloaded in cache
        if let cached = preloadCache[song.id] {
            audioLogger.info("⏱️ Using CACHED player for: \(song.title)")
            player = cached.player
            currentAccessedURL = cached.url
            player?.currentTime = 0
            player?.volume = normalizedVolume
            duration = player?.duration ?? 0
            currentTime = 0
            audioLogger.info("⏱️ load() END (CACHED) total: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - loadStart) * 1000))ms - \(song.title)")
            return
        }

        // Not cached - load normally
        let urlAccessStart = CFAbsoluteTimeGetCurrent()
        guard let url = song.accessSecurityScopedURL() else {
            audioLogger.error("Could not access security-scoped URL for \(song.title)")
            return
        }
        currentAccessedURL = url
        audioLogger.info("⏱️ URL access took: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - urlAccessStart) * 1000))ms")

        do {
            let playerCreateStart = CFAbsoluteTimeGetCurrent()
            player = try AVAudioPlayer(contentsOf: url)
            audioLogger.info("⏱️ AVAudioPlayer init took: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - playerCreateStart) * 1000))ms")

            let prepareStart = CFAbsoluteTimeGetCurrent()
            player?.prepareToPlay()
            audioLogger.info("⏱️ prepareToPlay() took: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - prepareStart) * 1000))ms")

            player?.volume = normalizedVolume
            duration = player?.duration ?? 0
            currentTime = 0
            audioLogger.info("⏱️ load() END total: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - loadStart) * 1000))ms - \(song.title)")
        } catch {
            audioLogger.error("Error loading audio: \(error.localizedDescription)")
        }
    }

    // MARK: - Preloading Methods

    /// Preload a song for instant playback later
    func preload(_ song: Song) {
        guard !song.isPauseTrack else { return }
        guard preloadCache[song.id] == nil else { return }  // Already cached

        audioLogger.info("⏱️ Preloading: \(song.title)")

        guard let url = song.accessSecurityScopedURL() else { return }

        do {
            let player = try AVAudioPlayer(contentsOf: url)
            player.prepareToPlay()
            preloadCache[song.id] = PreloadedAudio(songId: song.id, player: player, url: url)
            audioLogger.info("⏱️ Preloaded successfully: \(song.title)")

            // Clean up old cache entries if we exceed max size
            cleanupCache(keeping: [song.id])
        } catch {
            url.stopAccessingSecurityScopedResource()
            audioLogger.error("Failed to preload: \(song.title) - \(error.localizedDescription)")
        }
    }

    /// Preload adjacent tracks for smooth navigation
    func preloadAdjacent(songs: [Song], currentIndex: Int) {
        var toKeep: [UUID] = []

        // Preload next track
        if currentIndex + 1 < songs.count {
            let nextSong = songs[currentIndex + 1]
            toKeep.append(nextSong.id)
            Task.detached { @MainActor in
                self.preload(nextSong)
            }
        }

        // Preload previous track
        if currentIndex > 0 {
            let prevSong = songs[currentIndex - 1]
            toKeep.append(prevSong.id)
            Task.detached { @MainActor in
                self.preload(prevSong)
            }
        }

        // Keep current song in cache list
        if currentIndex < songs.count {
            toKeep.append(songs[currentIndex].id)
        }

        // Clean up tracks that are no longer adjacent
        cleanupCache(keeping: toKeep)
    }

    /// Remove cached entries that are not in the keep list
    private func cleanupCache(keeping keepIds: [UUID]) {
        let toRemove = preloadCache.keys.filter { !keepIds.contains($0) }
        for id in toRemove {
            if let cached = preloadCache.removeValue(forKey: id) {
                // Only stop security scope if this isn't the current playing track
                if currentAccessedURL != cached.url {
                    cached.url.stopAccessingSecurityScopedResource()
                }
                audioLogger.info("⏱️ Removed from cache: \(id)")
            }
        }
    }

    /// Clear all preload cache
    func clearPreloadCache() {
        for (_, cached) in preloadCache {
            if currentAccessedURL != cached.url {
                cached.url.stopAccessingSecurityScopedResource()
            }
        }
        preloadCache.removeAll()
        audioLogger.info("⏱️ Cleared preload cache")
    }

    /// Update the volume of the currently playing track (for normalization changes)
    func setVolume(_ volume: Float) {
        player?.volume = volume
    }

    func play() {
        // Don't play pause tracks - they just wait
        if currentSong?.isPauseTrack == true {
            return
        }
        guard let player = player else { return }
        player.play()
        isPlaying = true
        startTimer()
    }

    func pause() {
        player?.pause()
        isPlaying = false
        stopTimer()
    }

    func stop() {
        player?.stop()
        player?.currentTime = 0
        isPlaying = false
        currentTime = 0
        stopTimer()
    }

    func seek(to time: TimeInterval) {
        player?.currentTime = time
        currentTime = time
    }

    func seekToBeginning() {
        seek(to: 0)
    }

    func seekToEnd() {
        guard duration > 0 else { return }
        seek(to: max(0, duration - 0.5))
    }

    func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    var isFinished: Bool {
        guard let player = player else { return false }
        return !player.isPlaying && currentTime >= duration - 0.1
    }

    private func startTimer() {
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self = self else { return }
                self.currentTime = self.player?.currentTime ?? 0

                if self.isFinished {
                    self.isPlaying = false
                    self.stopTimer()
                }
            }
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }
}
