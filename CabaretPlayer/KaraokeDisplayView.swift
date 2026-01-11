import SwiftUI
import AppKit

// MARK: - Color Extension for Hue Extraction

extension Color {
    /// Extract the hue component from this color (0.0 to 1.0)
    var hueComponent: Double {
        let nsColor = NSColor(self)
        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0

        // Convert to HSB color space
        if let hsbColor = nsColor.usingColorSpace(.deviceRGB) {
            hsbColor.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        }

        return Double(hue)
    }
}

/// Full-screen karaoke display view with synchronized lyrics
struct KaraokeDisplayView: View {
    let song: Song
    let lyrics: KaraokeLyrics
    let currentTime: TimeInterval
    let duration: TimeInterval
    let isPlaying: Bool
    let onClose: () -> Void
    let onEditLyrics: (UUID?) -> Void  // Optional line ID to scroll to in editor
    let onTogglePlayPause: () -> Void
    let onSeek: (TimeInterval) -> Void

    @State private var showControls = true
    @State private var hideControlsTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            // Animated background
            AnimatedKaraokeBackground(style: .auroraWithOrbs, intensity: 0.8)

            VStack(spacing: 0) {
                // Lyrics display area
                lyricsDisplay
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Progress bar
                progressBar
                    .padding(.horizontal, 40)
                    .padding(.bottom, 8)

                // Controls (fade in/out)
                if showControls {
                    controlBar
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
        }
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.2)) {
                showControls.toggle()
            }
            scheduleHideControls()
        }
        .onHover { hovering in
            if hovering {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showControls = true
                }
            }
            scheduleHideControls()
        }
        .onAppear {
            scheduleHideControls()
        }
        .focusable()
        .onKeyPress(.upArrow) {
            if !isPlaying {
                goToPreviousLine()
                return .handled
            }
            return .ignored
        }
        .onKeyPress(.downArrow) {
            if !isPlaying {
                goToNextLine()
                return .handled
            }
            return .ignored
        }
        .onKeyPress("e") {
            // Edit current lyric line - open editor scrolled to current line
            let currentLineId = currentLineIndex.flatMap { lyrics.lines[$0].id }
            onEditLyrics(currentLineId)
            return .handled
        }
    }

    // MARK: - Lyrics Display

    @ViewBuilder
    private var lyricsDisplay: some View {
        if lyrics.lines.isEmpty {
            // No lyrics message
            VStack(spacing: 16) {
                Image(systemName: "text.quote")
                    .font(.system(size: 64))
                    .foregroundColor(.gray)
                Text("No lyrics available")
                    .font(.title)
                    .foregroundColor(.gray)
                Button("Add Lyrics") {
                    onEditLyrics(nil)
                }
                .buttonStyle(.bordered)
            }
        } else {
            // Scrolling lyrics view with fade edges
            GeometryReader { geometry in
                ScrollViewReader { scrollProxy in
                    ScrollView(.vertical, showsIndicators: false) {
                        VStack(spacing: 24) {
                            // Spacer at top for visual centering
                            Spacer()
                                .frame(height: geometry.size.height * 0.3)

                            ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { index, line in
                                LyricLineDisplay(
                                    line: line,
                                    isCurrentLine: isCurrentLine(index),
                                    isPastLine: isPastLine(index),
                                    isUpcoming: isUpcomingLine(index),
                                    showPart: shouldShowPart(at: index)
                                )
                                .id(line.id)
                                .onTapGesture {
                                    onSeek(line.startTime)
                                }
                            }

                            // Spacer at bottom
                            Spacer()
                                .frame(height: geometry.size.height * 0.4)
                        }
                        .frame(minWidth: geometry.size.width)
                    }
                    // Fade effect at top and bottom edges
                    .mask(
                        VStack(spacing: 0) {
                            // Top fade: transparent → opaque
                            LinearGradient(
                                colors: [.clear, .black],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: geometry.size.height * 0.15)

                            // Middle: fully visible
                            Rectangle()
                                .fill(Color.black)

                            // Bottom fade: opaque → transparent
                            LinearGradient(
                                colors: [.black, .clear],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                            .frame(height: geometry.size.height * 0.15)
                        }
                    )
                    .onChange(of: currentLineIndex) { _, newIndex in
                        if let index = newIndex, index < lyrics.lines.count {
                            withAnimation(.easeInOut(duration: 0.3)) {
                                scrollProxy.scrollTo(lyrics.lines[index].id, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Progress Bar

    private var progressBar: some View {
        VStack(spacing: 4) {
            // Clickable progress bar
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    // Background track
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.white.opacity(0.2))
                        .frame(height: 4)

                    // Progress
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color.accentColor)
                        .frame(width: duration > 0 ? geometry.size.width * (currentTime / duration) : 0, height: 4)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let proportion = max(0, min(1, value.location.x / geometry.size.width))
                            onSeek(proportion * duration)
                        }
                )
            }
            .frame(height: 20)

            // Time labels
            HStack {
                Text(formatTime(currentTime))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(0.7))

                Spacer()

                Text(formatTime(duration))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundColor(.white.opacity(0.7))
            }
        }
    }

    // MARK: - Control Bar

    private var controlBar: some View {
        HStack(spacing: 24) {
            // Song title
            VStack(alignment: .leading, spacing: 2) {
                Text(song.title)
                    .font(.headline)
                    .foregroundColor(.white)
                    .lineLimit(1)

                if let currentLine = lyrics.currentLine(at: currentTime), let part = currentLine.part {
                    Text(part.uppercased())
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(colorForPart(part))
                }
            }

            Spacer()

            // Play/Pause
            Button(action: onTogglePlayPause) {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 44))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)

            Spacer()

            // Edit lyrics button - scrolls to current line
            Button(action: {
                let currentLineId = currentLineIndex.flatMap { lyrics.lines[$0].id }
                onEditLyrics(currentLineId)
            }) {
                Image(systemName: "pencil.circle")
                    .font(.system(size: 28))
                    .foregroundColor(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help("Edit Lyrics (E)")

            // Close button
            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 28))
                    .foregroundColor(.white.opacity(0.7))
            }
            .buttonStyle(.plain)
            .help("Close Karaoke View")
        }
        .padding()
        .background(Color.black.opacity(0.5))
    }

    // MARK: - Helpers

    private var currentLineIndex: Int? {
        lyrics.currentLineIndex(at: currentTime)
    }

    private func isCurrentLine(_ index: Int) -> Bool {
        currentLineIndex == index
    }

    private func isPastLine(_ index: Int) -> Bool {
        guard let current = currentLineIndex else {
            // If no current line, check if line start time has passed
            return index < lyrics.lines.count && lyrics.lines[index].startTime < currentTime
        }
        return index < current
    }

    private func isUpcomingLine(_ index: Int) -> Bool {
        guard let current = currentLineIndex else {
            return index < lyrics.lines.count && lyrics.lines[index].startTime > currentTime
        }
        return index > current && index <= current + 2
    }

    /// Only show part name if it's the first line or different from previous line
    private func shouldShowPart(at index: Int) -> Bool {
        guard index < lyrics.lines.count else { return false }
        let currentPart = lyrics.lines[index].part

        // No part assigned - don't show
        guard currentPart != nil else { return false }

        // First line - always show part if it has one
        if index == 0 { return true }

        // Show if part changed from previous line
        let previousPart = lyrics.lines[index - 1].part
        return currentPart != previousPart
    }

    private func formatTime(_ time: TimeInterval) -> String {
        let minutes = Int(time) / 60
        let seconds = Int(time) % 60
        return String(format: "%d:%02d", minutes, seconds)
    }

    private func scheduleHideControls() {
        hideControlsTask?.cancel()
        hideControlsTask = Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)  // 3 seconds
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        showControls = false
                    }
                }
            }
        }
    }

    /// Navigate to previous lyric line (when paused)
    private func goToPreviousLine() {
        guard !isPlaying, !lyrics.lines.isEmpty else { return }
        let currentIndex = currentLineIndex ?? 0
        let newIndex = max(0, currentIndex - 1)
        if newIndex != currentIndex {
            onSeek(lyrics.lines[newIndex].startTime)
        }
    }

    /// Navigate to next lyric line (when paused)
    private func goToNextLine() {
        guard !isPlaying, !lyrics.lines.isEmpty else { return }
        let currentIndex = currentLineIndex ?? 0
        let newIndex = min(lyrics.lines.count - 1, currentIndex + 1)
        if newIndex != currentIndex {
            onSeek(lyrics.lines[newIndex].startTime)
        }
    }
}

/// Generate a consistent color for a part name using hash-based hue
func colorForPart(_ part: String) -> Color {
    let hash = abs(part.uppercased().hashValue)
    let hue = Double(hash % 360) / 360.0
    return Color(hue: hue, saturation: 0.7, brightness: 0.9)
}

/// Individual lyric line display for karaoke view
struct LyricLineDisplay: View {
    let line: LyricLine
    let isCurrentLine: Bool
    let isPastLine: Bool
    let isUpcoming: Bool
    var showPart: Bool = true  // Only show part when it changes

    /// The color for this line's character/part (nil if no part assigned)
    private var partColor: Color? {
        guard let part = line.part else { return nil }
        return colorForPart(part)
    }

    var body: some View {
        VStack(spacing: 6) {
            // Part label - only shown when part changes from previous line
            if showPart, let part = line.part {
                Text(part.uppercased())
                    .font(.system(size: partFontSize, weight: .bold))
                    .foregroundColor(colorForPart(part))
                    .opacity(partOpacity)
                    .shadow(color: colorForPart(part).opacity(0.5), radius: isCurrentLine ? 8 : 0)
            }

            // Lyric text - tinted with character color if assigned
            Text(line.text)
                .font(.system(size: fontSize, weight: fontWeight))
                .foregroundColor(textColor)
                .multilineTextAlignment(.center)
                .opacity(textOpacity)
                .shadow(color: partColor?.opacity(isCurrentLine ? 0.6 : 0.3) ?? .clear, radius: isCurrentLine ? 12 : 6)
                .scaleEffect(isCurrentLine ? 1.1 : 1.0)
                .animation(.easeInOut(duration: 0.2), value: isCurrentLine)
        }
        .padding(.horizontal, 40)
    }

    private var partFontSize: CGFloat {
        if isCurrentLine {
            return 18
        } else if isUpcoming {
            return 15
        } else {
            return 13
        }
    }

    private var partOpacity: Double {
        if isCurrentLine {
            return 1.0  // Current line part fully opaque
        } else if isUpcoming {
            return 0.5  // Upcoming at 50%
        } else if isPastLine {
            return 0.3  // Past lines more faded
        } else {
            return 0.25
        }
    }

    private var fontSize: CGFloat {
        if isCurrentLine {
            return 36
        } else if isUpcoming {
            return 28
        } else {
            return 24
        }
    }

    private var fontWeight: Font.Weight {
        isCurrentLine ? .bold : .regular
    }

    private var textColor: Color {
        // If line has a part/character, tint the text with that color
        if let color = partColor {
            if isCurrentLine {
                // Current line: bright tinted white (high brightness, low saturation tint)
                return Color(hue: color.hueComponent, saturation: 0.15, brightness: 1.0)
            } else if isPastLine {
                // Past lines: muted tint
                return Color(hue: color.hueComponent, saturation: 0.25, brightness: 0.6)
            } else {
                // Upcoming lines: medium tint
                return Color(hue: color.hueComponent, saturation: 0.2, brightness: 0.75)
            }
        }

        // No part assigned - use plain white with varying brightness
        if isCurrentLine {
            return .white
        } else if isPastLine {
            return .white.opacity(0.35)
        } else {
            return .white.opacity(0.5)
        }
    }

    private var textOpacity: Double {
        if isCurrentLine {
            return 1.0  // Current line fully opaque
        } else if isUpcoming {
            return 0.5  // Upcoming lines at 50%
        } else if isPastLine {
            return 0.3  // Past lines more faded
        } else {
            return 0.25
        }
    }
}

/// Compact karaoke view for embedding in the main player
struct KaraokeCompactView: View {
    let lyrics: KaraokeLyrics
    let currentTime: TimeInterval
    let onExpand: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            // Previous line (faded) - don't show part in compact view for prev/next
            if let prevLine = lyrics.previousLines(at: currentTime, count: 1).last {
                lyricText(prevLine, opacity: 0.4, size: 14, showPart: false)
            }

            // Current line (highlighted) - show part only if it changed
            if let currentLine = lyrics.currentLine(at: currentTime) {
                HStack(spacing: 8) {
                    if shouldShowPartForCurrentLine, let part = currentLine.part {
                        Text(part.uppercased())
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(colorForPart(part))
                    }
                    Text(currentLine.text)
                        .font(.headline)
                        .fontWeight(.semibold)
                }
            } else {
                Text("...")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }

            // Next line (preview) - don't show part in compact view for prev/next
            if let nextLine = lyrics.upcomingLines(at: currentTime, count: 1).first {
                lyricText(nextLine, opacity: 0.6, size: 14, showPart: false)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
        .cornerRadius(8)
        .onTapGesture {
            onExpand()
        }
        .help("Click to open full karaoke view")
    }

    /// Check if current line's part is different from previous line
    private var shouldShowPartForCurrentLine: Bool {
        guard let currentIndex = lyrics.currentLineIndex(at: currentTime),
              currentIndex < lyrics.lines.count else { return false }

        let currentPart = lyrics.lines[currentIndex].part
        guard currentPart != nil else { return false }

        // First line always shows part
        if currentIndex == 0 { return true }

        // Show if different from previous
        let previousPart = lyrics.lines[currentIndex - 1].part
        return currentPart != previousPart
    }

    private func lyricText(_ line: LyricLine, opacity: Double, size: CGFloat, showPart: Bool) -> some View {
        HStack(spacing: 6) {
            if showPart, let part = line.part {
                Text(part.uppercased())
                    .font(.system(size: size - 2, weight: .semibold))
                    .foregroundColor(colorForPart(part).opacity(opacity + 0.2))
            }
            Text(line.text)
                .font(.system(size: size))
                .foregroundColor(.primary.opacity(opacity))
        }
    }
}
