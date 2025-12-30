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

        // Open multiple tabs with different lyrics sources
        let sources = [
            "https://www.allmusicals.com/search?q=\(cleanTitle)",
            "https://www.stlyrics.com/search.htm?searchword=\(cleanTitle)",
            "https://genius.com/search?q=\(cleanTitle)"
        ]

        for urlString in sources {
            if let encodedURL = urlString.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
               let url = URL(string: encodedURL) {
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
            return URL(string: "https://www.allmusicals.com/search?q=\(encodedTitle)")
        case .stlyrics:
            return URL(string: "https://www.stlyrics.com/search.htm?searchword=\(encodedTitle)")
        case .google:
            let query = "\(cleanTitle) lyrics"
            guard let encodedQuery = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
                return nil
            }
            return URL(string: "https://www.google.com/search?q=\(encodedQuery)")
        case .azlyrics:
            return URL(string: "https://search.azlyrics.com/search.php?q=\(encodedTitle)")
        }
    }

    enum LyricsSite: String, CaseIterable, Identifiable {
        case genius = "Genius"
        case musicalLyrics = "All Musicals"
        case stlyrics = "STLyrics"
        case azlyrics = "AZLyrics"
        case google = "Google"

        var id: String { rawValue }

        var icon: String {
            switch self {
            case .genius: return "music.note"
            case .musicalLyrics: return "theatermasks"
            case .stlyrics: return "text.quote"
            case .azlyrics: return "a.circle"
            case .google: return "magnifyingglass"
            }
        }
    }
}

/// Parse lyrics text into lines for import
struct LyricsParser {
    /// Parse plain text lyrics into LyricLine array
    /// Lines are created without timestamps - user will need to add timing
    static func parseText(_ text: String) -> [LyricLine] {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        return lines.enumerated().map { index, text in
            // Check if line starts with a character name (ALL CAPS followed by colon)
            let (part, lyricText) = extractPart(from: text)

            return LyricLine(
                startTime: 0,  // No timing yet
                text: lyricText,
                part: part
            )
        }
    }

    /// Extract character/part name from line if present
    /// Looks for patterns like "EMCEE:" or "[SALLY]" at start of line
    private static func extractPart(from text: String) -> (part: String?, text: String) {
        // Pattern: "CHARACTER NAME:" at start
        if let colonRange = text.range(of: #"^([A-Z][A-Z\s]+):\s*"#, options: .regularExpression) {
            let partName = String(text[text.startIndex..<colonRange.upperBound])
                .replacingOccurrences(of: ":", with: "")
                .trimmingCharacters(in: .whitespaces)
            let remainingText = String(text[colonRange.upperBound...])
                .trimmingCharacters(in: .whitespaces)
            return (partName, remainingText.isEmpty ? text : remainingText)
        }

        // Pattern: "[CHARACTER]" at start
        if let match = text.range(of: #"^\[([^\]]+)\]\s*"#, options: .regularExpression) {
            let partName = String(text[match])
                .replacingOccurrences(of: "[", with: "")
                .replacingOccurrences(of: "]", with: "")
                .trimmingCharacters(in: .whitespaces)
            let remainingText = String(text[match.upperBound...])
                .trimmingCharacters(in: .whitespaces)
            return (partName, remainingText.isEmpty ? text : remainingText)
        }

        return (nil, text)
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
