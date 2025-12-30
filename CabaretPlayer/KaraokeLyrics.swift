import Foundation

/// Represents a single line of lyrics with timing and optional part/character assignment
struct LyricLine: Identifiable, Codable, Equatable {
    let id: UUID
    var startTime: TimeInterval  // When this line starts (seconds)
    var endTime: TimeInterval?   // Optional end time (for highlighting duration)
    var text: String             // The lyric text
    var part: String?            // Optional part/character name (e.g., "EMCEE", "SALLY", "CHORUS")
    var isHighlighted: Bool = false  // Runtime state, not persisted

    init(id: UUID = UUID(), startTime: TimeInterval, endTime: TimeInterval? = nil, text: String, part: String? = nil) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.part = part
    }

    enum CodingKeys: String, CodingKey {
        case id, startTime, endTime, text, part
    }

    /// Format the start time as MM:SS.ms for display
    var formattedStartTime: String {
        formatTime(startTime)
    }

    /// Format the end time as MM:SS.ms for display
    var formattedEndTime: String? {
        guard let endTime = endTime else { return nil }
        return formatTime(endTime)
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        let milliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 100)
        return String(format: "%d:%02d.%02d", minutes, seconds, milliseconds)
    }
}

/// Container for all lyrics associated with a song
struct KaraokeLyrics: Codable, Equatable {
    var songId: UUID
    var lines: [LyricLine]
    var parts: [String]  // Unique parts/characters in this song

    init(songId: UUID, lines: [LyricLine] = []) {
        self.songId = songId
        self.lines = lines
        self.parts = Array(Set(lines.compactMap { $0.part })).sorted()
    }

    /// Get the current line based on playback time
    func currentLine(at time: TimeInterval) -> LyricLine? {
        // Find the line that is currently active (started but not yet ended by next line)
        for (index, line) in lines.enumerated() {
            let nextLineStart = index + 1 < lines.count ? lines[index + 1].startTime : Double.infinity
            let lineEnd = line.endTime ?? nextLineStart

            if time >= line.startTime && time < lineEnd {
                return line
            }
        }
        return nil
    }

    /// Get index of current line
    func currentLineIndex(at time: TimeInterval) -> Int? {
        for (index, line) in lines.enumerated() {
            let nextLineStart = index + 1 < lines.count ? lines[index + 1].startTime : Double.infinity
            let lineEnd = line.endTime ?? nextLineStart

            if time >= line.startTime && time < lineEnd {
                return index
            }
        }
        return nil
    }

    /// Get upcoming lines (for preview)
    func upcomingLines(at time: TimeInterval, count: Int = 3) -> [LyricLine] {
        let future = lines.filter { $0.startTime > time }
        return Array(future.prefix(count))
    }

    /// Get previous lines (for context)
    func previousLines(at time: TimeInterval, count: Int = 2) -> [LyricLine] {
        let past = lines.filter { $0.startTime < time }
        return Array(past.suffix(count))
    }

    /// Add a new line and re-sort by time
    mutating func addLine(_ line: LyricLine) {
        lines.append(line)
        lines.sort { $0.startTime < $1.startTime }
        updateParts()
    }

    /// Remove a line by ID
    mutating func removeLine(id: UUID) {
        lines.removeAll { $0.id == id }
        updateParts()
    }

    /// Update a line
    mutating func updateLine(_ line: LyricLine) {
        if let index = lines.firstIndex(where: { $0.id == line.id }) {
            lines[index] = line
            lines.sort { $0.startTime < $1.startTime }
            updateParts()
        }
    }

    /// Recalculate the unique parts list
    private mutating func updateParts() {
        parts = Array(Set(lines.compactMap { $0.part })).sorted()
    }
}

/// Manager for storing and retrieving lyrics for songs
class LyricsManager: ObservableObject {
    @Published var lyrics: [UUID: KaraokeLyrics] = [:]

    private let lyricsDirectory: URL

    init() {
        // Store lyrics in Application Support
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        lyricsDirectory = appSupport.appendingPathComponent("CabaretPlayer/Lyrics", isDirectory: true)

        // Create directory if needed
        try? FileManager.default.createDirectory(at: lyricsDirectory, withIntermediateDirectories: true)

        // Load any existing lyrics
        loadAllLyrics()
    }

    /// Get lyrics for a song, creating empty if none exist
    func getLyrics(for songId: UUID) -> KaraokeLyrics {
        if let existing = lyrics[songId] {
            return existing
        }
        let newLyrics = KaraokeLyrics(songId: songId)
        lyrics[songId] = newLyrics
        return newLyrics
    }

    /// Save lyrics for a song
    func saveLyrics(_ karaokeLyrics: KaraokeLyrics) {
        lyrics[karaokeLyrics.songId] = karaokeLyrics

        // Persist to disk
        let fileURL = lyricsDirectory.appendingPathComponent("\(karaokeLyrics.songId.uuidString).json")
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = .prettyPrinted
            let data = try encoder.encode(karaokeLyrics)
            try data.write(to: fileURL)
        } catch {
            print("Failed to save lyrics: \(error.localizedDescription)")
        }
    }

    /// Load all lyrics from disk
    private func loadAllLyrics() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: lyricsDirectory, includingPropertiesForKeys: nil) else {
            return
        }

        let decoder = JSONDecoder()
        for file in files where file.pathExtension == "json" {
            if let data = try? Data(contentsOf: file),
               let karaokeLyrics = try? decoder.decode(KaraokeLyrics.self, from: data) {
                lyrics[karaokeLyrics.songId] = karaokeLyrics
            }
        }
    }

    /// Delete lyrics for a song
    func deleteLyrics(for songId: UUID) {
        lyrics.removeValue(forKey: songId)
        let fileURL = lyricsDirectory.appendingPathComponent("\(songId.uuidString).json")
        try? FileManager.default.removeItem(at: fileURL)
    }

    /// Check if a song has lyrics
    func hasLyrics(for songId: UUID) -> Bool {
        if let existing = lyrics[songId] {
            return !existing.lines.isEmpty
        }
        return false
    }
}
