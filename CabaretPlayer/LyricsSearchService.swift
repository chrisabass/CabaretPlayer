import Foundation
import AppKit

/// Service for searching lyrics online
class LyricsSearchService: ObservableObject {
    @Published var isSearching = false
    @Published var searchResults: [LyricsSearchResult] = []
    @Published var errorMessage: String?

    /// Search result from web
    struct LyricsSearchResult: Identifiable {
        let id = UUID()
        let source: String
        let title: String
        let artist: String?
        let lyrics: String
        let url: URL?
    }

    /// Search for lyrics using the song title
    /// Opens a web search in the default browser with lyrics sites
    func searchLyricsInBrowser(for songTitle: String) {
        // Clean up song title for search
        let cleanTitle = cleanSongTitle(songTitle)

        // Create search query
        let query = "\(cleanTitle) lyrics musical theatre"
        guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let searchURL = URL(string: "https://www.google.com/search?q=\(encodedQuery)") else {
            return
        }

        NSWorkspace.shared.open(searchURL)
    }

    /// Search multiple lyrics databases
    func searchLyricsDatabases(for songTitle: String) {
        let cleanTitle = cleanSongTitle(songTitle)
        guard let encodedTitle = cleanTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return
        }

        // Open multiple tabs with different lyrics sources
        // Using Google site-specific search for sites without direct search
        let sources = [
            "https://genius.com/search?q=\(encodedTitle)",
            "https://www.google.com/search?q=site:allmusicals.com+\(encodedTitle)+lyrics",
            "https://www.google.com/search?q=site:themusicallyrics.com+\(encodedTitle)+lyrics"
        ]

        for urlString in sources {
            if let url = URL(string: urlString) {
                NSWorkspace.shared.open(url)
            }
        }
    }

    /// Clean up song title for better search results
    private func cleanSongTitle(_ title: String) -> String {
        var cleaned = title

        // Remove common prefixes like track numbers
        cleaned = cleaned.replacingOccurrences(of: #"^\d+[\.\-\s]+"#, with: "", options: .regularExpression)

        // Remove parenthetical content like "(Reprise)" or "(Act 2)"
        // But keep it for search context
        cleaned = cleaned.replacingOccurrences(of: #"\s*\([^)]+\)\s*"#, with: " ", options: .regularExpression)

        // Remove file extension artifacts
        cleaned = cleaned.replacingOccurrences(of: #"\.(mp3|m4a|wav|aiff)$"#, with: "", options: [.regularExpression, .caseInsensitive])

        // Clean up extra spaces
        cleaned = cleaned.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)

        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Generate a formatted search URL for a specific lyrics site
    func searchURL(for songTitle: String, site: LyricsSite) -> URL? {
        let cleanTitle = cleanSongTitle(songTitle)
        guard let encodedTitle = cleanTitle.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            return nil
        }

        switch site {
        case .genius:
            return URL(string: "https://genius.com/search?q=\(encodedTitle)")
        case .musicalLyrics:
            // AllMusicals uses alphabetical browse - search via Google site-specific
            let query = "site:allmusicals.com \(cleanTitle) lyrics"
            guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                return nil
            }
            return URL(string: "https://www.google.com/search?q=\(encodedQuery)")
        case .theMusicalLyrics:
            // TheMusicalLyrics uses alphabetical browse - search via Google site-specific
            let query = "site:themusicallyrics.com \(cleanTitle) lyrics"
            guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                return nil
            }
            return URL(string: "https://www.google.com/search?q=\(encodedQuery)")
        case .google:
            let query = "\(cleanTitle) lyrics musical theatre"
            guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                return nil
            }
            return URL(string: "https://www.google.com/search?q=\(encodedQuery)")
        case .googleWithParts:
            let query = "\(cleanTitle) lyrics with character names parts"
            guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                return nil
            }
            return URL(string: "https://www.google.com/search?q=\(encodedQuery)")
        }
    }

    enum LyricsSite: String, CaseIterable, Identifiable {
        case genius = "Genius"
        case musicalLyrics = "All Musicals"
        case theMusicalLyrics = "The Musical Lyrics"
        case googleWithParts = "Google (with parts)"
        case google = "Google"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .genius: return "music.note"
            case .musicalLyrics: return "theatermasks"
            case .theMusicalLyrics: return "text.quote"
            case .googleWithParts: return "person.2"
            case .google: return "magnifyingglass"
            }
        }
    }
}

/// Parse lyrics text into lines for import
struct LyricsParser {
    /// Parse plain text lyrics into LyricLine array
    /// Lines are created without timestamps - user will need to add timing
    /// Automatically detects and extracts character/part names from various formats
    static func parseText(_ text: String) -> [LyricLine] {
        // Use the smart parser that handles part headers
        return parseTextWithPartHeaders(text)
    }

    /// Extract character/part name from line if present
    /// Supports many common formats from lyrics websites:
    /// - "EMCEE:" or "SALLY:" (ALL CAPS with colon)
    /// - "Emcee:" or "Sally:" (Title case with colon)
    /// - "[SALLY]" or "[Sally]" (brackets)
    /// - "(EMCEE)" or "(Emcee)" (parentheses at start)
    /// - "EMCEE" or "SALLY" alone on a line (standalone ALL CAPS, likely a header)
    /// - "ALL:" or "BOTH:" or "ENSEMBLE:" (group indicators)
    private static func extractPart(from text: String) -> (part: String?, text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)

        // Pattern 1: "CHARACTER NAME:" at start (ALL CAPS or Title Case)
        // Matches: "EMCEE:", "Sally:", "MC:", "CLIFF & SALLY:"
        if let colonRange = trimmed.range(of: #"^([A-Za-z][A-Za-z\s&,]+):\s*"#, options: .regularExpression) {
            let partName = String(trimmed[trimmed.startIndex..<colonRange.upperBound])
                .replacingOccurrences(of: ":", with: "")
                .trimmingCharacters(in: .whitespaces)
            let remainingText = String(trimmed[colonRange.upperBound...])
                .trimmingCharacters(in: .whitespaces)

            // Only treat as part if it looks like a name (not a full sentence)
            if partName.count <= 30 && !partName.contains(".") {
                return (partName.uppercased(), remainingText.isEmpty ? text : remainingText)
            }
        }

        // Pattern 2: "[CHARACTER]" at start (brackets)
        // Matches: "[Sally]", "[EMCEE]", "[All]", "[Cliff & Sally]"
        if let match = trimmed.range(of: #"^\[([^\]]+)\]\s*"#, options: .regularExpression) {
            let partName = String(trimmed[match])
                .replacingOccurrences(of: "[", with: "")
                .replacingOccurrences(of: "]", with: "")
                .trimmingCharacters(in: .whitespaces)
            let remainingText = String(trimmed[match.upperBound...])
                .trimmingCharacters(in: .whitespaces)

            // Skip if it looks like stage direction (contains verbs/descriptions)
            let stageDirectionWords = ["spoken", "singing", "softly", "loudly", "aside", "enters", "exits"]
            let isStageDirection = stageDirectionWords.contains { partName.lowercased().contains($0) }

            if !isStageDirection && partName.count <= 30 {
                return (partName.uppercased(), remainingText.isEmpty ? text : remainingText)
            }
        }

        // Pattern 3: "(CHARACTER)" at start of line (parentheses)
        // Matches: "(Sally)", "(EMCEE)", "(All)"
        if let match = trimmed.range(of: #"^\(([^)]+)\)\s*"#, options: .regularExpression) {
            let partName = String(trimmed[match])
                .replacingOccurrences(of: "(", with: "")
                .replacingOccurrences(of: ")", with: "")
                .trimmingCharacters(in: .whitespaces)
            let remainingText = String(trimmed[match.upperBound...])
                .trimmingCharacters(in: .whitespaces)

            // Only treat as part if short and looks like a name
            let stageDirectionWords = ["spoken", "singing", "softly", "loudly", "aside", "repeat"]
            let isStageDirection = stageDirectionWords.contains { partName.lowercased().contains($0) }

            if !isStageDirection && partName.count <= 25 && !partName.contains(".") {
                return (partName.uppercased(), remainingText.isEmpty ? text : remainingText)
            }
        }

        // Pattern 4: Standalone ALL CAPS line (character name header)
        // Matches lines that are just "EMCEE" or "SALLY" alone
        // Must be short, all caps, no punctuation except & or spaces
        if trimmed.range(of: #"^[A-Z][A-Z\s&]+$"#, options: .regularExpression) != nil {
            if trimmed.count <= 25 {
                // This is likely a character header - return as part with empty text
                // The next line will inherit this part
                return (trimmed, "")
            }
        }

        return (nil, text)
    }

    /// Parse plain text lyrics with smart part detection
    /// Handles standalone character name headers by applying them to following lines
    static func parseTextWithPartHeaders(_ text: String) -> [LyricLine] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        var result: [LyricLine] = []
        var currentPart: String? = nil

        for line in lines {
            guard !line.isEmpty else { continue }

            let (extractedPart, lyricText) = extractPart(from: line)

            // If we extracted a part, update current part
            if let part = extractedPart {
                currentPart = part
            }

            // If lyricText is empty, this was just a character header line - skip it
            if lyricText.isEmpty {
                continue
            }

            result.append(LyricLine(
                startTime: 0,
                text: lyricText,
                part: currentPart
            ))
        }

        return result
    }

    /// Parse LRC format lyrics (with timestamps)
    /// Supports formats: [mm:ss.xx], [mm:ss:xx], [mm:ss], [m:ss.xx]
    static func parseLRC(_ text: String) -> [LyricLine] {
        let lines = text.components(separatedBy: .newlines)
        var result: [LyricLine] = []

        // Regex to match various LRC timestamp formats
        // [mm:ss.xx], [mm:ss:xx], [mm:ss], [m:ss]
        let timestampPattern = #"\[(\d{1,2}):(\d{2})(?:[\.:](\d{1,3}))?\]"#

        for line in lines {
            // Skip metadata lines like [ti:Title] [ar:Artist]
            if line.range(of: #"^\[[a-z]{2}:"#, options: .regularExpression) != nil {
                continue
            }

            // Find timestamp at start of line
            if let timeMatch = line.range(of: timestampPattern, options: .regularExpression) {
                let timeString = String(line[timeMatch])

                // Extract numbers from timestamp
                let numbers = timeString.components(separatedBy: CharacterSet.decimalDigits.inverted)
                    .filter { !$0.isEmpty }

                if numbers.count >= 2 {
                    let minutes = Double(numbers[0]) ?? 0
                    let seconds = Double(numbers[1]) ?? 0
                    var centiseconds: Double = 0

                    if numbers.count >= 3 {
                        let csString = numbers[2]
                        // Handle both .xx (centiseconds) and .xxx (milliseconds)
                        if csString.count == 3 {
                            centiseconds = (Double(csString) ?? 0) / 1000
                        } else {
                            centiseconds = (Double(csString) ?? 0) / 100
                        }
                    }

                    let time = minutes * 60 + seconds + centiseconds

                    let lyricText = String(line[timeMatch.upperBound...])
                        .trimmingCharacters(in: .whitespaces)

                    if !lyricText.isEmpty {
                        let (part, text) = extractPart(from: lyricText)
                        result.append(LyricLine(
                            startTime: time,
                            text: text,
                            part: part
                        ))
                    }
                }
            }
        }

        return result.sorted { $0.startTime < $1.startTime }
    }

    /// Parse WebVTT format lyrics (with timestamps)
    /// VTT format: "00:00:00.000 --> 00:00:05.000" or "00:00.000 --> 00:05.000"
    /// Supports optional cue identifiers (including UUIDs) and styling tags
    static func parseVTT(_ text: String) -> [LyricLine] {
        // Normalize line endings (handle \r\n, \r, and \n)
        let normalizedText = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedText.components(separatedBy: "\n")
        var result: [LyricLine] = []

        var i = 0
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespacesAndNewlines)

            // Skip WEBVTT header, empty lines, and NOTE comments
            if line.isEmpty || line.hasPrefix("WEBVTT") || line.hasPrefix("NOTE") {
                i += 1
                continue
            }

            // Check for timestamp line (contains -->)
            if line.contains("-->") {
                // Parse timestamps from the line
                let startTime = parseVTTTimestampFromLine(line, isStart: true)
                let endTime = parseVTTTimestampFromLine(line, isStart: false)

                // Collect all text lines until next blank line or next cue
                var lyricLines: [String] = []
                i += 1
                while i < lines.count {
                    let textLine = lines[i].trimmingCharacters(in: .whitespacesAndNewlines)
                    // Stop at empty line or another timestamp line
                    if textLine.isEmpty || textLine.contains("-->") {
                        break
                    }
                    lyricLines.append(textLine)
                    i += 1
                }

                // Join multi-line lyrics and strip VTT tags
                let fullText = lyricLines.joined(separator: " ")
                let cleanText = stripVTTTags(fullText)

                if !cleanText.isEmpty {
                    let (part, text) = extractPart(from: cleanText)
                    result.append(LyricLine(
                        startTime: startTime,
                        endTime: endTime > startTime ? endTime : nil,
                        text: text,
                        part: part
                    ))
                }
            } else {
                // This line is likely a cue identifier - skip it
                i += 1
            }
        }

        return result.sorted { $0.startTime < $1.startTime }
    }

    /// Parse VTT timestamp from a line containing "start --> end"
    private static func parseVTTTimestampFromLine(_ line: String, isStart: Bool) -> TimeInterval {
        let parts = line.components(separatedBy: "-->")
        guard parts.count == 2 else { return 0 }

        let timestampStr = isStart ? parts[0] : parts[1]
        return parseVTTTimestamp(timestampStr)
    }

    /// Parse a VTT timestamp string to TimeInterval
    /// Formats: "HH:MM:SS.mmm" or "MM:SS.mmm"
    private static func parseVTTTimestamp(_ timestamp: String) -> TimeInterval {
        let cleaned = timestamp.trimmingCharacters(in: .whitespacesAndNewlines)

        // Split by colon first to get time parts
        let colonParts = cleaned.components(separatedBy: ":")
        guard colonParts.count >= 2 else { return 0 }

        if colonParts.count == 3 {
            // HH:MM:SS.mmm format
            let hours = Double(colonParts[0]) ?? 0

            let minutes = Double(colonParts[1]) ?? 0

            // Split seconds by . to get milliseconds
            let secParts = colonParts[2].components(separatedBy: ".")
            let seconds = Double(secParts[0]) ?? 0
            let milliseconds = secParts.count > 1 ? (Double(secParts[1]) ?? 0) : 0

            return hours * 3600 + minutes * 60 + seconds + milliseconds / 1000
        } else {
            // MM:SS.mmm format
            let minutes = Double(colonParts[0]) ?? 0

            let secParts = colonParts[1].components(separatedBy: ".")
            let seconds = Double(secParts[0]) ?? 0
            let milliseconds = secParts.count > 1 ? (Double(secParts[1]) ?? 0) : 0

            return minutes * 60 + seconds + milliseconds / 1000
        }
    }

    /// Strip VTT styling tags like <v Speaker>, <c>, <b>, <i>, etc.
    private static func stripVTTTags(_ text: String) -> String {
        var result = text

        // Remove voice tags: <v Speaker Name>text</v> -> text
        // Also handle <v.class Speaker>
        result = result.replacingOccurrences(
            of: #"<v[^>]*>"#,
            with: "",
            options: .regularExpression
        )

        // Remove closing tags
        result = result.replacingOccurrences(
            of: #"</[^>]+>"#,
            with: "",
            options: .regularExpression
        )

        // Remove other common VTT tags: <c>, <b>, <i>, <u>, <ruby>, <rt>, <lang>
        result = result.replacingOccurrences(
            of: #"<[^>]+>"#,
            with: "",
            options: .regularExpression
        )

        return result.trimmingCharacters(in: .whitespaces)
    }

    /// Auto-detect format and parse accordingly
    /// Supports: VTT, LRC, and plain text with optional parts
    static func autoDetectAndParse(_ text: String) -> [LyricLine] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        // Check for VTT format (starts with WEBVTT or has VTT timestamp pattern with -->)
        let hasVTTArrow = trimmed.contains("-->")
        let hasVTTTimestamp = trimmed.range(of: #"\d{1,2}:\d{2}:\d{2}\.\d{3}\s*-->"#, options: .regularExpression) != nil ||
                              trimmed.range(of: #"\d{1,2}:\d{2}\.\d{3}\s*-->"#, options: .regularExpression) != nil

        if trimmed.hasPrefix("WEBVTT") || (hasVTTArrow && hasVTTTimestamp) {
            return parseVTT(text)
        }

        // Check for LRC format (has [MM:SS] timestamps)
        if trimmed.range(of: #"\[\d{1,2}:\d{2}"#, options: .regularExpression) != nil {
            return parseLRC(text)
        }

        // Default to plain text parsing
        return parseText(text)
    }
}
