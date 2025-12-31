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
}
