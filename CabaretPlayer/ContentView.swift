import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import AppKit
import os.log

private let viewLogger = Logger(subsystem: "com.cabaret.CabaretPlayer", category: "ContentView")

struct ContentView: View {
    @StateObject private var audioEngine = AudioEngine()
    @StateObject private var playlistManager = PlaylistManager()
    @StateObject private var lyricsManager = LyricsManager()
    @State private var showingSavePanel = false
    @State private var showingLoadPanel = false
    @State private var showKaraokeView = false
    @State private var showLyricsEditor = false
    @State private var showLyricsEditorFromKaraoke = false  // Editor opened from karaoke view
    @State private var currentLyrics: KaraokeLyrics?
    @State private var editorScrollToLineId: UUID? = nil  // Line to scroll to when opening editor

    var body: some View {
        ZStack {
            mainContent

            // Loading modal overlay
            if playlistManager.isPreloadingWaveforms || playlistManager.isAnalyzingAudio {
                LoadingModalView(
                    isPreloadingWaveforms: playlistManager.isPreloadingWaveforms,
                    isAnalyzingAudio: playlistManager.isAnalyzingAudio,
                    waveformsProcessed: playlistManager.waveformsProcessed,
                    waveformsTotal: playlistManager.waveformsTotal,
                    progress: playlistManager.waveformProgress
                )
            }

            // Full-screen karaoke view
            if showKaraokeView, let song = audioEngine.currentSong {
                KaraokeDisplayView(
                    song: song,
                    lyrics: currentLyrics ?? lyricsManager.getLyrics(for: song.id),
                    currentTime: audioEngine.currentTime,
                    duration: audioEngine.duration,
                    isPlaying: audioEngine.isPlaying,
                    onClose: { showKaraokeView = false },
                    onEditLyrics: { lineId in
                        editorScrollToLineId = lineId
                        showLyricsEditorFromKaraoke = true
                    },
                    onTogglePlayPause: togglePlayPause,
                    onSeek: { time in audioEngine.seek(to: time) }
                )
                .transition(.opacity)
                .sheet(isPresented: $showLyricsEditorFromKaraoke) {
                    LyricsEditorSheet(
                        song: song,
                        lyricsManager: lyricsManager,
                        currentTime: audioEngine.currentTime,
                        onDone: {
                            showLyricsEditorFromKaraoke = false
                            editorScrollToLineId = nil
                            // Refresh lyrics in karaoke view
                            currentLyrics = lyricsManager.getLyrics(for: song.id)
                        },
                        onSave: { autosave() },
                        onShowKaraoke: {
                            // Already in karaoke view, just close editor
                            showLyricsEditorFromKaraoke = false
                            editorScrollToLineId = nil
                            currentLyrics = lyricsManager.getLyrics(for: song.id)
                        },
                        scrollToLineId: editorScrollToLineId
                    )
                }
            }
        }
        .sheet(isPresented: $showLyricsEditor) {
            if let song = audioEngine.currentSong {
                LyricsEditorSheet(
                    song: song,
                    lyricsManager: lyricsManager,
                    currentTime: audioEngine.currentTime,
                    onDone: {
                        showLyricsEditor = false
                        editorScrollToLineId = nil  // Clear scroll target
                    },
                    onSave: { autosave() },
                    onShowKaraoke: {
                        // Small delay to allow sheet to close first
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showKaraokeView = true
                        }
                    },
                    scrollToLineId: editorScrollToLineId
                )
            }
        }
        .frame(minWidth: 500, minHeight: 600)
        .modifier(FileHandlingModifier(
            showingLoadPanel: $showingLoadPanel,
            showingSavePanel: $showingSavePanel,
            playlistManager: playlistManager,
            lyricsManager: lyricsManager,
            loadPlaylistFile: loadPlaylistFile
        ))
        .modifier(PlaybackNotificationModifier(
            audioEngine: audioEngine,
            togglePlayPause: togglePlayPause,
            stopPlayback: stopPlayback,
            nextTrack: nextTrack,
            previousTrack: previousTrack,
            autoAdvance: autoAdvance
        ))
        .modifier(EditNotificationModifier(
            audioEngine: audioEngine,
            playlistManager: playlistManager,
            showingLoadPanel: $showingLoadPanel,
            showingSavePanel: $showingSavePanel,
            savePlaylist: savePlaylist,
            showFolderPicker: showFolderPicker,
            deleteCurrentTrack: deleteCurrentTrack,
            autosave: autosave
        ))
        .modifier(KaraokeNotificationModifier(
            showKaraokeView: $showKaraokeView,
            showLyricsEditor: $showLyricsEditor,
            audioEngine: audioEngine
        ))
        .onAppear {
            loadDefaultFolder()
        }
    }

    @ViewBuilder
    private var mainContent: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Text("Cabaret Player")
                    .font(.title2)
                    .fontWeight(.bold)

                Spacer()

                if let url = playlistManager.currentPlaylistURL {
                    Text(url.deletingPathExtension().lastPathComponent)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                // Normalization toggle
                Button(action: {
                    playlistManager.isNormalizationEnabled.toggle()
                    // Update volume of currently playing track
                    if let song = audioEngine.currentSong {
                        audioEngine.setVolume(playlistManager.normalizedVolume(for: song))
                    }
                }) {
                    Image(systemName: playlistManager.isNormalizationEnabled ? "waveform.circle.fill" : "waveform.circle")
                        .font(.system(size: 14))
                        .foregroundColor(playlistManager.isNormalizationEnabled ? .accentColor : .secondary)
                }
                .buttonStyle(.plain)
                .help(playlistManager.isNormalizationEnabled ? "Disable volume normalization" : "Enable volume normalization")

                // Lock button for run of show
                Button(action: {
                    playlistManager.isLocked.toggle()
                }) {
                    Image(systemName: playlistManager.isLocked ? "lock.fill" : "lock.open")
                        .font(.system(size: 14))
                        .foregroundColor(playlistManager.isLocked ? .red : .secondary)
                }
                .buttonStyle(.plain)
                .help(playlistManager.isLocked ? "Unlock playlist (allow reordering)" : "Lock playlist (prevent reordering)")
            }
            .padding()
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            // Playlist
            if playlistManager.songs.isEmpty {
                VStack(spacing: 16) {
                    Image(systemName: "music.note.list")
                        .font(.system(size: 64))
                        .foregroundColor(.secondary)
                    Text("No songs loaded")
                        .font(.title2)
                        .foregroundColor(.secondary)
                    Text("Click 'Load Folder' to add songs")
                        .foregroundColor(.secondary)

                    Button("Load Folder") {
                        showFolderPicker()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(alignment: .top, spacing: 16) {
                    // Cover Image
                    CoverImageView(
                        image: playlistManager.coverImage,
                        onImageSelected: { url in
                            playlistManager.setCoverImage(from: url)
                        },
                        onClearImage: {
                            playlistManager.clearCoverImage()
                        }
                    )
                    .frame(width: 150, height: 150)

                    // Playlist
                    ReorderableList(
                        songs: $playlistManager.songs,
                        currentIndex: playlistManager.currentIndex,
                        isPlaying: audioEngine.isPlaying,
                        isLocked: playlistManager.isLocked,
                        onSelect: { index in
                            selectAndLoad(index: index)
                        },
                        onDoubleClick: { index in
                            selectAndLoad(index: index)
                            audioEngine.play()
                        },
                        onMove: { from, to in
                            playlistManager.moveSong(from: IndexSet(integer: from), to: to)
                        },
                        onRename: { index, newTitle in
                            playlistManager.renameSong(at: index, to: newTitle)
                        },
                        onDelete: { index in
                            playlistManager.removeSong(at: index)
                        },
                        onSetDuration: { index, duration in
                            playlistManager.updatePauseDuration(at: index, duration: duration)
                        },
                        onAddFiles: { urls, index in
                            playlistManager.addFiles(urls, at: index)
                        }
                    )
                }
                .padding(.leading, 16)
                .padding(.top, 8)
            }

            Divider()

            // Now Playing & Controls
            VStack(spacing: 12) {
                // Song info
                if let song = audioEngine.currentSong {
                    VStack(spacing: 4) {
                        HStack {
                            Text(song.title)
                                .font(.headline)
                                .lineLimit(1)

                            // Karaoke/Lyrics indicator button
                            if lyricsManager.hasLyrics(for: song.id) {
                                Button(action: { showKaraokeView = true }) {
                                    Image(systemName: "text.quote")
                                        .foregroundColor(.accentColor)
                                }
                                .buttonStyle(.plain)
                                .help("Show Karaoke View (⌘K)")
                            } else {
                                Button(action: { showLyricsEditor = true }) {
                                    Image(systemName: "text.quote")
                                        .foregroundColor(.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Add Lyrics (⌘L)")
                            }
                        }

                        Text("Track \(playlistManager.currentIndex + 1) of \(playlistManager.songs.count)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                } else {
                    Text("No track selected")
                        .font(.headline)
                        .foregroundColor(.secondary)
                }

                // Compact lyrics display (if lyrics exist)
                if let song = audioEngine.currentSong, lyricsManager.hasLyrics(for: song.id) {
                    KaraokeCompactView(
                        lyrics: lyricsManager.getLyrics(for: song.id),
                        currentTime: audioEngine.currentTime,
                        onExpand: { showKaraokeView = true }
                    )
                    .padding(.horizontal)
                }

                // Total playlist runtime
                if !playlistManager.songs.isEmpty {
                    Text("Total Runtime: \(playlistManager.formattedTotalDuration)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                // Waveform display
                WaveformView(
                    song: audioEngine.currentSong,
                    currentTime: audioEngine.currentTime,
                    duration: audioEngine.duration,
                    onSeek: { time in
                        audioEngine.seek(to: time)
                    },
                    onWaveformExtracted: { samples in
                        if let songId = audioEngine.currentSong?.id {
                            playlistManager.setWaveform(samples, for: songId)
                        }
                    }
                )
                .padding(.horizontal, 4)

                // Time display
                HStack {
                    Text(formatTime(audioEngine.currentTime))
                        .font(.caption)
                        .monospacedDigit()
                    Spacer()
                    Text(formatTime(audioEngine.duration))
                        .font(.caption)
                        .monospacedDigit()
                }
                .foregroundColor(.secondary)

                // Playback controls
                HStack(spacing: 20) {
                    // Previous Track
                    Button(action: previousTrack) {
                        Image(systemName: "backward.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    .disabled(playlistManager.currentIndex == 0)
                    .keyboardShortcut(.leftArrow, modifiers: .command)
                    .help("Previous Track (⌘←)")

                    // Beginning of Song
                    Button(action: { audioEngine.seekToBeginning() }) {
                        Image(systemName: "backward.end.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    .disabled(audioEngine.currentSong == nil)
                    .keyboardShortcut(.leftArrow, modifiers: .option)
                    .help("Beginning of Song (⌥←)")

                    // Stop
                    Button(action: stopPlayback) {
                        Image(systemName: "stop.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    .disabled(audioEngine.currentSong == nil)
                    .keyboardShortcut(".", modifiers: .command)
                    .help("Stop (⌘.)")

                    // Play/Pause - Large button
                    Button(action: togglePlayPause) {
                        Image(systemName: audioEngine.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 48))
                    }
                    .buttonStyle(.plain)
                    .disabled(audioEngine.currentSong == nil)
                    .keyboardShortcut(.space, modifiers: [])
                    .help("Play/Pause (Space)")

                    // End of Song
                    Button(action: { audioEngine.seekToEnd() }) {
                        Image(systemName: "forward.end.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    .disabled(audioEngine.currentSong == nil)
                    .keyboardShortcut(.rightArrow, modifiers: .option)
                    .help("End of Song (⌥→)")

                    // Next Track
                    Button(action: nextTrack) {
                        Image(systemName: "forward.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    .disabled(playlistManager.currentIndex >= playlistManager.songs.count - 1)
                    .keyboardShortcut(.rightArrow, modifiers: .command)
                    .help("Next Track (⌘→)")
                }
                .padding(.vertical, 8)
            }
            .padding()
            .background(Color(NSColor.controlBackgroundColor))
        }
    }

    private func loadDefaultFolder() {
        // Try to restore the last loaded playlist or folder
        if playlistManager.loadLastSource(lyricsManager: lyricsManager) {
            viewLogger.info("🎵 Restored last loaded source")
            if let song = playlistManager.currentSong {
                audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
                audioEngine.preloadAdjacent(songs: playlistManager.songs, currentIndex: playlistManager.currentIndex)
            }
            // Start analyzing audio peaks for normalization and preload waveforms
            playlistManager.analyzeAudioPeaks()
            playlistManager.preloadWaveforms()
        }
    }

    private func savePlaylist() {
        if playlistManager.canSave {
            // Save to existing file with lyrics
            do {
                try playlistManager.save(lyricsManager: lyricsManager)
                print("Playlist saved successfully")
            } catch {
                print("Error saving playlist: \(error.localizedDescription)")
            }
        } else {
            // No existing file, show Save As dialog
            showingSavePanel = true
        }
    }

    private func showFolderPicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select a folder containing audio files"
        panel.prompt = "Select Folder"

        if panel.runModal() == .OK {
            if let url = panel.url {
                loadFolder(url)
            }
        }
    }

    private func loadFolder(_ url: URL) {
        viewLogger.info("🎵 loadFolder called with URL: \(url.path)")
        let accessGranted = url.startAccessingSecurityScopedResource()
        viewLogger.info("🎵 Security scoped access granted: \(accessGranted)")
        playlistManager.loadFromFolder(url)
        viewLogger.info("🎵 After loadFromFolder, songs count: \(playlistManager.songs.count)")

        if let song = playlistManager.currentSong {
            viewLogger.info("🎵 Loading first song: \(song.title)")
            audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
            // Preload adjacent tracks for instant switching
            audioEngine.preloadAdjacent(songs: playlistManager.songs, currentIndex: playlistManager.currentIndex)
        } else {
            viewLogger.info("🎵 No current song to load")
        }

        // Start analyzing audio peaks for normalization and preload waveforms
        playlistManager.analyzeAudioPeaks()
        playlistManager.preloadWaveforms()

        // Save as last loaded source for persistence
        playlistManager.saveLastLoadedSource()
    }

    private func selectAndLoad(index: Int) {
        let selectStart = CFAbsoluteTimeGetCurrent()
        viewLogger.info("⏱️ selectAndLoad() START for index: \(index)")

        playlistManager.selectSong(at: index)
        viewLogger.info("⏱️ selectSong() took: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - selectStart) * 1000))ms")

        if let song = playlistManager.currentSong {
            viewLogger.info("⏱️ Loading song: \(song.title), hasWaveform: \(song.waveformSamples != nil)")
            audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
        }
        viewLogger.info("⏱️ selectAndLoad() END total: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - selectStart) * 1000))ms")

        // Preload adjacent tracks for instant switching
        audioEngine.preloadAdjacent(songs: playlistManager.songs, currentIndex: index)
    }

    private func togglePlayPause() {
        if audioEngine.currentSong == nil, let song = playlistManager.currentSong {
            audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
        }
        audioEngine.togglePlayPause()
    }

    private func stopPlayback() {
        audioEngine.stop()
    }

    private func nextTrack() {
        let navStart = CFAbsoluteTimeGetCurrent()
        viewLogger.info("⏱️ nextTrack() START")
        let wasPlaying = audioEngine.isPlaying
        if playlistManager.next() {
            if let song = playlistManager.currentSong {
                viewLogger.info("⏱️ nextTrack loading: \(song.title), hasWaveform: \(song.waveformSamples != nil)")
                audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
                if wasPlaying {
                    audioEngine.play()
                }
                // Preload adjacent tracks
                audioEngine.preloadAdjacent(songs: playlistManager.songs, currentIndex: playlistManager.currentIndex)
            }
        }
        viewLogger.info("⏱️ nextTrack() END total: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - navStart) * 1000))ms")
    }

    private func previousTrack() {
        let navStart = CFAbsoluteTimeGetCurrent()
        viewLogger.info("⏱️ previousTrack() START")
        let wasPlaying = audioEngine.isPlaying
        if playlistManager.previous() {
            if let song = playlistManager.currentSong {
                viewLogger.info("⏱️ previousTrack loading: \(song.title), hasWaveform: \(song.waveformSamples != nil)")
                audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
                if wasPlaying {
                    audioEngine.play()
                }
                // Preload adjacent tracks
                audioEngine.preloadAdjacent(songs: playlistManager.songs, currentIndex: playlistManager.currentIndex)
            }
        }
        viewLogger.info("⏱️ previousTrack() END total: \(String(format: "%.3f", (CFAbsoluteTimeGetCurrent() - navStart) * 1000))ms")
    }

    private func autoAdvance() {
        if playlistManager.next() {
            if let song = playlistManager.currentSong {
                audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
                audioEngine.play()
                // Preload adjacent tracks
                audioEngine.preloadAdjacent(songs: playlistManager.songs, currentIndex: playlistManager.currentIndex)
            }
        }
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func autosave() {
        guard playlistManager.canSave else {
            print("🎤 Autosave skipped: No playlist file to save to (canSave=false)")
            return
        }
        do {
            print("🎤 Autosave: Saving playlist with lyrics...")
            try playlistManager.save(lyricsManager: lyricsManager)
            print("🎤 Autosave: Success!")
        } catch {
            print("🎤 Autosave failed: \(error.localizedDescription)")
        }
    }

    private func deleteCurrentTrack() {
        guard !playlistManager.songs.isEmpty else { return }
        let indexToDelete = playlistManager.currentIndex

        // If currently playing this track, stop first
        if audioEngine.isPlaying {
            audioEngine.stop()
        }

        playlistManager.removeSong(at: indexToDelete)

        // Load the new current song if available
        if let song = playlistManager.currentSong {
            audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
        }
    }

    private func loadPlaylistFile(_ url: URL) {
        _ = url.startAccessingSecurityScopedResource()
        do {
            try playlistManager.loadPlaylist(from: url, lyricsManager: lyricsManager)
            if let song = playlistManager.currentSong {
                audioEngine.load(song, normalizedVolume: playlistManager.normalizedVolume(for: song))
                // Preload adjacent tracks for instant switching
                audioEngine.preloadAdjacent(songs: playlistManager.songs, currentIndex: playlistManager.currentIndex)
            }
            // Start analyzing audio peaks for normalization and preload waveforms
            playlistManager.analyzeAudioPeaks()
            playlistManager.preloadWaveforms()

            // Save as last loaded source for persistence
            playlistManager.saveLastLoadedSource()
        } catch {
            viewLogger.error("Error loading playlist: \(error.localizedDescription)")
        }
    }
}

struct SongRow: View {
    let song: Song
    let index: Int
    let isPlaying: Bool
    let isCurrent: Bool

    var body: some View {
        HStack(spacing: 12) {
            // Track number or playing indicator
            ZStack {
                if isPlaying {
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundColor(.accentColor)
                        .font(.caption)
                } else {
                    Text("\(index + 1)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 24)

            // Song title
            Text(song.title)
                .font(.body)
                .fontWeight(isCurrent ? .semibold : .regular)
                .lineLimit(1)

            Spacer()

            // Current indicator
            if isCurrent && !isPlaying {
                Image(systemName: "chevron.right")
                    .foregroundColor(.accentColor)
                    .font(.caption)
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .background(isCurrent ? Color.accentColor.opacity(0.1) : Color.clear)
        .cornerRadius(4)
    }
}

struct CoverImageView: View {
    let image: NSImage?
    let onImageSelected: (URL) -> Void
    let onClearImage: () -> Void

    var body: some View {
        ZStack {
            if let image = image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 150, height: 150)
                    .clipped()
                    .cornerRadius(8)
            } else {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(NSColor.controlBackgroundColor))
                    .overlay(
                        VStack(spacing: 8) {
                            Image(systemName: "photo")
                                .font(.system(size: 32))
                                .foregroundColor(.secondary)
                            Text("Add Cover")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(Color.secondary.opacity(0.3), style: StrokeStyle(lineWidth: 2, dash: [5]))
                    )
            }
        }
        .onTapGesture {
            showImagePicker()
        }
        .contextMenu {
            Button("Choose Image...") {
                showImagePicker()
            }
            if image != nil {
                Button("Remove Cover") {
                    onClearImage()
                }
            }
        }
        .help("Click to set cover image")
    }

    private func showImagePicker() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.image, .jpeg, .png, .gif, .webP, .heic]
        panel.message = "Select a cover image"
        panel.prompt = "Select Image"

        if panel.runModal() == .OK {
            if let url = panel.url {
                onImageSelected(url)
            }
        }
    }
}

// MARK: - View Modifiers

struct FileHandlingModifier: ViewModifier {
    @Binding var showingLoadPanel: Bool
    @Binding var showingSavePanel: Bool
    let playlistManager: PlaylistManager
    let lyricsManager: LyricsManager
    let loadPlaylistFile: (URL) -> Void

    func body(content: Content) -> some View {
        content
            .fileImporter(
                isPresented: $showingLoadPanel,
                allowedContentTypes: [.cabaretPlaylist],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    if let url = urls.first {
                        loadPlaylistFile(url)
                    }
                case .failure(let error):
                    print("Error loading playlist: \(error.localizedDescription)")
                }
            }
            .fileExporter(
                isPresented: $showingSavePanel,
                document: PlaylistDocument(playlistManager: playlistManager, lyricsManager: lyricsManager),
                contentType: .cabaretPlaylist,
                defaultFilename: "Setlist"
            ) { result in
                switch result {
                case .success(let url):
                    playlistManager.currentPlaylistURL = url
                    playlistManager.hasUnsavedChanges = false
                    print("Playlist saved to: \(url)")
                case .failure(let error):
                    print("Error saving playlist: \(error.localizedDescription)")
                }
            }
    }
}

struct PlaybackNotificationModifier: ViewModifier {
    let audioEngine: AudioEngine
    let togglePlayPause: () -> Void
    let stopPlayback: () -> Void
    let nextTrack: () -> Void
    let previousTrack: () -> Void
    let autoAdvance: () -> Void

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .togglePlayPause)) { _ in
                togglePlayPause()
            }
            .onReceive(NotificationCenter.default.publisher(for: .stopPlayback)) { _ in
                stopPlayback()
            }
            .onReceive(NotificationCenter.default.publisher(for: .nextTrack)) { _ in
                nextTrack()
            }
            .onReceive(NotificationCenter.default.publisher(for: .previousTrack)) { _ in
                previousTrack()
            }
            .onReceive(NotificationCenter.default.publisher(for: .seekToBeginning)) { _ in
                audioEngine.seekToBeginning()
            }
            .onReceive(NotificationCenter.default.publisher(for: .seekToEnd)) { _ in
                audioEngine.seekToEnd()
            }
            .onChange(of: audioEngine.isFinished) { _, finished in
                if finished {
                    autoAdvance()
                }
            }
    }
}

struct EditNotificationModifier: ViewModifier {
    let audioEngine: AudioEngine
    let playlistManager: PlaylistManager
    @Binding var showingLoadPanel: Bool
    @Binding var showingSavePanel: Bool
    let savePlaylist: () -> Void
    let showFolderPicker: () -> Void
    let deleteCurrentTrack: () -> Void
    let autosave: () -> Void

    @State private var showingMigrationAlert = false
    @State private var migrationMessage = ""
    @State private var migrationDestinationURL: URL?

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .openPlaylist)) { _ in
                showingLoadPanel = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .loadFolder)) { _ in
                showFolderPicker()
            }
            .onReceive(NotificationCenter.default.publisher(for: .savePlaylist)) { _ in
                savePlaylist()
            }
            .onReceive(NotificationCenter.default.publisher(for: .savePlaylistAs)) { _ in
                showingSavePanel = true
            }
            .onReceive(NotificationCenter.default.publisher(for: .addPause)) { _ in
                playlistManager.insertPauseAfterCurrent()
            }
            .onReceive(NotificationCenter.default.publisher(for: .deleteSelected)) { _ in
                deleteCurrentTrack()
            }
            .onReceive(NotificationCenter.default.publisher(for: .clearPlaylist)) { _ in
                audioEngine.stop()
                playlistManager.clear()
            }
            .onReceive(NotificationCenter.default.publisher(for: .undoPlaylist)) { _ in
                playlistManager.undo()
            }
            .onReceive(NotificationCenter.default.publisher(for: .redoPlaylist)) { _ in
                playlistManager.redo()
            }
            .onReceive(NotificationCenter.default.publisher(for: .migrateSongsToLibrary)) { _ in
                // Show folder picker to let user select destination (grants sandbox write access)
                showMigrationFolderPicker()
            }
            .onChange(of: playlistManager.songs) { _, _ in
                autosave()
            }
            .alert("Migration Complete", isPresented: $showingMigrationAlert) {
                Button("OK", role: .cancel) { }
                if let destURL = migrationDestinationURL {
                    Button("Open Folder") {
                        NSWorkspace.shared.open(destURL)
                    }
                }
            } message: {
                Text(migrationMessage)
            }
    }

    private func showMigrationFolderPicker() {
        // Always show folder picker - the sandbox requires explicit user selection for write access
        // The music entitlement alone doesn't grant write without user interaction
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Select the folder where you want to copy all playlist songs.\nThis grants the app permission to write to that location."
        panel.prompt = "Select Folder"

        // Default to playlist's parent directory if available, otherwise ~/Music
        if let playlistURL = playlistManager.currentPlaylistURL {
            panel.directoryURL = playlistURL.deletingLastPathComponent()
        } else {
            let musicURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/CabaretPlayer")
            if FileManager.default.fileExists(atPath: musicURL.path) {
                panel.directoryURL = musicURL
            } else {
                panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
            }
        }

        if panel.runModal() == .OK, let selectedURL = panel.url {
            // User selected folder grants sandbox write access
            _ = selectedURL.startAccessingSecurityScopedResource()
            defer { selectedURL.stopAccessingSecurityScopedResource() }

            let result = playlistManager.migrateToFolder(selectedURL, forceAll: true)
            autosave()

            migrationDestinationURL = selectedURL

            // Show result to user
            if result.songsCopied > 0 {
                migrationMessage = "Copied \(result.songsCopied) songs to:\n\(result.destinationFolder.path)"
            } else if result.songsFailed > 0 {
                var message = "Migration failed for \(result.songsFailed) songs.\nSkipped: \(result.songsSkipped)"
                if let reason = result.failureReason {
                    message += "\n\nReason: \(reason)"
                }
                migrationMessage = message
            } else {
                migrationMessage = "No songs needed migration.\nAll \(result.songsSkipped) songs are already in the library or have valid access."
            }
            showingMigrationAlert = true
        }
    }
}

// MARK: - Loading Modal View

struct LoadingModalView: View {
    let isPreloadingWaveforms: Bool
    let isAnalyzingAudio: Bool
    let waveformsProcessed: Int
    let waveformsTotal: Int
    let progress: Double

    var body: some View {
        ZStack {
            // Semi-transparent background
            Color.black.opacity(0.4)
                .ignoresSafeArea()

            // Modal content
            VStack(spacing: 16) {
                // Icon
                Image(systemName: "waveform.circle")
                    .font(.system(size: 48))
                    .foregroundColor(.accentColor)
                    .symbolEffect(.pulse, options: .repeating)

                // Title
                Text("Loading Playlist")
                    .font(.headline)

                // Status text
                if isPreloadingWaveforms {
                    Text("Processing waveforms: \(waveformsProcessed) of \(waveformsTotal)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else if isAnalyzingAudio {
                    Text("Analyzing audio levels...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                // Progress bar
                if isPreloadingWaveforms && waveformsTotal > 0 {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .frame(width: 200)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .frame(width: 200)
                }
            }
            .padding(32)
            .background(
                RoundedRectangle(cornerRadius: 16)
                    .fill(Color(NSColor.windowBackgroundColor))
                    .shadow(radius: 20)
            )
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.2), value: isPreloadingWaveforms)
        .animation(.easeInOut(duration: 0.2), value: isAnalyzingAudio)
    }
}

// MARK: - Karaoke Notification Modifier

struct KaraokeNotificationModifier: ViewModifier {
    @Binding var showKaraokeView: Bool
    @Binding var showLyricsEditor: Bool
    let audioEngine: AudioEngine

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .showKaraokeView)) { _ in
                if audioEngine.currentSong != nil {
                    showKaraokeView = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .showLyricsEditor)) { _ in
                if audioEngine.currentSong != nil {
                    showLyricsEditor = true
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .seekToTime)) { notification in
                if let time = notification.userInfo?["time"] as? TimeInterval {
                    audioEngine.seek(to: time)
                }
            }
    }
}

// MARK: - Lyrics Editor Sheet

struct LyricsEditorSheet: View {
    let song: Song
    @ObservedObject var lyricsManager: LyricsManager
    let currentTime: TimeInterval
    let onDone: () -> Void
    var onSave: (() -> Void)?
    var onShowKaraoke: (() -> Void)?
    var scrollToLineId: UUID? = nil  // Optional line ID to scroll to

    @State private var lyrics: KaraokeLyrics

    init(song: Song, lyricsManager: LyricsManager, currentTime: TimeInterval, onDone: @escaping () -> Void, onSave: (() -> Void)? = nil, onShowKaraoke: (() -> Void)? = nil, scrollToLineId: UUID? = nil) {
        self.song = song
        self.lyricsManager = lyricsManager
        self.currentTime = currentTime
        self.onDone = onDone
        self.onSave = onSave
        self.onShowKaraoke = onShowKaraoke
        self.scrollToLineId = scrollToLineId
        self._lyrics = State(initialValue: lyricsManager.getLyrics(for: song.id))
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top bar with Karaoke button
            HStack {
                Button(action: {
                    // Save first, then switch to karaoke view
                    lyricsManager.saveLyrics(lyrics)
                    onSave?()  // Trigger playlist autosave
                    onDone()
                    onShowKaraoke?()
                }) {
                    Label("Karaoke View", systemImage: "play.rectangle")
                }
                .buttonStyle(.bordered)
                .disabled(lyrics.lines.isEmpty)
                .help("Save and switch to Karaoke View (⌘K)")

                Spacer()
            }
            .padding(.horizontal)
            .padding(.top, 8)

            LyricsEditorView(
                song: song,
                lyrics: $lyrics,
                currentTime: currentTime,
                onTimestampTap: {
                    // The timestamp is already captured from currentTime
                },
                scrollToLineId: scrollToLineId
            )

            Divider()

            HStack {
                Button("Cancel") {
                    onDone()
                }
                .keyboardShortcut(.escape)

                Spacer()

                Text("\(lyrics.lines.count) lines")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Spacer()

                Button("Save") {
                    print("🎤 LyricsEditorSheet: Saving \(lyrics.lines.count) lines for song \(song.id)")
                    lyricsManager.saveLyrics(lyrics)
                    print("🎤 LyricsEditorSheet: Triggering playlist autosave...")
                    onSave?()  // Trigger playlist autosave
                    onDone()
                }
                .keyboardShortcut(.return)
                .buttonStyle(.borderedProminent)
            }
            .padding()
        }
        .frame(width: 650, height: 550)
    }
}

#Preview {
    ContentView()
}
