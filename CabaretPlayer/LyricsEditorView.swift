import SwiftUI
import AppKit

/// Editor view for adding and editing lyrics with timecodes
struct LyricsEditorView: View {
    let song: Song
    @Binding var lyrics: KaraokeLyrics
    let currentTime: TimeInterval
    let onTimestampTap: () -> Void  // Callback to get current playback time

    @State private var newLineText = ""
    @State private var newLinePart = ""
    @State private var editingLine: LyricLine?
    @State private var showingPartPicker = false
    @State private var showingSearchSheet = false
    @State private var showingImportSheet = false
    @StateObject private var searchService = LyricsSearchService()

    var body: some View {
        VStack(spacing: 0) {
            // Header with song info and actions
            HStack {
                Text("Lyrics Editor")
                    .font(.headline)

                Spacer()

                Text(song.title)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer()

                // Search for lyrics button
                Button(action: { showingSearchSheet = true }) {
                    Label("Search", systemImage: "magnifyingglass")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Search for lyrics online")

                // Import lyrics button
                Button(action: { showingImportSheet = true }) {
                    Label("Import", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Import lyrics from text")
            }
            .padding()
            .background(Color(NSColor.windowBackgroundColor))

            Divider()

            // Add new line section
            VStack(spacing: 8) {
                HStack(spacing: 8) {
                    // Timestamp button - captures current playback time
                    Button(action: {
                        onTimestampTap()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: "clock")
                            Text(formatTime(currentTime))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.2))
                        .cornerRadius(4)
                    }
                    .buttonStyle(.plain)
                    .help("Current time - click to add line at this time")

                    // Part/character field
                    TextField("Part", text: $newLinePart)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 80)
                        .help("Character or part name (e.g., EMCEE)")

                    // Lyric text field
                    TextField("Enter lyric line...", text: $newLineText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            addNewLine()
                        }

                    // Add button
                    Button(action: addNewLine) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                    }
                    .buttonStyle(.plain)
                    .disabled(newLineText.isEmpty)
                    .help("Add lyric line at current time")
                }
                .padding(.horizontal)

                // Quick part suggestions
                if !lyrics.parts.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(lyrics.parts, id: \.self) { part in
                                Button(part) {
                                    newLinePart = part
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(.horizontal)
                    }
                }
            }
            .padding(.vertical, 8)
            .background(Color(NSColor.controlBackgroundColor))

            Divider()

            // Lyrics list
            if lyrics.lines.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "text.quote")
                        .font(.system(size: 48))
                        .foregroundColor(.secondary)
                    Text("No lyrics yet")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Text("Play the track and add lyrics at specific times")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(lyrics.lines) { line in
                        LyricLineRow(
                            line: line,
                            isCurrentLine: isCurrentLine(line),
                            onEdit: { editingLine = line },
                            onDelete: { deleteLine(line) },
                            onSeek: { seekTo(line.startTime) }
                        )
                    }
                    .onMove(perform: moveLine)
                }
                .listStyle(.inset)
            }
        }
        .sheet(item: $editingLine) { line in
            LyricLineEditSheet(
                line: line,
                existingParts: lyrics.parts,
                onSave: { updatedLine in
                    lyrics.updateLine(updatedLine)
                    editingLine = nil
                },
                onCancel: {
                    editingLine = nil
                }
            )
        }
        .sheet(isPresented: $showingSearchSheet) {
            LyricsSearchSheet(
                songTitle: song.title,
                searchService: searchService
            )
        }
        .sheet(isPresented: $showingImportSheet) {
            LyricsImportSheet(
                songTitle: song.title,
                onImport: { importedLines in
                    // Add imported lines to lyrics
                    for line in importedLines {
                        lyrics.addLine(line)
                    }
                    showingImportSheet = false
                },
                onCancel: {
                    showingImportSheet = false
                }
            )
        }
    }

    private func addNewLine() {
        guard !newLineText.isEmpty else { return }

        let newLine = LyricLine(
            startTime: currentTime,
            text: newLineText,
            part: newLinePart.isEmpty ? nil : newLinePart
        )
        lyrics.addLine(newLine)
        newLineText = ""
        // Keep the part for consecutive entries of same character
    }

    private func deleteLine(_ line: LyricLine) {
        lyrics.removeLine(id: line.id)
    }

    private func moveLine(from: IndexSet, to: Int) {
        var reorderedLines = lyrics.lines
        reorderedLines.move(fromOffsets: from, toOffset: to)

        // Recalculate times based on new order (optional - might want to keep original times)
        lyrics.lines = reorderedLines
    }

    private func isCurrentLine(_ line: LyricLine) -> Bool {
        guard let currentIndex = lyrics.currentLineIndex(at: currentTime) else { return false }
        return lyrics.lines[currentIndex].id == line.id
    }

    private func seekTo(_ time: TimeInterval) {
        // This would need to be hooked up to the audio engine
        NotificationCenter.default.post(name: .seekToTime, object: nil, userInfo: ["time": time])
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        let milliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 100)
        return String(format: "%d:%02d.%02d", minutes, seconds, milliseconds)
    }
}

/// Row view for a single lyric line in the editor
struct LyricLineRow: View {
    let line: LyricLine
    let isCurrentLine: Bool
    let onEdit: () -> Void
    let onDelete: () -> Void
    let onSeek: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            // Timestamp - clickable to seek
            Button(action: onSeek) {
                Text(line.formattedStartTime)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundColor(.accentColor)
            }
            .buttonStyle(.plain)
            .frame(width: 60, alignment: .leading)

            // Part badge
            if let part = line.part {
                Text(part.uppercased())
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(colorForPart(part).opacity(0.3))
                    .foregroundColor(colorForPart(part))
                    .cornerRadius(4)
                    .frame(width: 80, alignment: .leading)
            } else {
                Spacer()
                    .frame(width: 80)
            }

            // Lyric text
            Text(line.text)
                .font(.body)
                .fontWeight(isCurrentLine ? .bold : .regular)
                .foregroundColor(isCurrentLine ? .accentColor : .primary)

            Spacer()

            // Edit button
            Button(action: onEdit) {
                Image(systemName: "pencil")
                    .foregroundColor(.secondary)
            }
            .buttonStyle(.plain)

            // Delete button
            Button(action: onDelete) {
                Image(systemName: "trash")
                    .foregroundColor(.red.opacity(0.7))
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 4)
        .background(isCurrentLine ? Color.accentColor.opacity(0.1) : Color.clear)
        .cornerRadius(4)
    }
}

/// Sheet for editing a single lyric line
struct LyricLineEditSheet: View {
    @State var line: LyricLine
    let existingParts: [String]
    let onSave: (LyricLine) -> Void
    let onCancel: () -> Void

    @State private var startTimeText: String = ""
    @State private var endTimeText: String = ""

    var body: some View {
        VStack(spacing: 16) {
            Text("Edit Lyric Line")
                .font(.headline)

            Form {
                // Start time
                TextField("Start Time (M:SS.ms)", text: $startTimeText)
                    .textFieldStyle(.roundedBorder)

                // End time (optional)
                TextField("End Time (optional)", text: $endTimeText)
                    .textFieldStyle(.roundedBorder)

                // Part picker
                HStack {
                    TextField("Part/Character", text: Binding(
                        get: { line.part ?? "" },
                        set: { line.part = $0.isEmpty ? nil : $0 }
                    ))
                    .textFieldStyle(.roundedBorder)

                    if !existingParts.isEmpty {
                        Picker("", selection: Binding(
                            get: { line.part ?? "" },
                            set: { line.part = $0.isEmpty ? nil : $0 }
                        )) {
                            Text("None").tag("")
                            ForEach(existingParts, id: \.self) { part in
                                Text(part).tag(part)
                            }
                        }
                        .frame(width: 100)
                    }
                }

                // Lyric text
                TextField("Lyric Text", text: $line.text)
                    .textFieldStyle(.roundedBorder)
            }
            .padding()

            HStack {
                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.escape)

                Spacer()

                Button("Save") {
                    // Parse times
                    if let startTime = parseTime(startTimeText) {
                        line.startTime = startTime
                    }
                    if !endTimeText.isEmpty, let endTime = parseTime(endTimeText) {
                        line.endTime = endTime
                    } else {
                        line.endTime = nil
                    }
                    onSave(line)
                }
                .keyboardShortcut(.return)
                .disabled(line.text.isEmpty)
            }
            .padding()
        }
        .frame(width: 400, height: 300)
        .onAppear {
            startTimeText = formatTimeForEdit(line.startTime)
            endTimeText = line.endTime.map { formatTimeForEdit($0) } ?? ""
        }
    }

    private func formatTimeForEdit(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        let milliseconds = Int((time.truncatingRemainder(dividingBy: 1)) * 100)
        return String(format: "%d:%02d.%02d", minutes, seconds, milliseconds)
    }

    private func parseTime(_ text: String) -> TimeInterval? {
        // Parse formats: "1:23.45", "1:23", "83.45", "83"
        let parts = text.split(separator: ":")
        if parts.count == 2 {
            // M:SS.ms format
            guard let minutes = Double(parts[0]) else { return nil }
            let secondsParts = parts[1].split(separator: ".")
            guard let seconds = Double(secondsParts[0]) else { return nil }
            let milliseconds = secondsParts.count > 1 ? (Double(secondsParts[1]) ?? 0) / 100 : 0
            return minutes * 60 + seconds + milliseconds
        } else if parts.count == 1 {
            // Just seconds
            let secondsParts = text.split(separator: ".")
            guard let seconds = Double(secondsParts[0]) else { return nil }
            let milliseconds = secondsParts.count > 1 ? (Double(secondsParts[1]) ?? 0) / 100 : 0
            return seconds + milliseconds
        }
        return nil
    }
}

// MARK: - Lyrics Search Sheet

struct LyricsSearchSheet: View {
    let songTitle: String
    @ObservedObject var searchService: LyricsSearchService
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                Text("Search Lyrics")
                    .font(.headline)
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.escape)
            }

            // Song title being searched
            HStack {
                Image(systemName: "music.note")
                    .foregroundColor(.secondary)
                Text(songTitle)
                    .font(.subheadline)
                Spacer()
            }
            .padding()
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)

            // Search buttons for different sites
            VStack(alignment: .leading, spacing: 12) {
                Text("Open lyrics search in browser:")
                    .font(.subheadline)
                    .foregroundColor(.secondary)

                ForEach(LyricsSearchService.LyricsSite.allCases) { site in
                    Button(action: {
                        if let url = searchService.searchURL(for: songTitle, site: site) {
                            NSWorkspace.shared.open(url)
                        }
                    }) {
                        HStack {
                            Image(systemName: site.icon)
                                .frame(width: 24)
                            Text(site.rawValue)
                            Spacer()
                            Image(systemName: "arrow.up.right.square")
                                .foregroundColor(.secondary)
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }

            Divider()

            // Instructions
            VStack(alignment: .leading, spacing: 8) {
                Text("How to import lyrics:")
                    .font(.subheadline)
                    .fontWeight(.medium)

                VStack(alignment: .leading, spacing: 4) {
                    Label("1. Search for lyrics on one of the sites above", systemImage: "1.circle")
                    Label("2. Copy the lyrics text from the website", systemImage: "2.circle")
                    Label("3. Use the Import button to paste and import", systemImage: "3.circle")
                    Label("4. Add timestamps while playing the track", systemImage: "4.circle")
                }
                .font(.caption)
                .foregroundColor(.secondary)
            }

            Spacer()
        }
        .padding()
        .frame(width: 400, height: 450)
    }
}

// MARK: - Lyrics Import Sheet

struct LyricsImportSheet: View {
    let songTitle: String
    let onImport: ([LyricLine]) -> Void
    let onCancel: () -> Void

    @State private var pastedText = ""
    @State private var parsedLines: [LyricLine] = []
    @State private var isPreviewing = false

    /// Check if pasted text contains LRC timestamps
    private var hasLRCTimestamps: Bool {
        // Look for patterns like [0:00], [00:00], [0:00.00], [00:00.00], [00:00:00]
        pastedText.range(of: #"\[\d{1,2}:\d{2}"#, options: .regularExpression) != nil
    }

    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                Text("Import Lyrics")
                    .font(.headline)
                Spacer()
                Text(songTitle)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }

            if !isPreviewing {
                // Text input area
                VStack(alignment: .leading, spacing: 8) {
                    Text("Paste lyrics text below:")
                        .font(.subheadline)
                        .foregroundColor(.secondary)

                    TextEditor(text: $pastedText)
                        .font(.body)
                        .frame(minHeight: 200)
                        .border(Color.secondary.opacity(0.3))

                    HStack {
                        Button("Paste from Clipboard") {
                            if let clipboardString = NSPasteboard.general.string(forType: .string) {
                                pastedText = clipboardString
                            }
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Text("\(pastedText.components(separatedBy: .newlines).filter { !$0.isEmpty }.count) lines")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }

                // Format info and detection
                VStack(alignment: .leading, spacing: 4) {
                    Text("Supported formats:")
                        .font(.caption)
                        .fontWeight(.medium)
                    Text("• Plain text (one line per lyric)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("• LRC format [mm:ss.xx] with timestamps")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Text("• Character names like \"EMCEE:\" or \"[SALLY]\"")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    // Show detection status
                    if !pastedText.isEmpty {
                        Divider()
                            .padding(.vertical, 4)

                        if hasLRCTimestamps {
                            Label("LRC timestamps detected - will be imported!", systemImage: "checkmark.circle.fill")
                                .font(.caption)
                                .foregroundColor(.green)
                        } else {
                            Label("No timestamps - you'll add timing while playing", systemImage: "info.circle")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                    }
                }
            } else {
                // Preview parsed lines
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Preview (\(parsedLines.count) lines)")
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            // Show timestamp status
                            let timedLines = parsedLines.filter { $0.startTime > 0 }.count
                            if timedLines > 0 {
                                Text("\(timedLines) lines with timestamps")
                                    .font(.caption)
                                    .foregroundColor(.green)
                            } else {
                                Text("No timestamps - add timing while playing")
                                    .font(.caption)
                                    .foregroundColor(.orange)
                            }
                        }
                        Spacer()
                        Button("Edit") {
                            isPreviewing = false
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    List(parsedLines) { line in
                        HStack {
                            if line.startTime > 0 {
                                Text(formatTime(line.startTime))
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundColor(.accentColor)
                                    .frame(width: 50, alignment: .leading)
                            }

                            if let part = line.part {
                                Text(part.uppercased())
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 2)
                                    .background(colorForPart(part).opacity(0.3))
                                    .foregroundColor(colorForPart(part))
                                    .cornerRadius(4)
                            }

                            Text(line.text)
                                .font(.body)
                        }
                    }
                    .listStyle(.inset)
                }
            }

            Divider()

            // Buttons
            HStack {
                Button("Cancel") {
                    onCancel()
                }
                .keyboardShortcut(.escape)

                Spacer()

                if !isPreviewing {
                    Button("Preview") {
                        parseText()
                        isPreviewing = true
                    }
                    .disabled(pastedText.isEmpty)
                } else {
                    Button("Import \(parsedLines.count) Lines") {
                        onImport(parsedLines)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(parsedLines.isEmpty)
                }
            }
        }
        .padding()
        .frame(width: 500, height: 500)
    }

    private func parseText() {
        // Check if it's LRC format
        if pastedText.contains("[") && pastedText.range(of: #"\[\d+:\d+"#, options: .regularExpression) != nil {
            parsedLines = LyricsParser.parseLRC(pastedText)
        } else {
            parsedLines = LyricsParser.parseText(pastedText)
        }
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }
}

// MARK: - Notifications

extension Notification.Name {
    static let seekToTime = Notification.Name("seekToTime")
}
